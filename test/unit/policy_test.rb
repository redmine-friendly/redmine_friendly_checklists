# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class PolicyTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues

  P = FriendlyChecklists::Policy

  def setup
    @issue = Issue.find(1)
    @viewer = member_with([:view_friendly_checklists], 'fcl_viewer')
    @ticker = member_with(%i[view_friendly_checklists done_friendly_checklists], 'fcl_ticker')
    @editor = member_with(%i[view_friendly_checklists edit_friendly_checklists], 'fcl_editor')
    @blind = member_with(%i[done_friendly_checklists edit_friendly_checklists], 'fcl_blind')
    @item = @issue.friendly_checklist_items.create!(subject: 'X', position: 1)
  end

  def test_view
    assert P.can_view?(@viewer, @issue)
    assert_not P.can_view?(@blind, @issue), 'write perms without view must not grant view'
    assert_not P.can_view?(User.anonymous, Issue.find(4)) # private project issue
  end

  def test_disabled_switch
    with_fcl_settings('enabled' => '0') do
      assert_not P.can_view?(@editor, @issue)
      assert_not P.can_edit?(@editor, @issue)
    end
  end

  def test_edit_requires_view_and_edit
    assert P.can_edit?(@editor, @issue)
    assert_not P.can_edit?(@viewer, @issue)
    assert_not P.can_edit?(@blind, @issue)
  end

  def test_toggle_by_permission_or_assignee
    assert P.can_toggle?(@ticker, @item)
    assert_not P.can_toggle?(@viewer, @item)
    @item.update!(assigned_to_id: @viewer.id)
    assert P.can_toggle?(@viewer, @item), 'assignee may tick own item'
    assert_not P.can_toggle?(@blind, @item)
  end

  def test_closed_project_is_read_only
    @issue.project.update_column(:status, Project::STATUS_CLOSED)
    assert P.can_view?(@editor, @issue.reload)
    assert_not P.can_edit?(@editor, @issue)
    assert_not P.can_toggle?(@ticker, @item.reload)
  end

  def test_can_view_project_global
    assert P.can_view_project?(@viewer, nil)
    assert P.can_view_project?(@viewer, Project.find(1))
    assert_not P.can_view_project?(@blind, Project.find(1))
  end

  def test_closed_project_blocks_assignee_toggle
    @item.update_column(:assigned_to_id, @viewer.id)
    @issue.project.update_column(:status, Project::STATUS_CLOSED)
    assert_not P.can_toggle?(@viewer, @item.reload)
  end

  def test_group_assignee_may_toggle
    group = Group.generate!
    group.users << @viewer
    @item.update_column(:assigned_to_id, group.id)
    assert P.can_toggle?(@viewer, @item.reload)
  end

  def test_assignee_without_view_is_denied
    @item.update_column(:assigned_to_id, @blind.id)
    assert_not P.can_toggle?(@blind, @item.reload)
  end
end
