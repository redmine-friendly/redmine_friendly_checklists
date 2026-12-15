# frozen_string_literal: true

module FriendlyChecklists
  module QueriesHelperPatch
    def column_value(column, item, value)
      return super unless column.is_a?(FriendlyChecklists::ProgressColumn)
      return '' if value.nil?

      content_tag(:span, class: 'fcl-mini') do
        safe_join([content_tag(:span, value.to_s, class: 'fcl-mini-count'),
                   content_tag(:span, content_tag(:span, '', class: 'fcl-bar-fill', style: "width: #{value.percent}%"), class: 'fcl-bar')])
      end
    end
  end
end
