# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class IssueRulesTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :watchers, :journals, :journal_details, :workflows

  def setup
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_i_editor')
  end

  def issue_params(extra = {})
    { issue: { tracker_id: 1, subject: 'Novy ukol', priority_id: 5, status_id: 1 } }.merge(extra)
  end

  def test_new_issue_gets_ratio_from_form_items
    log_user('fcl_i_editor', 'fcl12345')
    with_fcl_settings('auto_done_ratio' => '1') do
      post '/projects/ecookbook/issues',
           params: issue_params(friendly_checklist: { text: "# S\nA\nB" }).deep_merge(issue: { done_ratio: 30 })
    end
    issue = Issue.order(:id).last
    assert_equal 2, issue.friendly_checklist_items.items.count
    assert_equal 0, issue.done_ratio
  end

  def seed_open_item(issue = Issue.find(1))
    issue.friendly_checklist_items.create!(subject: 'A', position: 1)
  end

  def test_form_close_is_blocked
    seed_open_item
    allow_closing(@editor)
    log_user('fcl_i_editor', 'fcl12345')
    with_fcl_settings('block_closing' => '1') do
      put '/issues/1', params: { issue: { status_id: 5 } }
    end
    assert_select '#errorExplanation', text: /#{Regexp.escape(I18n.t(:fcl_error_close_open_items, count: 1))}/
    assert_not Issue.find(1).closed?
  end

  def test_admin_closes_from_form
    seed_open_item
    log_user('admin', 'admin')
    with_fcl_settings('block_closing' => '1') do
      put '/issues/1', params: { issue: { status_id: 5 } }
    end
    assert Issue.find(1).closed?
  end

  def test_bulk_update_is_partial
    seed_open_item(Issue.find(1))
    allow_closing(@editor)
    log_user('fcl_i_editor', 'fcl12345')
    with_fcl_settings('block_closing' => '1') do
      post '/issues/bulk_update', params: { ids: [1, 3], issue: { status_id: 5 } }
    end
    assert_not Issue.find(1).closed?
    assert Issue.find(3).closed?
  end

  def test_create_closed_issue_with_open_items_fails
    allow_closing(@editor)
    role_id = @editor.roles_for_project(Project.find(1)).first.id
    WorkflowTransition.create!(role_id: role_id, tracker_id: 1, old_status_id: 0, new_status_id: 5)
    log_user('fcl_i_editor', 'fcl12345')
    with_fcl_settings('block_closing' => '1') do
      assert_no_difference 'Issue.count' do
        post '/projects/ecookbook/issues',
             params: issue_params(friendly_checklist: { text: 'A' }).deep_merge(issue: { status_id: 5 })
      end
    end
    assert_select '#errorExplanation', text: /#{Regexp.escape(I18n.t(:fcl_error_close_open_items, count: 1))}/
  end

  def test_plugin_settings_page_has_rule_checkboxes
    log_user('admin', 'admin')
    get '/settings/plugin/redmine_friendly_checklists'
    assert_select 'input[type=checkbox][name="settings[auto_done_ratio]"]'
    assert_select 'input[type=checkbox][name="settings[block_closing]"]'
  end

  def test_done_ratio_detail_visible_without_checklist_permission
    issue = Issue.find(1)
    with_fcl_settings('auto_done_ratio' => '1') do
      a = FriendlyChecklists.add_items!(issue: issue, user: @editor, items: [{ subject: 'A' }, { subject: 'B' }]).first
      FriendlyChecklists.toggle!(a, @editor, done: true)
    end
    journal = Journal.where(journalized: issue, user_id: @editor.id).order(:id).last
    outsider = member_with([], 'fcl_i_outsider')
    visible = journal.visible_details(outsider)
    assert visible.any? { |d| d.prop_key == 'done_ratio' }
    assert visible.none? { |d| d.property == 'friendly_checklist' }
    with_fcl_settings('enabled' => '0') do
      assert journal.visible_details(@editor).any? { |d| d.prop_key == 'done_ratio' }
    end
  end
end
