# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class FriendlyChecklistItemTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :watchers

  def setup
    @issue = Issue.find(1)
    @dev = User.find(3) # member of project 1, assignable
  end

  def build(attrs = {})
    @issue.friendly_checklist_items.build({ subject: 'Objednat HW', position: 1 }.merge(attrs))
  end

  def test_subject_is_stripped_and_required
    item = build(subject: '   ')
    assert_not item.valid?
    item.subject = '  Koupit  '
    assert item.valid?
    assert_equal 'Koupit', item.subject
  end

  def test_subject_max_512
    assert_not build(subject: 'a' * 513).valid?
    assert build(subject: 'a' * 512).valid?
  end

  def test_section_is_normalized
    item = build(is_section: true, is_done: true, assigned_to_id: @dev.id, due_date: Date.today, done_by_id: 1, done_at: Time.current)
    item.valid?
    assert_not item.is_done
    assert_nil item.assigned_to_id
    assert_nil item.due_date
    assert_nil item.done_by_id
    assert_nil item.done_at
  end

  def test_not_done_clears_done_fields
    item = build(is_done: false, done_by_id: 1, done_at: Time.current)
    item.valid?
    assert_nil item.done_by_id
    assert_nil item.done_at
  end

  def test_assignee_must_be_assignable
    item = build(assigned_to_id: @dev.id)
    assert item.valid?, item.errors.full_messages.inspect
    stranger = User.generate!
    item.assigned_to_id = stranger.id
    assert_not item.valid?
    assert item.errors[:assigned_to].any?
  end

  def test_existing_assignee_kept_when_no_longer_assignable
    item = build(assigned_to_id: @dev.id)
    item.save!
    Member.where(user_id: @dev.id, project_id: 1).destroy_all
    item.reload.subject = 'Jiny text'
    assert item.valid?, 'unchanged assignee must not be revalidated'
  end

  def test_skip_assignee_validation_flag
    item = build(assigned_to_id: User.generate!.id)
    item.skip_assignee_validation = true
    assert item.valid?
  end

  def test_assignee_becomes_issue_watcher
    item = build(assigned_to_id: @dev.id)
    item.save!
    assert @issue.reload.watched_by?(@dev)
  end

  def test_position_defaults_to_end
    build(position: 1).save!
    item = @issue.friendly_checklist_items.build(subject: 'Druha')
    item.save!
    assert_equal 2, item.position
  end

  def test_issue_association_order_and_delete
    b = build(subject: 'B', position: 2)
    b.save!
    a = @issue.friendly_checklist_items.create!(subject: 'A', position: 1)
    assert_equal [a.id, b.id], @issue.reload.friendly_checklist_items.map(&:id)
    @issue.destroy
    assert_equal 0, FriendlyChecklistItem.where(issue_id: 1).count
  end

  def test_scopes
    build(subject: 'S', is_section: true, position: 1).save!
    build(subject: 'Open', position: 2).save!
    build(subject: 'Done', position: 3, is_done: true).save!
    assert_equal %w[Open Done], @issue.friendly_checklist_items.items.map(&:subject)
    assert_equal %w[Open], @issue.friendly_checklist_items.open_items.map(&:subject)
  end

  def test_assignee_predicate_user_and_group
    group = Group.generate!
    group.users << @dev
    item = build(assigned_to_id: @dev.id)
    assert item.assignee?(@dev)
    assert_not item.assignee?(User.find(2))
    item.assigned_to_id = group.id
    assert item.assignee?(@dev.reload)
    item.is_section = true
    assert_not item.assignee?(@dev)
  end

  def insert_items(count)
    now = Time.current
    rows = (1..count).map do |i|
      { issue_id: @issue.id, subject: "I#{i}", position: i, is_section: false, is_done: false, created_at: now, updated_at: now }
    end
    FriendlyChecklistItem.insert_all(rows)
  end

  def test_limit_counts_persisted_items
    insert_items(499)
    issue = Issue.find(1)
    2.times { |i| issue.friendly_checklist_items.build(subject: "N#{i}") }
    assert_not issue.valid?
    assert issue.errors[:base].any?
    issue = Issue.find(1)
    issue.friendly_checklist_items.build(subject: 'N')
    assert issue.valid?, issue.errors.full_messages.inspect
  end

  def test_group_assignee_watcher
    group = Group.generate!
    Member.create!(principal: group, project_id: 1, role_ids: [1])
    with_settings(issue_group_assignment: '1') do
      item = build(assigned_to_id: group.id)
      assert item.valid?, item.errors.full_messages.inspect
      item.save!
    end
    assert_equal 1, Watcher.where(watchable_type: 'Issue', watchable_id: 1, user_id: group.id).count
  end
end
