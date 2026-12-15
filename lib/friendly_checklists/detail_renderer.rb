# frozen_string_literal: true

module FriendlyChecklists
  class DetailRenderer
    def self.checklist_detail?(detail)
      detail.property == PROPERTY ||
        (detail.property == LEGACY_PROPERTY && detail.prop_key.to_s == LEGACY_KEY)
    end

    def self.hidden_when_disabled?(detail)
      return true if detail.property == PROPERTY

      checklist_detail?(detail) && !FriendlyChecklists.legacy_plugin_installed?
    end

    def initialize(view, no_html)
      @view = view
      @no_html = no_html
    end

    def strings(detail)
      changes =
        if detail.property == PROPERTY
          before = Snapshot.load(detail.old_value)
          after = Snapshot.load(detail.value)
          before.nil? && after.nil? ? nil : Snapshot.changes(before, after, key: detail.prop_key)
        else
          Snapshot.legacy_changes(detail.old_value, detail.value)
        end
      return [line(@view.l(:fcl_change_generic))] if changes.nil?

      changes.map { |change| line(sentence(change)) }
    end

    private

    def line(text)
      prefix = @view.l(:label_friendly_checklist)
      if @no_html
        "#{prefix}: #{text}"
      else
        @view.safe_join([@view.content_tag(:strong, prefix), ': ', text])
      end
    end

    def sentence(change)
      args = { subject: fmt(change.subject), from: fmt(change.from), to: fmt(change.to) }
      args[:to] = principal(change.to) if change.kind == :assigned
      args[:to] = fmt(format_due(change.to)) if change.kind == :due
      text = @view.l(:"fcl_change_#{change.kind}", **args)
      @no_html ? text : text.html_safe
    end

    def format_due(value)
      @view.format_date(Date.iso8601(value.to_s))
    rescue ArgumentError
      value.to_s
    end

    def principal(id)
      name = Principal.find_by(id: id)&.name || "##{id}"
      fmt(name)
    end

    def fmt(value)
      return '' if value.nil?
      return value.to_s if @no_html

      @view.content_tag(:i, value.to_s)
    end
  end
end
