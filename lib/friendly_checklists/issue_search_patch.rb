# frozen_string_literal: true

module FriendlyChecklists
  # Extends the "Issues" search with checklist item text, like core does for journals.
  module IssueSearchPatch
    def search_result_ranks_and_ids(tokens, user = User.current, projects = nil, options = {})
      r = super
      return r if options[:titles_only] || options[:attachments] == 'only' || !FriendlyChecklists.enabled?

      tokens = [] << tokens unless tokens.is_a?(Array)
      projects = [] << projects if projects.is_a?(Project)
      items = FriendlyChecklistItem.table_name
      scope = search_scope(user, projects, options)
                .joins(:friendly_checklist_items)
                .where(Project.allowed_to_condition(user, :view_friendly_checklists))
                .where(search_tokens_condition(["#{items}.subject"], tokens, options[:all_words]))
      found = fetch_ranks_and_ids(scope, options[:limit])
      return r if found.empty?

      r = (r | found).sort.reverse
      options[:limit] && r.size > options[:limit] ? r[0, options[:limit]] : r
    end
  end
end
