# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class WriterTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  W = FriendlyChecklists::Writer

  def setup
    @issue = Issue.find(1)
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_w_editor')
    @viewer = member_with([:view_friendly_checklists], 'fcl_w_viewer')
    User.current = @editor
  end

  def writer(user = @editor)
    W.new(Issue.find(@issue.id), user)
  end

  def item(subject = 'A')
    writer.add_items([{ subject: subject }]).first
  end

  def test_add_items_appends_positions_and_history
    writer.add_items([{ subject: 'A' }])
    list = writer.add_items([{ subject: 'Sekce', is_section: '1' }, { subject: 'B' }])
    assert_equal [2, 3], list.map(&:position)
    assert list.first.is_section
    assert_equal @editor.id, list.last.author_id
    j = Journal.where(journalized: @issue).order(:id).last
    assert_equal 3, j.details.where(property: 'friendly_checklist').count, 'merged into one journal'
  end

  def test_add_items_requires_edit
    assert_raises(FriendlyChecklists::NotAuthorized) { writer(@viewer).add_items([{ subject: 'A' }]) }
  end

  def test_add_items_limits
    assert_raises(FriendlyChecklists::Invalid) { writer.add_items([]) }
    too_many = Array.new(101) { |i| { subject: "x#{i}" } }
    assert_raises(FriendlyChecklists::LimitExceeded) { writer.add_items(too_many) }
    FriendlyChecklistItem.insert_all(Array.new(500) { |i| { issue_id: @issue.id, subject: "y#{i}", position: i + 1, created_at: Time.current, updated_at: Time.current } })
    assert_raises(FriendlyChecklists::LimitExceeded) { writer.add_items([{ subject: 'over' }]) }
  end

  def test_toggle_sets_done_fields_and_is_idempotent
    it = item
    writer.toggle(it.id, true)
    it.reload
    assert it.is_done
    assert_equal @editor.id, it.done_by_id
    assert it.done_at
    details_before = JournalDetail.where(property: 'friendly_checklist', prop_key: it.id.to_s).count
    writer.toggle(it.id, true)
    assert_equal details_before, JournalDetail.where(property: 'friendly_checklist', prop_key: it.id.to_s).count,
                 'toggle to same state must not add history'
    writer.toggle(it.id, false)
    it.reload
    assert_not it.is_done
    assert_nil it.done_by_id
  end

  def test_toggle_section_is_invalid
    sec = writer.add_items([{ subject: 'S', is_section: true }]).first
    assert_raises(FriendlyChecklists::Invalid) { writer.toggle(sec.id, true) }
  end

  def test_toggle_by_assignee_without_done_permission
    it = item
    writer.update_item(it.id, assigned_to_id: @viewer.id)
    writer(@viewer).toggle(it.id, true)
    assert it.reload.is_done
  end

  def test_toggle_forbidden
    it = item
    assert_raises(FriendlyChecklists::NotAuthorized) { writer(@viewer).toggle(it.id, true) }
  end

  def test_item_of_other_issue_not_found
    other = Issue.find(2).friendly_checklist_items.create!(subject: 'cizi', position: 1)
    assert_raises(ActiveRecord::RecordNotFound) { writer.toggle(other.id, true) }
  end

  def test_update_item_fields_and_bad_date
    it = item
    writer.update_item(it.id, subject: ' Novy ', due_date: '2026-10-01', assigned_to_id: '3')
    it.reload
    assert_equal 'Novy', it.subject
    assert_equal Date.new(2026, 10, 1), it.due_date
    assert_equal 3, it.assigned_to_id
    assert_raises(FriendlyChecklists::Invalid) { writer.update_item(it.id, due_date: 'banana') }
    writer.update_item(it.id, due_date: '', assigned_to_id: '')
    assert_nil it.reload.due_date
    assert_nil it.assigned_to_id
  end

  def test_update_item_ignores_unknown_keys
    it = item
    writer.update_item(it.id, subject: 'x', is_done: true, issue_id: 2)
    it.reload
    assert_not it.is_done
    assert_equal @issue.id, it.issue_id
  end

  def test_update_invalid_assignee_raises_record_invalid
    it = item
    assert_raises(ActiveRecord::RecordInvalid) { writer.update_item(it.id, assigned_to_id: User.generate!.id) }
  end

  def test_destroy_renumbers_and_keeps_history
    a = item('A')
    item('B')
    c = item('C')
    writer.destroy_item(a.id)
    assert_equal [1, 2], @issue.friendly_checklist_items.reload.map(&:position)
    assert_equal 2, c.reload.position
    d = JournalDetail.where(property: 'friendly_checklist', prop_key: a.id.to_s).order(:id).last
    assert_nil d.value
    assert_equal 'A', JSON.parse(d.old_value)['subject']
  end

  def test_reorder_full_permutation_only
    a = item('A')
    b = item('B')
    c = item('C')
    writer.reorder([c.id, a.id, b.id])
    assert_equal %w[C A B], @issue.friendly_checklist_items.reload.map(&:subject)
    assert_raises(FriendlyChecklists::Invalid) { writer.reorder([c.id, a.id]) }
    assert_raises(FriendlyChecklists::Invalid) { writer.reorder([c.id, a.id, a.id]) }
    foreign = Issue.find(2).friendly_checklist_items.create!(subject: 'z', position: 1)
    assert_raises(FriendlyChecklists::Invalid) { writer.reorder([c.id, a.id, foreign.id]) }
  end

  def test_write_bumps_lock_version_and_updated_on
    it = item
    issue = Issue.find(@issue.id)
    version = issue.lock_version
    travel_to(1.minute.from_now) { writer.toggle(it.id, true) }
    fresh = Issue.find(@issue.id)
    assert_equal version + 1, fresh.lock_version
    assert fresh.updated_on > issue.updated_on
  end

  def test_reorder_bumps_lock_version_only_when_changed
    a = item('A')
    b = item('B')
    v = Issue.find(@issue.id).lock_version
    writer.reorder([a.id, b.id])
    assert_equal v, Issue.find(@issue.id).lock_version, 'same order = no-op'
    writer.reorder([b.id, a.id])
    assert_equal v + 1, Issue.find(@issue.id).lock_version
  end

  def test_writes_lock_issue_and_item_rows
    it = item
    sql = []
    counter = ->(*, payload) { sql << payload[:sql] }
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { writer.toggle(it.id, true) }
    assert sql.any? { |s| s =~ /FROM "issues".*FOR UPDATE/m }, 'issue row must be locked'
    assert sql.any? { |s| s =~ /FROM "friendly_checklist_items".*FOR UPDATE/m }, 'item row must be locked'
  end

  def test_stale_issue_form_conflicts_after_toggle
    it = item
    stale = Issue.find(@issue.id)
    writer.toggle(it.id, true)
    stale.subject = 'Prepsano ze stareho formulare'
    assert_raises(ActiveRecord::StaleObjectError) { stale.save }
  end

  def test_toggle_normalizes_done_value
    it = item
    writer.toggle(it.id, '1')
    it.reload
    done_at = it.done_at
    lock = Issue.find(@issue.id).lock_version
    count = JournalDetail.where(property: 'friendly_checklist', prop_key: it.id.to_s).count
    writer.toggle(it.id, '1')
    it.reload
    assert_equal lock, Issue.find(@issue.id).lock_version
    assert_equal done_at, it.done_at
    assert_equal count, JournalDetail.where(property: 'friendly_checklist', prop_key: it.id.to_s).count
    writer.toggle(it.id, '0')
    assert_not it.reload.is_done
    lock = Issue.find(@issue.id).lock_version
    writer.toggle(it.id, false)
    writer.toggle(it.id, nil)
    assert_equal lock, Issue.find(@issue.id).lock_version
    assert_not it.reload.is_done
  end

  def test_reorder_rejects_non_integer_ids
    it = item
    assert_raises(FriendlyChecklists::Invalid) { writer.reorder(["#{it.id}x"]) }
  end
end
