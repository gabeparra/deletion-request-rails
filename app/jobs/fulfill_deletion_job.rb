class FulfillDeletionJob < ActiveJob::Base
  queue_as :deletions
  # Intake and Solid Queue share a PostgreSQL transaction and connection pool.
  self.enqueue_after_transaction_commit = false
  retry_on ActiveRecord::Deadlocked, wait: 1.second, attempts: 3

  def perform(case_id)
    entry = DeletionCase.find(case_id)
    entry.with_lock do
      return if entry.case_events.exists?(state: "completed")

      count = SampleRecord.where(subject_ref: entry.subject_ref).delete_all
      entry.case_events.create!(state: "completed", deleted_count: count)
    end
  end
end
