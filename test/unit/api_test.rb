# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ApiTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  def setup
    @issue = Issue.find(1)
    @me = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_api_me')
  end

  def test_api_roundtrip
    items = FriendlyChecklists.add_items!(issue: @issue, user: @me, items: [{ subject: 'A' }, { subject: 'B' }])
    FriendlyChecklists.toggle!(items.first, @me, done: true)
    FriendlyChecklists.update_item!(items.last, @me, subject: 'B2')
    FriendlyChecklists.reorder!(@issue, @me, [items.last.id, items.first.id])
    FriendlyChecklists.destroy_item!(items.first, @me)
    assert_equal %w[B2], @issue.friendly_checklist_items.reload.map(&:subject)
  end

  def test_assigned_items_visibility_groups_and_sections
    with_settings(issue_group_assignment: '1') do
      group = Group.generate!
      group.users << @me
      Member.create!(principal: group, project: @issue.project, roles: [Role.find(2)])
      mine = @issue.friendly_checklist_items.create!(subject: 'mine', position: 1, assigned_to_id: @me.id)
      via_group = @issue.friendly_checklist_items.create!(subject: 'group', position: 2, assigned_to_id: group.id)
      @issue.friendly_checklist_items.create!(subject: 'done', position: 3, assigned_to_id: @me.id, is_done: true)
      section = @issue.friendly_checklist_items.create!(subject: 'sec', position: 4, is_section: true)
      section.update_column(:assigned_to_id, @me.id)
      hidden_issue = Issue.find(4) # private project 2, @me not a member
      hidden = hidden_issue.friendly_checklist_items.build(subject: 'hidden', position: 1, assigned_to_id: @me.id)
      hidden.skip_assignee_validation = true
      hidden.save!
      other = Project.generate!
      other.enable_module!(:issue_tracking)
      Member.create!(principal: @me, project: other, roles: [Role.generate!(permissions: [:view_issues])])
      other_issue = Issue.generate!(project: other)
      assert other_issue.visible?(@me)
      noperm = other_issue.friendly_checklist_items.build(subject: 'noperm', position: 1, assigned_to_id: @me.id)
      noperm.skip_assignee_validation = true
      noperm.save!
      ids = FriendlyChecklists.assigned_items(@me).map(&:id)
      assert_equal [mine.id, via_group.id].sort, ids.sort
      with_fcl_settings('enabled' => '0') { assert_empty FriendlyChecklists.assigned_items(@me).to_a }
    end
  end

  def test_truthy_helper
    [true, 1, '1', 'true', 't'].each { |v| assert FriendlyChecklists.truthy?(v), v.inspect }
    [false, 0, '0', 'false', 'f', nil, '', 'yes'].each { |v| assert_not FriendlyChecklists.truthy?(v), v.inspect }
  end

  def test_importer_role_map_is_legacy_permissions_map
    assert_same FriendlyChecklists::LegacyPermissions::MAP, FriendlyChecklists::Importer::ROLE_MAP
  end
end
