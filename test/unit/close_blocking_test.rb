# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class CloseBlockingTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers, :issue_relations

  CLOSED = 5

  def setup
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_c_editor')
    User.current = @editor
    @issue = Issue.find(1)
    assert_not @issue.closed?
  end

  def on(&block)
    with_fcl_settings('block_closing' => '1', &block)
  end

  def add(issue, subject, done: false, section: false)
    issue.friendly_checklist_items.create!(subject: subject, is_done: done, is_section: section,
                                           position: issue.friendly_checklist_items.count + 1)
  end

  def close(issue)
    issue = Issue.find(issue.id)
    issue.status_id = CLOSED
    issue
  end

  def test_blocks_open_item_with_count
    add(@issue, 'A')
    add(@issue, 'B', done: true)
    on do
      issue = close(@issue)
      assert_not issue.valid?
      assert_includes issue.errors[:base], I18n.t(:fcl_error_close_open_items, count: 1)
    end
  end

  def test_option_off_and_admin_pass
    add(@issue, 'A')
    with_fcl_settings('block_closing' => '0') { assert close(@issue).valid? }
    on do
      User.current = User.find(1)
      assert close(@issue).valid?
    end
  end

  def test_sections_only_and_all_done_pass
    add(@issue, 'S', section: true)
    on { assert close(@issue).valid? }
    add(@issue, 'A', done: true)
    on { assert close(@issue).valid? }
  end

  def test_already_closed_issue_can_be_edited_and_moved_between_closed_states
    add(@issue, 'A')
    @issue.update_columns(status_id: CLOSED)
    on do
      issue = Issue.find(@issue.id)
      issue.subject = 'Edit'
      assert issue.valid?
      issue.status_id = 6
      assert issue.valid?
    end
  end

  def test_tracker_change_with_close_is_blocked
    add(@issue, 'A')
    on do
      issue = close(@issue)
      issue.tracker_id = 2
      assert_not issue.valid?
    end
  end

  def test_message_without_count_for_user_without_view
    add(@issue, 'A')
    User.current = member_with([], 'fcl_c_noview')
    on do
      issue = close(@issue)
      assert_not issue.valid?
      assert_includes issue.errors[:base], I18n.t(:fcl_error_close_open_checklist)
    end
  end

  def test_new_closed_issue_with_open_form_items_is_blocked
    on do
      issue = Issue.new(project_id: 1, tracker_id: 1, author: @editor, subject: 'N', priority_id: 5, status_id: CLOSED)
      issue.friendly_checklist_items.build(subject: 'A', position: 1, author: @editor)
      assert_not issue.valid?
      assert_includes issue.errors[:base], I18n.t(:fcl_error_close_open_items, count: 1)
    end
  end

  def test_closed_copy_without_edit_permission_passes
    add(@issue, 'A')
    User.current = member_with([:view_friendly_checklists], 'fcl_c_copier')
    on do
      copy = Issue.new.copy_from(@issue)
      copy.status_id = CLOSED
      assert copy.valid?, copy.errors.full_messages.inspect
      assert_empty copy.friendly_checklist_items.target
    end
  end

  def test_closing_copy_of_open_issue_with_open_item_is_blocked
    add(@issue, 'A')
    on do
      copy = Issue.new.copy_from(@issue)
      copy.status_id = CLOSED
      assert_not copy.valid?
      assert_includes copy.errors[:base], I18n.t(:fcl_error_close_open_items, count: 1)
    end
  end

  def test_move_and_close_without_view_in_target_hides_count
    add(@issue, 'A')
    target = target_project
    mover = member_with([:view_friendly_checklists], 'fcl_c_mover')
    Member.create!(principal: mover, project: target, roles: [Role.generate!(permissions: [:view_issues, :edit_issues, :add_issues])])
    User.current = mover.reload
    on do
      issue = Issue.find(@issue.id)
      issue.project = target
      issue.status_id = CLOSED
      assert_equal target.id, issue.project_id
      assert_not issue.valid?
      assert_includes issue.errors[:base], I18n.t(:fcl_error_close_open_checklist)
      assert_not_includes issue.errors[:base], I18n.t(:fcl_error_close_open_items, count: 1)
    end
  end

  def test_save_without_validation_is_aborted
    add(@issue, 'A')
    on do
      issue = close(@issue)
      assert_not issue.save(validate: false)
      assert_not Issue.find(@issue.id).closed?
    end
  end

  def test_close_duplicates_leaves_unfinished_duplicate_open
    original = Issue.find(3)
    dup_open = Issue.generate!(project_id: 1)
    dup_done = Issue.generate!(project_id: 1)
    assert_not original.closed?
    assert_not dup_open.closed?
    [dup_open, dup_done].each do |d|
      IssueRelation.create!(issue_from: d, issue_to: original, relation_type: IssueRelation::TYPE_DUPLICATES)
    end
    add(dup_open, 'A')
    add(dup_done, 'B', done: true)
    on do
      with_settings(close_duplicate_issues: '1') do
        original.reload.init_journal(@editor)
        original.status_id = CLOSED
        assert original.save
      end
    end
    assert_not dup_open.reload.closed?
    assert dup_done.reload.closed?
  end

  def test_closed_copy_with_open_item_keeps_status_and_item
    add(@issue, 'A')
    @issue.update_columns(status_id: CLOSED)
    on do
      copy = Issue.new.copy_from(Issue.find(@issue.id), keep_status: true)
      assert copy.valid?, copy.errors.full_messages.inspect
      assert copy.save
      copy = Issue.find(copy.id)
      assert copy.closed?
      assert_equal %w[A], copy.friendly_checklist_items.map(&:subject)
    end
  end

  def target_project
    target = Project.generate!
    target.enabled_module_names = Project.find(1).enabled_module_names
    target.trackers = Project.find(1).trackers
    target.save!
    target
  end

  def test_project_copy_keeps_closed_issue_with_checklist
    add(@issue, 'A')
    @issue.update_columns(status_id: CLOSED)
    target = target_project
    on { target.copy(Project.find(1), only: %w[members issues]) }
    assert @editor.reload.allowed_to?(:edit_friendly_checklists, target.reload)
    copied = target.issues.find_by(subject: @issue.subject)
    assert copied, 'closed issue missing from copied project'
    assert copied.closed?
    assert_equal %w[A], copied.friendly_checklist_items.map(&:subject)
  end
end
