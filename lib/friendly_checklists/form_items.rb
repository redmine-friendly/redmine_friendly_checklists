# frozen_string_literal: true

module FriendlyChecklists
  module FormItems
    module_function

    ESCAPE = /\A(?:#|[-*]\s)/

    def editable?(issue, user)
      project = issue.project
      FriendlyChecklists.enabled? && project.present? && project.active? &&
        user.allowed_to?(:view_friendly_checklists, project) &&
        user.allowed_to?(:edit_friendly_checklists, project)
    end

    def apply(issue, params, user)
      return unless FriendlyChecklists.enabled?

      raw = raw_param(params)
      allowed = editable?(issue, user)
      if raw.nil?
        discard(issue) unless allowed
        return
      end

      discard(issue)
      return unless allowed

      TextParser.parse(text_of(raw)).each_with_index do |attrs, index|
        issue.friendly_checklist_items.build(attrs.merge(position: index + 1, author: user))
      end
    end

    def initial_text(issue, params)
      raw = raw_param(params)
      return text_of(raw) if raw

      issue.friendly_checklist_items.map { |i| line_for(i) }.join("\n")
    end

    def line_for(item)
      subject = TextParser.clean(item.subject)
      return "# #{subject}" if item.is_section
      return "[ ] #{subject}" if subject.start_with?('[')

      subject.match?(ESCAPE) ? "- #{subject}" : subject
    end

    def raw_param(params)
      raw = params[:friendly_checklist]
      raw.is_a?(Hash) || raw.is_a?(ActionController::Parameters) ? raw : nil
    end

    def text_of(raw)
      text = raw[:text]
      text.is_a?(String) ? text : ''
    end

    def discard(issue)
      issue.association(:friendly_checklist_items).reset
    end
  end
end
