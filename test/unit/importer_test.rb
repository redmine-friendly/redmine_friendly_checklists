# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ImporterTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details

  SRC = 'fcl_test_src'
  TPL = 'fcl_test_tpl'

  def setup
    c = ActiveRecord::Base.connection
    c.create_table(SRC, force: true) do |t|
      t.boolean :is_done, default: false
      t.text :subject
      t.integer :position
      t.integer :issue_id
      t.boolean :is_section, default: false
      t.integer :assigned_to_id
      t.date :due_date
      t.timestamps
    end
    c.create_table(TPL, force: true) { |t| t.string :name }
  end

  def row(attrs, table = SRC)
    now = Time.current
    ActiveRecord::Base.connection.insert(
      "INSERT INTO #{table} (#{attrs.keys.join(',')}, created_at, updated_at) VALUES " \
      "(#{attrs.values.map { |v| ActiveRecord::Base.connection.quote(v) }.join(',')}, #{ActiveRecord::Base.connection.quote(now)}, #{ActiveRecord::Base.connection.quote(now)})"
    )
    ActiveRecord::Base.connection.select_value("SELECT MAX(id) FROM #{table}").to_i
  end

  def importer
    FriendlyChecklists::Importer.new(source_table: SRC, templates_table: TPL)
  end

  def test_audit_writes_nothing
    row(issue_id: 1, subject: 'A', position: 0)
    result = importer.audit
    assert_empty result.blocking
    assert_equal 1, result.stats[:source_rows]
    assert_equal 0, FriendlyChecklistItem.count
  end

  def test_apply_maps_fields_positions_and_is_idempotent
    a = row(issue_id: 1, subject: 'A', position: 5, is_done: true, assigned_to_id: 3, due_date: '2026-09-20')
    row(issue_id: 1, subject: 'Sekce', position: 1, is_section: true, is_done: true)
    importer.apply!(force: true)
    items = Issue.find(1).friendly_checklist_items.to_a
    assert_equal %w[Sekce A], items.map(&:subject)
    assert_equal [1, 2], items.map(&:position)
    assert_not items.first.is_done, 'section normalized'
    assert_equal a, items.last.legacy_id
    assert_equal 3, items.last.assigned_to_id
    assert_equal Date.new(2026, 9, 20), items.last.due_date
    assert_no_difference 'FriendlyChecklistItem.count' do
      importer.apply!(force: true)
    end
  end

  def test_import_into_empty_table_keeps_legacy_ids
    probe = Issue.find(1).friendly_checklist_items.create!(subject: 'probe', position: 1)
    probe.destroy
    a = row(issue_id: 1, subject: 'A', position: 1)
    b = row(issue_id: 2, subject: 'B', position: 1)
    ActiveRecord::Base.connection.execute("UPDATE #{SRC} SET id = #{probe.id + 100} WHERE id = #{a}")
    ActiveRecord::Base.connection.execute("UPDATE #{SRC} SET id = #{probe.id + 200} WHERE id = #{b}")
    a = probe.id + 100
    b = probe.id + 200
    assert_equal 0, FriendlyChecklistItem.count
    importer.apply!(force: true)
    assert_equal [[a, a], [b, b]], FriendlyChecklistItem.order(:id).map { |i| [i.id, i.legacy_id] }
    native = Issue.find(1).friendly_checklist_items.create!(subject: 'native', position: 9)
    assert_operator native.id, :>, b, 'pk sequence reset after explicit ids'
  end

  def test_import_into_non_empty_table_gets_new_ids
    existing = Issue.find(3).friendly_checklist_items.create!(subject: 'native', position: 1)
    a = row(issue_id: 1, subject: 'A', position: 1)
    a2 = row(issue_id: 1, subject: 'A2', position: 2)
    importer.apply!(force: true)
    imported = FriendlyChecklistItem.where.not(legacy_id: nil).order(:legacy_id).to_a
    assert_equal [a, a2], imported.map(&:legacy_id)
    assert imported.all? { |i| i.id > existing.id }, 'new ids from the sequence'
  end

  def test_incremental_import_keeps_contiguous_positions
    row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    row(issue_id: 1, subject: 'B', position: 1)
    importer.apply!(force: true)
    assert_equal [['A', 1], ['B', 2]], Issue.find(1).friendly_checklist_items.map { |i| [i.subject, i.position] }
  end

  def test_native_items_follow_imported_ones
    Issue.find(1).friendly_checklist_items.create!(subject: 'native', position: 1)
    row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    assert_equal %w[A native], Issue.find(1).friendly_checklist_items.map(&:subject)
    assert_equal [1, 2], Issue.find(1).friendly_checklist_items.map(&:position)
  end

  def test_null_issue_and_bad_boolean_block
    row(issue_id: nil, subject: 'A', position: 0)
    assert importer.audit.blocking.any? { |m| m.include?('NULL') }
  end

  def test_not_assignable_assignee_warned_and_kept
    stranger = User.generate!
    row(issue_id: 1, subject: 'A', position: 0, assigned_to_id: stranger.id)
    result = importer.apply!(force: true)
    assert result.warnings.any? { |m| m.include?('no longer assignable') }
    assert_equal stranger.id, FriendlyChecklistItem.find_by(subject: 'A').assigned_to_id
  end

  def test_templates_count_always_reported
    assert_equal 0, importer.audit.stats[:templates]
  end

  def test_conflicting_existing_row_blocks
    a = row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    FriendlyChecklistItem.find_by(legacy_id: a).update_column(:subject, 'zmeneno')
    result = importer.audit
    assert result.blocking.any? { |m| m.include?('conflict') }
    assert_raises(FriendlyChecklists::Importer::Blocked) { importer.apply!(force: true) }
  end

  def test_templates_block
    ActiveRecord::Base.connection.insert("INSERT INTO #{TPL} (name) VALUES ('t')")
    row(issue_id: 1, subject: 'A', position: 0)
    assert importer.audit.blocking.any? { |m| m.include?('template') }
  end

  def test_blank_and_too_long_subject_block
    row(issue_id: 1, subject: '  ', position: 0)
    assert importer.audit.blocking.any?
  end

  def test_missing_issue_and_principal_warn
    row(issue_id: 999_999, subject: 'A', position: 0)
    row(issue_id: 1, subject: 'B', position: 0, assigned_to_id: 999_998)
    result = importer.apply!(force: true)
    assert result.warnings.any? { |m| m.include?('999999') }
    assert result.warnings.any? { |m| m.include?('999998') }
    assert_nil FriendlyChecklistItem.find_by(subject: 'B').assigned_to_id
    assert_nil FriendlyChecklistItem.find_by(subject: 'A')
  end

  def test_done_by_from_last_unreverted_legacy_tick
    id = row(issue_id: 1, subject: 'A', position: 0, is_done: true)
    add_legacy(User.find(2), 3.days.ago, [{ id: id, subject: 'A', is_done: false }], [{ id: id, subject: 'A', is_done: true }])
    add_legacy(User.find(3), 2.days.ago, [{ id: id, subject: 'A', is_done: true }], [{ id: id, subject: 'A', is_done: false }])
    t = 1.day.ago.change(usec: 0)
    add_legacy(User.find(2), t, [{ id: id, subject: 'A', is_done: false }], [{ id: id, subject: 'A', is_done: true }])
    importer.apply!(force: true)
    item = FriendlyChecklistItem.find_by(legacy_id: id)
    assert_equal 2, item.done_by_id
    assert_equal t.to_i, item.done_at.to_i
  end

  def test_not_done_item_has_no_done_fields_and_no_journals_created
    id = row(issue_id: 1, subject: 'A', position: 0, is_done: false)
    add_legacy(User.find(2), 1.day.ago, [{ id: id, subject: 'A', is_done: false }], [{ id: id, subject: 'A', is_done: true }])
    assert_no_difference 'Journal.count' do
      importer.apply!(force: true)
    end
    assert_nil FriendlyChecklistItem.find_by(legacy_id: id).done_by_id
  end

  def test_unparseable_legacy_journal_is_warned
    row(issue_id: 1, subject: 'A', position: 0)
    j = add_legacy(User.find(2), 1.day.ago, [], [])
    j.details.first.update_column(:value, '[{"id":')
    assert importer.audit.warnings.any? { |m| m.include?(j.id.to_s) }
  end

  def test_role_permissions_mapped
    role = Role.find(1)
    role.add_permission!(:view_checklists, :done_checklists)
    row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    role.reload
    assert role.has_permission?(:view_friendly_checklists)
    assert role.has_permission?(:done_friendly_checklists)
    assert role.has_permission?(:view_checklists), 'legacy permissions are not removed'
  end

  def test_apply_blocked_when_plugin_enabled_unless_forced
    row(issue_id: 1, subject: 'A', position: 0)
    with_fcl_settings('enabled' => '1') do
      e = assert_raises(FriendlyChecklists::Importer::Blocked) { importer.apply! }
      assert_match(/already enabled/, e.message)
      assert_equal 0, FriendlyChecklistItem.count
      importer.apply!(force: true)
      assert_equal 1, FriendlyChecklistItem.count
    end
  end

  def test_too_long_subject_blocks
    row(issue_id: 1, subject: 'x' * 513, position: 0)
    assert importer.audit.blocking.any? { |m| m.include?('subject blank or longer than 512') }
  end

  def test_blank_subject_blocks_with_message
    row(issue_id: 1, subject: '  ', position: 0)
    assert importer.audit.blocking.any? { |m| m.include?('subject blank or longer than 512') }
  end

  def test_invalid_due_date_blocks
    c = ActiveRecord::Base.connection
    c.create_table('fcl_test_src2', force: true) do |t|
      t.boolean :is_done
      t.string :subject
      t.integer :position
      t.integer :issue_id
      t.boolean :is_section
      t.string :due_date
      t.timestamps
    end
    row({ issue_id: 1, subject: 'A', position: 0, is_done: false, is_section: false, due_date: 'banana' }, 'fcl_test_src2')
    result = FriendlyChecklists::Importer.new(source_table: 'fcl_test_src2', templates_table: TPL).audit
    assert result.blocking.any? { |m| m.include?('invalid due_date "banana"') }
  end

  def test_null_boolean_blocks
    c = ActiveRecord::Base.connection
    row(issue_id: 1, subject: 'A', position: 0)
    c.execute("UPDATE #{SRC} SET is_done = NULL")
    assert importer.audit.blocking.any? { |m| m.include?('invalid boolean') }
  end

  def test_missing_source_table_blocks
    result = FriendlyChecklists::Importer.new(source_table: 'fcl_nope', templates_table: TPL).audit
    assert result.blocking.any? { |m| m.include?('fcl_nope does not exist') }
  end

  def test_missing_required_column_blocks_without_crash
    c = ActiveRecord::Base.connection
    c.create_table('fcl_test_src3', force: true) do |t|
      t.string :subject
      t.integer :issue_id
      t.timestamps
    end
    result = FriendlyChecklists::Importer.new(source_table: 'fcl_test_src3', templates_table: TPL).audit
    assert result.blocking.any? { |m| m.include?('missing required columns') && m.include?('is_section') }
  end

  def test_warnings_section_null_position_and_limit
    row(issue_id: 1, subject: 'S', position: 0, is_section: true, is_done: true)
    row(issue_id: 1, subject: 'N', position: nil)
    FriendlyChecklists::MAX_PER_ISSUE.times { |i| row(issue_id: 2, subject: "i#{i}", position: i) }
    w = importer.audit.warnings
    assert w.any? { |m| m.include?('section with done/assignee/due normalized') }
    assert w.any? { |m| m.include?('position is NULL') }
    row(issue_id: 2, subject: 'over', position: 999)
    assert importer.audit.warnings.any? { |m| m.include?('issue 2: 501 items exceed the limit of 500') }
  end

  def test_conflict_when_legacy_row_moved_to_other_issue
    a = row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    ActiveRecord::Base.connection.execute("UPDATE #{SRC} SET issue_id = 2 WHERE id = #{a}")
    assert importer.audit.blocking.any? { |m| m.include?('conflict') }
  end

  def test_edit_checklists_mapped
    role = Role.find(1)
    role.add_permission!(:edit_checklists)
    row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    assert role.reload.has_permission?(:edit_friendly_checklists)
  end

  def test_audit_reports_role_counts
    Role.find(1).add_permission!(:view_checklists)
    counts = importer.audit.stats[:legacy_roles]
    assert counts[:view_checklists] >= 1
    assert_equal 0, counts[:edit_checklists]
  end

  def test_verification_failure_rolls_back_everything
    role = Role.find(1)
    role.add_permission!(:view_checklists)
    row(issue_id: 1, subject: 'A', position: 0)
    bad = Class.new(FriendlyChecklists::Importer) do
      def digest_item(item)
        [item.issue_id, 'different', false, nil, nil, nil]
      end
    end.new(source_table: SRC, templates_table: TPL)
    e = assert_raises(FriendlyChecklists::Importer::VerificationFailed) { bad.apply!(force: true) }
    assert_match(/VERIFICATION FAILED/, e.message)
    assert_equal 0, FriendlyChecklistItem.count
    assert_not Role.find(1).has_permission?(:view_friendly_checklists)
  end

  def test_freeze_then_import_leaves_friendly_permissions
    role = Role.find(1)
    role.add_permission!(:view_checklists, :done_checklists, :edit_checklists)
    FriendlyChecklists::LegacyPermissions.freeze!
    row(issue_id: 1, subject: 'A', position: 0)
    importer.apply!(force: true)
    role.reload
    assert role.has_permission?(:view_friendly_checklists)
    assert role.has_permission?(:done_friendly_checklists)
    assert role.has_permission?(:edit_friendly_checklists)
  end

  private

  def add_legacy(user, time, old, new)
    j = Journal.new(journalized: Issue.find(1), user: user, notes: '')
    j.notify = false
    j.details.build(property: 'attr', prop_key: 'checklist', old_value: old.to_json, value: new.to_json)
    j.save!
    j.update_column(:created_on, time)
    j
  end
end
