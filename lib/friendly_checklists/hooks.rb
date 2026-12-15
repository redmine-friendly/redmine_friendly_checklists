# frozen_string_literal: true

module FriendlyChecklists
  class Hooks < Redmine::Hook::ViewListener
    def view_layouts_base_html_head(context = {})
      controller = context[:controller]
      return '' unless FriendlyChecklists.enabled? && controller.is_a?(IssuesController)

      stylesheet_link_tag('friendly_checklists', plugin: 'redmine_friendly_checklists') +
        javascript_include_tag('friendly_checklists', plugin: 'redmine_friendly_checklists') +
        javascript_tag("window.FriendlyChecklistsConfig = #{FriendlyChecklists.js_config.to_json};")
    end

    def view_issues_show_description_bottom(context = {})
      issue = context[:issue]
      user = User.current
      return '' unless FriendlyChecklists::Policy.can_view?(user, issue)
      return '' if issue.friendly_checklist_items.empty? && !FriendlyChecklists::Policy.can_edit?(user, issue)

      context[:hook_caller].render(partial: 'friendly_checklist_items/block', locals: { issue: issue })
    end

    def view_issues_form_details_bottom(context = {})
      issue = context[:issue]
      return '' unless issue.new_record? && FriendlyChecklists::FormItems.editable?(issue, User.current)

      text = FriendlyChecklists::FormItems.initial_text(issue, context[:controller].params)
      context[:hook_caller].render(partial: 'friendly_checklist_items/new_issue_editor', locals: { text: text })
    end

    def controller_issues_new_before_save(context = {})
      FriendlyChecklists::FormItems.apply(context[:issue], context[:params], User.current)
      ''
    end
  end
end
