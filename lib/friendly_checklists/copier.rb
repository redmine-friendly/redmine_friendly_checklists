# frozen_string_literal: true

module FriendlyChecklists
  module Copier
    module_function

    def build(target, source, user)
      return unless source&.persisted? && Policy.can_view?(user, source)

      target.fcl_copied_items = true
      source.friendly_checklist_items.each_with_index do |item, index|
        target.friendly_checklist_items.build(subject: item.subject, is_section: item.is_section,
                                              position: index + 1, author: user)
      end
    end
  end
end
