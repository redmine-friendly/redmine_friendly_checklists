# frozen_string_literal: true

module FriendlyChecklists
  module Policy
    module_function

    def can_view?(user, issue)
      FriendlyChecklists.enabled? && issue.visible?(user) &&
        user.allowed_to?(:view_friendly_checklists, issue.project)
    end

    def can_view_project?(user, project)
      return false unless FriendlyChecklists.enabled?

      if project
        user.allowed_to?(:view_friendly_checklists, project)
      else
        user.allowed_to?(:view_friendly_checklists, nil, global: true)
      end
    end

    def writable?(user, issue)
      can_view?(user, issue) && issue.project.active?
    end

    def can_edit?(user, issue)
      writable?(user, issue) && user.allowed_to?(:edit_friendly_checklists, issue.project)
    end

    def can_toggle?(user, item)
      issue = item.issue
      writable?(user, issue) &&
        (user.allowed_to?(:done_friendly_checklists, issue.project) || item.assignee?(user))
    end
  end
end
