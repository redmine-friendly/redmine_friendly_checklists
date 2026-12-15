# frozen_string_literal: true

module FriendlyChecklists
  module JournalPatch
    def visible_details(user = User.current)
      list = super
      return list.reject { |d| FriendlyChecklists::DetailRenderer.hidden_when_disabled?(d) } unless FriendlyChecklists.enabled?
      return list unless list.any? { |d| FriendlyChecklists::DetailRenderer.checklist_detail?(d) }
      return list if journalized.is_a?(Issue) && FriendlyChecklists::Policy.can_view?(user, journalized)

      list.reject { |d| FriendlyChecklists::DetailRenderer.checklist_detail?(d) }
    end
  end
end
