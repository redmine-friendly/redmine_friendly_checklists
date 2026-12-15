# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class PluginRegistrationTest < ActiveSupport::TestCase
  def test_plugin_registered
    plugin = Redmine::Plugin.find(:redmine_friendly_checklists)
    assert_match(/\A\d+\.\d+\.\d+\z/, plugin.version)
    assert_equal '1', plugin.settings[:default]['enabled']
    assert_equal '1', plugin.settings[:default]['auto_done_ratio']
    assert_equal '1', plugin.settings[:default]['block_closing']
    assert_equal '1', plugin.settings[:default]['notify_assignee']
  end

  def test_permissions_in_issue_tracking_module
    %i[view_friendly_checklists done_friendly_checklists edit_friendly_checklists].each do |name|
      perm = Redmine::AccessControl.permission(name)
      assert perm, "#{name} missing"
      assert_equal :issue_tracking, perm.project_module
    end
    assert Redmine::AccessControl.permission(:view_friendly_checklists).read?
  end

  def test_enabled_flag
    with_fcl_settings('enabled' => '1') { assert FriendlyChecklists.enabled? }
    with_fcl_settings('enabled' => '0') { assert_not FriendlyChecklists.enabled? }
  end

  def test_rule_flags_need_enabled_plugin
    with_fcl_settings('auto_done_ratio' => '1', 'block_closing' => '1') do
      assert FriendlyChecklists.auto_done_ratio?
      assert FriendlyChecklists.block_closing?
    end
    with_fcl_settings('enabled' => '0', 'auto_done_ratio' => '1', 'block_closing' => '1') do
      assert_not FriendlyChecklists.auto_done_ratio?
      assert_not FriendlyChecklists.block_closing?
    end
    with_settings(plugin_redmine_friendly_checklists: { 'enabled' => '1' }) do
      assert_not FriendlyChecklists.auto_done_ratio?
      assert_not FriendlyChecklists.block_closing?
    end
  end

  def test_constants
    assert_equal 'friendly_checklist', FriendlyChecklists::PROPERTY
    assert FriendlyChecklists::PROPERTY.length <= 30
    assert_equal 100, FriendlyChecklists::MAX_PER_REQUEST
    assert_equal 500, FriendlyChecklists::MAX_PER_ISSUE
    assert_equal 5.minutes, FriendlyChecklists::MERGE_WINDOW
  end

  def test_locales_have_same_keys
    root = File.expand_path('../..', __dir__)
    en = YAML.load_file(File.join(root, 'config/locales/en.yml'))['en'].keys.sort
    cs = YAML.load_file(File.join(root, 'config/locales/cs.yml'))['cs'].keys.sort
    assert_equal en, cs
  end
end
