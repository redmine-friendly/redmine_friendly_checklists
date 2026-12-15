# frozen_string_literal: true

module FriendlyChecklists
  module LegacyPermissions
    WRITE = %i[done_checklists edit_checklists].freeze
    MAP = {
      view_checklists: :view_friendly_checklists,
      done_checklists: :done_friendly_checklists,
      edit_checklists: :edit_friendly_checklists
    }.freeze

    module_function

    def frozen_already?
      Role.all.none? { |role| WRITE.any? { |p| role.permissions.include?(p) } }
    end

    def freeze!
      manifest = {}
      ActiveRecord::Base.transaction do
        Role.find_each do |role|
          grant = MAP.select { |legacy, ours| role.permissions.include?(legacy) && !role.permissions.include?(ours) }.values
          role.add_permission!(*grant) if grant.any?
          removed = WRITE.select { |p| role.permissions.include?(p) }
          next if removed.empty?

          role.remove_permission!(*removed)
          manifest[role.id.to_s] = removed.map(&:to_s)
        end
      end
      manifest
    end

    def unfreeze!(manifest)
      ActiveRecord::Base.transaction do
        manifest.each do |role_id, perms|
          role = Role.find_by(id: role_id)
          role&.add_permission!(*perms.map(&:to_sym))
        end
      end
    end
  end
end
