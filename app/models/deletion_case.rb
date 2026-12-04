class DeletionCase < ApplicationRecord
  class KeyConflict < StandardError; end

  has_many :case_events
  validates :subject_ref, format: { with: /\Asample-[0-9]{4}\z/ }
  validates :request_key, format: { with: /\Areq-[a-z0-9][a-z0-9-]{0,39}\z/ }

  def self.intake!(request_key:, subject_ref:)
    transaction do
      entry = create_or_find_by!(request_key: request_key) { |row| row.subject_ref = subject_ref }
      raise KeyConflict if entry.subject_ref != subject_ref

      if entry.previously_new_record?
        entry.case_events.create!(state: "queued")
        # A refused enqueue must roll back intake as well.
        raise ActiveJob::EnqueueError unless FulfillDeletionJob.perform_later(entry.id)
      end
      entry
    end
  end
end
