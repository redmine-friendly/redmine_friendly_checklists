# frozen_string_literal: true

module FriendlyChecklists
  Progress = Struct.new(:done, :total) do
    def to_s
      "#{done}/#{total}"
    end

    def percent
      total.to_i.zero? ? 0 : done * 100 / total
    end

    def self.preload(issues, user)
      allowed = issues.map(&:project).uniq.select { |p| Policy.can_view_project?(user, p) }.map(&:id)
      ids = issues.select { |i| allowed.include?(i.project_id) }.map(&:id)
      counts = {}
      if ids.any?
        FriendlyChecklistItem.items.where(issue_id: ids).group(:issue_id)
                             .pluck(:issue_id, Arel.sql('COUNT(*)'), Arel.sql('SUM(CASE WHEN is_done THEN 1 ELSE 0 END)'))
                             .each { |issue_id, total, done| counts[issue_id] = new(done.to_i, total.to_i) }
      end
      issues.each { |issue| issue.friendly_checklist_progress = allowed.include?(issue.project_id) ? counts[issue.id] : nil }
    end

    def self.for_issue(issue, user)
      return nil unless Policy.can_view_project?(user, issue.project)

      items = FriendlyChecklistItem.items.where(issue_id: issue.id)
      total = items.count
      total.zero? ? nil : new(items.where(is_done: true).count, total)
    end
  end
end
