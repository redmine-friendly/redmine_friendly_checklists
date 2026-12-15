# frozen_string_literal: true

module FriendlyChecklists
  module IssuesHelperPatch
    def details_to_strings(details, no_html = false, options = {})
      unless FriendlyChecklists.enabled?
        return super(details.reject { |d| FriendlyChecklists::DetailRenderer.hidden_when_disabled?(d) }, no_html, options)
      end

      ours, rest = details.partition { |d| FriendlyChecklists::DetailRenderer.checklist_detail?(d) }
      strings = super(rest, no_html, options)
      return strings if ours.empty?

      renderer = FriendlyChecklists::DetailRenderer.new(self, no_html)
      strings + ours.flat_map { |d| renderer.strings(d) }
    end
  end
end
