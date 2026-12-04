class CreateDeletionCases < ActiveRecord::Migration[8.1]
  def change
    create_table :deletion_cases do |t|
      t.string :request_key, null: false
      t.string :subject_ref, null: false
      t.index :request_key, unique: true
    end

    create_table :case_events do |t|
      t.references :deletion_case, null: false, foreign_key: true, index: false
      t.string :state, null: false
      t.integer :deleted_count
      t.datetime :created_at, null: false
      t.index %i[deletion_case_id state], unique: true
      t.check_constraint "(state = 'queued' AND deleted_count IS NULL) OR " \
        "(state = 'completed' AND deleted_count IS NOT NULL AND deleted_count >= 0)",
        name: "valid_case_event"
    end

    create_table :sample_records do |t|
      t.string :subject_ref, null: false
      t.string :label, null: false
      t.index %i[subject_ref label], unique: true
    end
  end
end
