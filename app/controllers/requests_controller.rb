class RequestsController < ActionController::Base
  skip_forgery_protection only: :create

  def create
    return head :unsupported_media_type unless request.media_type == "application/json"

    entry = DeletionCase.intake!(
      request_key: request.headers["Idempotency-Key"],
      subject_ref: request.request_parameters["subject_ref"]
    )
    render json: { id: entry.id, status_url: request_path(entry) },
      location: request_path(entry), status: entry.previously_new_record? ? :created : :ok
  rescue ActiveRecord::RecordInvalid
    render json: { error: "Use a req- key and a subject_ref such as sample-0001." }, status: 422
  rescue DeletionCase::KeyConflict
    render json: { error: "This key belongs to another subject." }, status: :conflict
  end

  def show
    @entry = DeletionCase.find(params[:id])
    @history = @entry.case_events.order(:id).to_a
    respond_to do |format|
      format.html
      format.json do
        render json: {
          id: @entry.id, subject_ref: @entry.subject_ref, status: @history.last.state,
          history: @history.map { |event|
            { state: event.state, at: event.created_at.iso8601(6), deleted_count: event.deleted_count }
          }
        }
      end
    end
  end
end
