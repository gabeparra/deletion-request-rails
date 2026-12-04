require "test_helper"

class FulfillDeletionJobTest < ActiveSupport::TestCase
  setup do
    @entry = DeletionCase.intake!(request_key: "req-delete", subject_ref: "sample-0101")
    %w[one two].each { |label| SampleRecord.create!(subject_ref: @entry.subject_ref, label: label) }
    @neighbor = SampleRecord.create!(subject_ref: "sample-0102", label: "one")
  end

  test "deletion touches only matching sample rows and records the count" do
    assert_difference "SampleRecord.count", -2 do
      FulfillDeletionJob.perform_now(@entry.id)
    end
    assert SampleRecord.exists?(@neighbor.id)
    assert_equal [["queued", nil], ["completed", 2]], @entry.case_events.order(:id).pluck(:state, :deleted_count)
  end

  test "redelivery after completion preserves the receipt and later rows" do
    FulfillDeletionJob.perform_now(@entry.id)
    original = @entry.case_events.order(:id).map(&:attributes)
    later = SampleRecord.create!(subject_ref: @entry.subject_ref, label: "later")
    FulfillDeletionJob.perform_now(@entry.id)
    assert SampleRecord.exists?(later.id)
    assert_equal original, @entry.case_events.order(:id).map(&:attributes)
  end

  test "a failed completion receipt rolls back deletion and a retry completes once" do
    connection = CaseEvent.connection
    connection.add_check_constraint :case_events, "state <> 'completed'", name: "reject_receipt"
    failure = assert_raises(ActiveRecord::StatementInvalid) do
      DeletionCase.transaction(requires_new: true) { FulfillDeletionJob.perform_now(@entry.id) }
    end
    assert_instance_of PG::CheckViolation, failure.cause
    assert_equal 2, SampleRecord.where(subject_ref: @entry.subject_ref).count
    assert_equal ["queued"], @entry.case_events.pluck(:state)

    connection.remove_check_constraint :case_events, name: "reject_receipt"
    2.times { FulfillDeletionJob.perform_now(@entry.id) }
    assert_equal [["queued", nil], ["completed", 2]], @entry.case_events.order(:id).pluck(:state, :deleted_count)
  end

  test "an already empty subject completes with a count of zero" do
    empty = DeletionCase.intake!(request_key: "req-empty", subject_ref: "sample-0000")
    FulfillDeletionJob.perform_now(empty.id)
    assert_equal 0, empty.case_events.find_by!(state: "completed").deleted_count
  end
end
