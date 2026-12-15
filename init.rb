# frozen_string_literal: true

Redmine::Plugin.register :redmine_friendly_checklists do
  name 'Redmine Friendly Checklists'
  author 'Michael Kalus'
  description 'One-click issue checklists with per-item history, assignee and due date.'
  version '0.6.0'
  url 'https://github.com/redmine-friendly/redmine_friendly_checklists'
  author_url 'https://michaelkalus.cz'
  requires_redmine version_or_higher: '6.0'

  settings default: { 'enabled' => '1', 'auto_done_ratio' => '1', 'block_closing' => '1',
                     'notify_assignee' => '1' },
           partial: 'settings/friendly_checklists'

  project_module :issue_tracking do
    permission :view_friendly_checklists, {}, read: true
    permission :done_friendly_checklists, {}
    permission :edit_friendly_checklists, {}
  end
end

Issue.prepend(FriendlyChecklists::IssuePatch) unless Issue.ancestors.include?(FriendlyChecklists::IssuePatch)
Journal.prepend(FriendlyChecklists::JournalPatch) unless Journal.ancestors.include?(FriendlyChecklists::JournalPatch)
IssuesHelper.prepend(FriendlyChecklists::IssuesHelperPatch) unless IssuesHelper.ancestors.include?(FriendlyChecklists::IssuesHelperPatch)
JournalsController.prepend(FriendlyChecklists::JournalsControllerPatch) unless JournalsController.ancestors.include?(FriendlyChecklists::JournalsControllerPatch)

FriendlyChecklists::Hooks
# after_initialize: these methods are alias_method-chained by additionals/additional_tags in after_plugins_loaded; an earlier prepend recurses forever.
Rails.configuration.after_initialize do
  Issue.prepend(FriendlyChecklists::IssueCopyPatch) unless Issue.ancestors.include?(FriendlyChecklists::IssueCopyPatch)
  IssueQuery.prepend(FriendlyChecklists::IssueQueryPatch) unless IssueQuery.ancestors.include?(FriendlyChecklists::IssueQueryPatch)
  QueriesHelper.prepend(FriendlyChecklists::QueriesHelperPatch) unless QueriesHelper.ancestors.include?(FriendlyChecklists::QueriesHelperPatch)
  Issue.singleton_class.prepend(FriendlyChecklists::IssueSearchPatch) unless Issue.singleton_class.ancestors.include?(FriendlyChecklists::IssueSearchPatch)
end
