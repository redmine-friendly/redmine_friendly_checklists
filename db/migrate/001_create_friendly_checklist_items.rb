# frozen_string_literal: true

class CreateFriendlyChecklistItems < ActiveRecord::Migration[7.2]
  def change
    create_table :friendly_checklist_items do |t|
      t.integer :issue_id, null: false
      t.string :subject, null: false, limit: 512
      t.boolean :is_section, null: false, default: false
      t.integer :position, null: false
      t.boolean :is_done, null: false, default: false
      t.integer :done_by_id
      t.datetime :done_at
      t.integer :assigned_to_id
      t.date :due_date
      t.integer :author_id
      t.integer :legacy_id
      t.timestamps
    end
    add_index :friendly_checklist_items, [:issue_id, :position], name: 'idx_fcl_items_issue_position'
    add_index :friendly_checklist_items, [:issue_id, :is_section, :is_done], name: 'idx_fcl_items_progress'
    add_index :friendly_checklist_items, [:assigned_to_id, :is_done], name: 'idx_fcl_items_assignee'
    add_index :friendly_checklist_items, :legacy_id, unique: true, name: 'idx_fcl_items_legacy'
    add_foreign_key :friendly_checklist_items, :issues, column: :issue_id, on_delete: :cascade
  end
end
