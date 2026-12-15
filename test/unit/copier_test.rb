# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class CopierTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :watchers

  def setup
    @source = Issue.find(1)
    @source.friendly_checklist_items.create!(subject: 'S', position: 1, is_section: true)
    @source.friendly_checklist_items.create!(subject: 'A', position: 2, is_done: true, assigned_to_id: 3, due_date: Date.today)
    @seer = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_c_seer')
    @blind = member_with([], 'fcl_c_blind')
  end

  def test_copy_keeps_text_and_sections_only
    User.current = @seer
    copy = Issue.new.copy_from(@source)
    items = copy.friendly_checklist_items.to_a
    assert_equal %w[S A], items.map(&:subject)
    assert_equal [true, false], items.map(&:is_section)
    assert items.none?(&:is_done)
    assert items.all? { |i| i.assigned_to_id.nil? && i.due_date.nil? && i.legacy_id.nil? }
    assert_equal [1, 2], items.map(&:position)
  end

  def test_copy_without_view_permission_copies_nothing
    User.current = @blind
    copy = Issue.new.copy_from(@source)
    assert_empty copy.friendly_checklist_items.to_a
  end

  def test_project_copy_does_not_duplicate
    User.current = User.find(1)
    target = Project.generate!
    target.enabled_module_names = Project.find(1).enabled_module_names
    target.trackers = Project.find(1).trackers
    target.save!
    target.copy(Project.find(1), only: ['issues'])
    copied = target.issues.find_by(subject: @source.subject)
    assert_equal %w[S A], copied.friendly_checklist_items.map(&:subject)
  end

  def test_issue_copy_without_edit_on_target_drops_items
    viewer = member_with([:view_friendly_checklists], 'fcl_c_viewer')
    User.current = viewer
    copy = @source.copy({}, subtasks: false)
    copy.save!
    assert_empty copy.reload.friendly_checklist_items.to_a
  end

  def test_issue_copy_with_edit_on_target_keeps_items
    User.current = @seer
    copy = @source.copy({}, subtasks: false)
    copy.save!
    assert_equal %w[S A], copy.reload.friendly_checklist_items.map(&:subject)
  end

  def test_copy_with_subtasks_copies_child_checklists
    child = Issue.generate!(project_id: 1, tracker_id: 1, parent_issue_id: @source.id, subject: 'Podukol')
    child.friendly_checklist_items.create!(subject: 'C', position: 1)
    User.current = @seer
    copy = @source.reload.copy({}, subtasks: true)
    copy.save!
    copied_child = copy.reload.children.find_by(subject: 'Podukol')
    assert copied_child, 'subtask not copied'
    assert_equal %w[C], copied_child.friendly_checklist_items.map(&:subject)
    assert_equal %w[S A], copy.friendly_checklist_items.map(&:subject)
    assert_equal %w[C], child.reload.friendly_checklist_items.map(&:subject)
  end

  def test_copy_to_project_without_edit_drops_items
    target = Project.find(2)
    target.trackers << Tracker.find(1) unless target.trackers.include?(Tracker.find(1))
    role = Role.generate!(permissions: %i[view_issues add_issues edit_issues copy_issues view_friendly_checklists])
    Member.create!(principal: @seer, project: target, roles: [role])
    User.current = @seer.reload
    copy = @source.copy(project: target, tracker_id: 1)
    copy.save!
    assert_equal target, copy.project
    assert_empty copy.reload.friendly_checklist_items.to_a
  end

  def test_copy_to_project_with_edit_keeps_items
    target = Project.find(2)
    target.trackers << Tracker.find(1) unless target.trackers.include?(Tracker.find(1))
    role = Role.generate!(permissions: %i[view_issues add_issues edit_issues copy_issues] + FriendlyChecklistsTestHelper::ALL_PERMS)
    Member.create!(principal: @seer, project: target, roles: [role])
    User.current = @seer.reload
    copy = @source.copy(project: target, tracker_id: 1)
    copy.save!
    assert_equal target, copy.project
    assert_equal %w[S A], copy.reload.friendly_checklist_items.map(&:subject)
  end

  def copy_ratio(items)
    @source.friendly_checklist_items.delete_all
    items.each_with_index { |(s, sec, done), i| @source.friendly_checklist_items.create!(subject: s, is_section: sec, is_done: done, position: i + 1) }
    @source.update_columns(done_ratio: 70)
    User.current = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, "fcl_cr_#{SecureRandom.hex(3)}")
    copy = with_fcl_settings('auto_done_ratio' => '1') do
      c = @source.reload.copy({}, subtasks: false)
      c.save!
      c
    end
    copy.reload.done_ratio
  end

  def test_copy_done_ratio_rules
    assert_equal 0, copy_ratio([['A', false, true], ['B', false, true]]), 'done items are copied unticked'
    assert_equal 0, copy_ratio([['A', false, true], ['B', false, false]])
    assert_equal 70, copy_ratio([['S', true, false]]), 'sections only keep the copied value'
    assert_equal 70, copy_ratio([]), 'empty keeps the copied value'
  end
end
