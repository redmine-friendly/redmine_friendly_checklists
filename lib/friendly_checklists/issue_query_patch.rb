# frozen_string_literal: true

module FriendlyChecklists
  module IssueQueryPatch
    def available_columns
      columns = super
      if FriendlyChecklists::Policy.can_view_project?(User.current, project) &&
         columns.none? { |c| c.is_a?(FriendlyChecklists::ProgressColumn) }
        columns << FriendlyChecklists::ProgressColumn.new
      end
      columns
    end

    def initialize_available_filters
      super
      return unless FriendlyChecklists::Policy.can_view_project?(User.current, project)

      add_available_filter 'friendly_checklist', type: :list, name: l(:label_friendly_checklist),
        values: -> { [[l(:fcl_filter_any), 'any'], [l(:fcl_filter_open), 'open'], [l(:fcl_filter_done), 'done']] }
      add_available_filter 'friendly_checklist_assignee', type: :list, name: l(:fcl_filter_assignee),
        values: -> { assigned_to_values }
    end

    def issues(options = {})
      list = super
      FriendlyChecklists::Progress.preload(list, User.current) if has_column?(:friendly_checklist)
      list
    end

    def sql_for_friendly_checklist_field(_field, operator, value)
      conds = value.filter_map do |v|
        case v
        when 'any' then fcl_exists
        when 'open' then fcl_exists("AND #{fcl_table}.is_done = #{fcl_false}")
        when 'done' then "(#{fcl_exists} AND NOT #{fcl_exists("AND #{fcl_table}.is_done = #{fcl_false}")})"
        end
      end
      fcl_wrap(conds.any? ? "(#{conds.join(' OR ')})" : '1=0', operator)
    end

    def sql_for_friendly_checklist_assignee_field(_field, operator, value)
      ids = value.flat_map { |v| v.to_s == 'me' ? [User.current.id] + User.current.group_ids : [v] }
                 .map(&:to_s).grep(/\A\d+\z/).map(&:to_i).uniq
      return fcl_wrap('1=0', operator) if ids.empty?

      fcl_wrap(fcl_exists("AND #{fcl_table}.is_done = #{fcl_false} AND #{fcl_table}.assigned_to_id IN (#{ids.join(',')})"), operator)
    end

    private

    def fcl_table
      FriendlyChecklistItem.table_name
    end

    def fcl_false
      self.class.connection.quoted_false
    end

    def fcl_exists(extra = '')
      "EXISTS (SELECT 1 FROM #{fcl_table} WHERE #{fcl_table}.issue_id = #{Issue.table_name}.id " \
        "AND #{fcl_table}.is_section = #{fcl_false} #{extra})"
    end

    def fcl_wrap(sql, operator)
      allowed = Project.allowed_to_condition(User.current, :view_friendly_checklists)
      condition = operator == '!' ? "NOT (#{sql})" : sql
      "((#{allowed}) AND #{condition})"
    end
  end
end
