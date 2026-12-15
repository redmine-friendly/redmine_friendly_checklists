# frozen_string_literal: true

module FriendlyChecklists
  class AssigneeNotifier
    EVENTS = %w[issue_updated issue_assigned_to_updated].freeze

    def self.active?
      FriendlyChecklists.enabled? && FriendlyChecklists.notify_assignee? &&
        (Array(Setting.notified_events) & EVENTS).any?
    end

    def self.deliverable?(user, issue, author)
      active? && user.is_a?(User) && user.active? && user.id != author&.id &&
        user.mail.present? && user.mail_notification.present? && user.mail_notification != 'none' &&
        Policy.can_view?(user, issue)
    end

    def initialize(issue, author)
      @issue = issue
      @author = author
      @entries = []
    end

    def add(item)
      return if item.is_section || item.assigned_to_id.nil?

      @entries << [item.assigned_to_id,
                   { 'id' => item.id, 'subject' => item.subject, 'due_date' => item.due_date&.iso8601 }]
    end

    def schedule
      return if @entries.empty?

      entries = @entries
      @entries = []
      ActiveRecord.after_all_transactions_commit { deliver(entries) }
    end

    private

    def deliver(entries)
      return unless self.class.active?

      principals = Principal.where(id: entries.map(&:first).uniq).index_by(&:id)
      by_user = Hash.new { |hash, key| hash[key] = [] }
      entries.each do |assigned_to_id, snapshot|
        users_of(principals[assigned_to_id]).each do |user|
          by_user[user] << snapshot if self.class.deliverable?(user, @issue, @author)
        end
      end
      by_user.each do |user, items|
        FriendlyChecklistMailer.item_assigned(user, @issue, items, @author).deliver_later
      end
    rescue StandardError => e
      Rails.logger.error("friendly_checklists: assignee mail failed for issue ##{@issue.id}: #{e.class}: #{e.message}")
    end

    def users_of(principal)
      case principal
      when User then [principal]
      when Group then principal.users.to_a
      else []
      end
    end
  end
end
