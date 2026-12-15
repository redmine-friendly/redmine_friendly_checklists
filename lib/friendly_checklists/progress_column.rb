# frozen_string_literal: true

module FriendlyChecklists
  class ProgressColumn < QueryColumn
    def initialize
      super(:friendly_checklist, caption: :label_friendly_checklist)
    end

    def value_object(issue)
      issue.friendly_checklist_progress
    end

    def value(issue)
      value_object(issue)
    end

    def css_classes
      'friendly_checklist'
    end
  end
end
