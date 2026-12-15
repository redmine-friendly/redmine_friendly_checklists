# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class LegacyPermissionsTest < ActiveSupport::TestCase
  fixtures :roles

  def test_freeze_and_unfreeze_roundtrip
    role = Role.find(1)
    role.add_permission!(:view_checklists, :done_checklists, :edit_checklists)
    manifest = FriendlyChecklists::LegacyPermissions.freeze!
    role.reload
    assert role.has_permission?(:view_checklists)
    assert_not role.has_permission?(:done_checklists)
    assert_not role.has_permission?(:edit_checklists)
    assert_equal %w[done_checklists edit_checklists], manifest[role.id.to_s].sort
    FriendlyChecklists::LegacyPermissions.unfreeze!(JSON.parse(manifest.to_json))
    assert role.reload.has_permission?(:edit_checklists)
  end

  def test_freeze_grants_friendly_permissions_first
    role = Role.find(1)
    role.add_permission!(:view_checklists, :done_checklists, :edit_checklists)
    FriendlyChecklists::LegacyPermissions.freeze!
    role.reload
    assert role.has_permission?(:view_friendly_checklists)
    assert role.has_permission?(:done_friendly_checklists)
    assert role.has_permission?(:edit_friendly_checklists)
  end

  def test_second_freeze_is_empty_and_detected
    Role.find(1).add_permission!(:done_checklists)
    assert_not FriendlyChecklists::LegacyPermissions.frozen_already?
    assert_not_empty FriendlyChecklists::LegacyPermissions.freeze!
    assert FriendlyChecklists::LegacyPermissions.frozen_already?
    assert_equal({}, FriendlyChecklists::LegacyPermissions.freeze!)
  end
end
