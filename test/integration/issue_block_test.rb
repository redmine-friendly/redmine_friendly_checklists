# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class IssueBlockTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues

  def setup
    @issue = Issue.find(1)
    member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_b_editor')
    member_with([:view_friendly_checklists], 'fcl_b_viewer')
    member_with([], 'fcl_b_blind')
  end

  def test_editor_sees_empty_block_with_add_field_and_assets
    log_user('fcl_b_editor', 'fcl12345')
    get '/issues/1'
    assert_select 'div.fcl[data-fcl-block] textarea.fcl-add'
    assert_select 'script.fcl-assignables'
    assert_match(/friendly_checklists(-\h+)?\.js/, response.body)
    assert_match(/friendly_checklists(-\h+)?\.css/, response.body)
  end

  def test_editor_sees_add_section_button_next_to_add_field
    log_user('fcl_b_editor', 'fcl12345')
    get '/issues/1'
    assert_select 'div.fcl[data-fcl-block] .fcl-add-row' do
      assert_select 'textarea.fcl-add', 1
      assert_select 'button.fcl-add-section[type=button][aria-pressed=false][data-placeholder]', 1
    end
  end

  def test_viewer_has_no_add_section_button
    @issue.friendly_checklist_items.create!(subject: 'Objednat', position: 1)
    log_user('fcl_b_viewer', 'fcl12345')
    get '/issues/1'
    assert_select 'li.fcl-row', text: /Objednat/
    assert_select 'button.fcl-add-section', 0
  end

  def test_editor_sees_svg_icons_not_emoji
    @issue.friendly_checklist_items.create!(subject: 'Objednat', position: 1)
    log_user('fcl_b_editor', 'fcl12345')
    get '/issues/1'
    %w[button.fcl-assign button.fcl-due button.fcl-delete .fcl-handle].each do |sel|
      assert_select "#{sel} svg.fcl-icon", 1, sel
    end
    assert_not_includes response.body, '&#128100;'
    assert_not_includes response.body, '&#128197;'
    assert_select 'li.fcl-row' do |rows|
      rows.each { |r| assert_no_match(/&times;|&#8942;/, r.to_s) }
    end
  end

  def test_viewer_sees_items_without_controls
    @issue.friendly_checklist_items.create!(subject: 'Objednat', position: 1)
    log_user('fcl_b_viewer', 'fcl12345')
    get '/issues/1'
    assert_select 'li.fcl-row', text: /Objednat/
    assert_select 'textarea.fcl-add', 0
    assert_select 'button.fcl-delete', 0
    assert_select 'input.fcl-check[disabled]'
    assert_select 'script.fcl-assignables', 0
    assert_select '.fcl-handle', 0
    assert_select 'button.fcl-assign', 0
    assert_select 'button.fcl-due', 0
  end

  def test_assignee_without_done_permission_can_tick_only_own_item
    assignee = member_with([:view_friendly_checklists], 'fcl_b_assignee')
    @issue.friendly_checklist_items.create!(subject: 'Moje', position: 1, assigned_to_id: assignee.id)
    @issue.friendly_checklist_items.create!(subject: 'Cizi', position: 2)
    log_user('fcl_b_assignee', 'fcl12345')
    get '/issues/1'
    assert_select 'li.fcl-row', text: /Moje/ do
      assert_select 'input.fcl-check:not([disabled])'
    end
    assert_select 'li.fcl-row', text: /Cizi/ do
      assert_select 'input.fcl-check[disabled]'
    end
  end

  def test_viewer_without_items_sees_no_block
    log_user('fcl_b_viewer', 'fcl12345')
    get '/issues/1'
    assert_select 'div.fcl', 0
  end

  def test_blind_sees_no_block
    @issue.friendly_checklist_items.create!(subject: 'Objednat', position: 1)
    log_user('fcl_b_blind', 'fcl12345')
    get '/issues/1'
    assert_select 'div.fcl', 0
  end

  def test_progress_counts_items_not_sections
    @issue.friendly_checklist_items.create!(subject: 'S', position: 1, is_section: true)
    @issue.friendly_checklist_items.create!(subject: 'A', position: 2, is_done: true)
    @issue.friendly_checklist_items.create!(subject: 'B', position: 3)
    log_user('fcl_b_viewer', 'fcl12345')
    get '/issues/1'
    assert_select '.fcl-count', text: '1/2'
  end
end
