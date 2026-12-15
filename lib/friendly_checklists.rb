# frozen_string_literal: true

module FriendlyChecklists
  TRUE_VALUES = [true, 1, '1', 'true', 't'].freeze
  PROPERTY = 'friendly_checklist'
  LEGACY_PROPERTY = 'attr'
  LEGACY_KEY = 'checklist'
  MERGE_WINDOW = 5.minutes
  MAX_PER_REQUEST = 100
  MAX_PER_ISSUE = 500
  DONE_RATIO_KEY = 'done_ratio'

  class Error < StandardError; end
  class NotAuthorized < Error; end
  class Invalid < Error
    attr_reader :key, :args

    def initialize(message = nil, key: nil, **args)
      super(message)
      @key = key
      @args = args
    end
  end
  class LimitExceeded < Error
    attr_reader :limit, :scope

    def initialize(message = nil, limit: nil, scope: :issue)
      super(message)
      @limit = limit
      @scope = scope
    end
  end

  def self.settings
    raw = Setting.plugin_redmine_friendly_checklists
    raw.respond_to?(:to_h) ? raw.to_h.stringify_keys : {}
  end

  def self.truthy?(value)
    TRUE_VALUES.include?(value)
  end

  def self.enabled?
    truthy?(settings['enabled'])
  end

  def self.auto_done_ratio?
    enabled? && truthy?(settings['auto_done_ratio'])
  end

  def self.block_closing?
    enabled? && truthy?(settings['block_closing'])
  end

  def self.notify_assignee?
    value = settings['notify_assignee']
    value.nil? || truthy?(value)
  end

  def self.legacy_plugin_installed?
    Redmine::Plugin.installed?(:redmine_checklists)
  end

  def self.add_items!(issue:, user:, items:)
    Writer.new(issue, user).add_items(items)
  end

  def self.toggle!(item, user, done:)
    Writer.new(item.issue, user).toggle(item.id, done)
  end

  def self.update_item!(item, user, attrs)
    Writer.new(item.issue, user).update_item(item.id, attrs)
  end

  def self.destroy_item!(item, user)
    Writer.new(item.issue, user).destroy_item(item.id)
  end

  def self.reorder!(issue, user, ids)
    Writer.new(issue, user).reorder(ids)
  end

  def self.assigned_items(user)
    return FriendlyChecklistItem.none unless enabled? && user.logged?

    issues = Issue.visible(user).where(Project.allowed_to_condition(user, :view_friendly_checklists)).select(:id)
    FriendlyChecklistItem.open_items
                         .where(assigned_to_id: [user.id] + user.group_ids, issue_id: issues)
                         .includes(:issue)
                         .order(:due_date, :issue_id, :position)
  end

  def self.js_config
    {
      i18n: {
        me: I18n.t(:fcl_me),
        nobody: I18n.t(:fcl_nobody),
        search: I18n.t(:label_search),
        error: I18n.t(:fcl_error_generic),
        hide_done: I18n.t(:fcl_hide_done),
        show_done: I18n.t(:fcl_show_done),
        clear_date: I18n.t(:fcl_clear_date)
      }
    }
  end
end
