# frozen_string_literal: true

require File.expand_path(File.dirname(__FILE__) + '/../../../test/test_helper')

# minitest/mock is a separate gem since Minitest 6 (Redmine 7), so the few stubs are done here.
module SingletonStub
  def stub_singleton(object, name, replacement)
    original = object.method(name)
    object.define_singleton_method(name) { |*args, **opts| replacement.call(*args, **opts) }
    yield
  ensure
    object.define_singleton_method(name, original)
  end
end
ActiveSupport::TestCase.include(SingletonStub)

module FriendlyChecklistsTestHelper
  ALL_PERMS = %i[view_friendly_checklists done_friendly_checklists edit_friendly_checklists].freeze

  def allow_closing(user, project = Project.find(1))
    role = user.roles_for_project(project).first
    Tracker.pluck(:id).each do |tracker_id|
      IssueStatus.where(is_closed: false).pluck(:id).each do |status_id|
        WorkflowTransition.create!(role_id: role.id, tracker_id: tracker_id, old_status_id: status_id, new_status_id: 5)
      end
    end
  end

  # additionals counts a role as assignable for a tracker only when it has a workflow there
  def assignable_role(permissions)
    role = Role.generate!(permissions: permissions, assignable: true)
    Tracker.pluck(:id).each do |tracker_id|
      WorkflowTransition.create!(role_id: role.id, tracker_id: tracker_id, old_status_id: 1, new_status_id: 2)
    end
    role
  end

  def member_with(perms, login, project: Project.find(1))
    role = assignable_role([:view_issues, :edit_issues, :add_issues, :copy_issues] + perms)
    user = User.generate! do |u|
      u.login = login
      u.password = 'fcl12345'
      u.password_confirmation = 'fcl12345'
      u.must_change_passwd = false
    end
    Member.create!(principal: user, project: project, roles: [role])
    user.reload
  end

  def count_queries(&block)
    count = 0
    counter = lambda do |_name, _start, _finish, _id, payload|
      next if payload[:cached]
      next if %w[SCHEMA TRANSACTION].include?(payload[:name])
      next if payload[:sql] =~ /\A\s*(SAVEPOINT|RELEASE|ROLLBACK|BEGIN|COMMIT)/i
      count += 1
    end
    ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &block)
    count
  end

  def with_fcl_settings(overrides, &block)
    base = Redmine::Plugin.find(:redmine_friendly_checklists).settings[:default]
    with_settings(plugin_redmine_friendly_checklists: base.merge(overrides), &block)
  end
end

ActiveSupport::TestCase.include FriendlyChecklistsTestHelper
Redmine::IntegrationTest.include FriendlyChecklistsTestHelper
