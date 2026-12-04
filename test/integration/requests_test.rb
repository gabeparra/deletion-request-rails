require "test_helper"

class RequestsTest < ActionDispatch::IntegrationTest
  def submit(key: "req-test", subject: "sample-0101")
    post "/requests", params: { subject_ref: subject },
      headers: { "Idempotency-Key" => key }, as: :json
  end

  test "intake commits a queued event and a job to the same database" do
    assert_difference ["DeletionCase.count", "CaseEvent.count", "SolidQueue::Job.count"], 1 do
      submit
    end
    assert_response :created
    assert_equal request_path(response.parsed_body.fetch("id")), response.location
    get response.parsed_body.fetch("status_url"), as: :json
    assert_equal ["queued"], response.parsed_body.fetch("history").pluck("state")
  end

  test "repeating a key returns the original location and enqueues nothing" do
    submit
    location = response.location
    assert_no_difference ["DeletionCase.count", "CaseEvent.count", "SolidQueue::Job.count"] do
      submit
    end
    assert_response :ok
    assert_equal location, response.location
  end

  test "reusing a key for another subject conflicts" do
    submit
    assert_no_difference ["DeletionCase.count", "SolidQueue::Job.count"] do
      submit subject: "sample-0102"
    end
    assert_response :conflict
    assert_equal "sample-0101", DeletionCase.find_by!(request_key: "req-test").subject_ref
  end

  test "missing key or invalid subject leaves no queued work" do
    assert_no_difference ["DeletionCase.count", "SolidQueue::Job.count"] do
      submit key: ""
      assert_response 422
      submit subject: "unrecognized"
      assert_response 422
    end
  end

  test "intake requires a JSON content type" do
    post "/requests", params: { subject_ref: "sample-0101" }
    assert_response :unsupported_media_type
  end

  test "rolling back intake also rolls back its queued job" do
    assert_no_difference ["DeletionCase.count", "CaseEvent.count", "SolidQueue::Job.count"] do
      DeletionCase.transaction(requires_new: true) do
        DeletionCase.intake!(request_key: "req-rollback", subject_ref: "sample-0101")
        assert SolidQueue::Job.exists?(class_name: "FulfillDeletionJob")
        raise ActiveRecord::Rollback
      end
    end
  end

  test "status is readable as HTML and missing cases return 404" do
    submit
    get response.parsed_body.fetch("status_url")
    assert_response :success
    assert_select "h1", "Deletion request"
    assert_select "ol li strong", "Queued"
    assert_select "dd code", "sample-0101"
    get "/requests/0.json"
    assert_response :not_found
  end
end
