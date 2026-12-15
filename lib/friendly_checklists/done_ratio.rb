# frozen_string_literal: true

module FriendlyChecklists
  module DoneRatio
    module_function

    def applicable?(issue)
      FriendlyChecklists.auto_done_ratio? && !Issue.use_status_for_done_ratio? && !issue.done_ratio_derived? &&
        !issue.disabled_core_fields.include?('done_ratio')
    end

    def step
      value = Setting.issue_done_ratio_interval.to_i
      value.between?(1, 100) ? value : 10
    end

    def ratio(done, total)
      total = total.to_i
      return nil if total.zero?
      return 100 if done.to_i >= total

      raw = done.to_i * 100 / total
      raw / step * step
    end

    def for_items(items)
      list = items.reject { |i| i.is_section || i.marked_for_destruction? }
      ratio(list.count(&:is_done), list.size)
    end

    def for_issue_db(issue)
      total, done = FriendlyChecklistItem.items.where(issue_id: issue.id)
                                         .pick(Arel.sql('COUNT(*)'), Arel.sql('SUM(CASE WHEN is_done THEN 1 ELSE 0 END)'))
      ratio(done, total)
    end
  end
end
