# frozen_string_literal: true

class FriendlyChecklistItem < ApplicationRecord
  belongs_to :issue, inverse_of: :friendly_checklist_items
  belongs_to :assigned_to, class_name: 'Principal', optional: true
  belongs_to :done_by, class_name: 'User', optional: true
  belongs_to :author, class_name: 'User', optional: true

  attr_accessor :skip_assignee_validation

  scope :items, -> { where(is_section: false) }
  scope :open_items, -> { items.where(is_done: false) }

  before_validation :normalize
  validates :subject, presence: true, length: { maximum: 512 }
  validates :position, presence: true
  validate :assignee_is_assignable
  after_save :watch_issue_as_assignee

  def assignee?(user)
    return false if is_section || assigned_to_id.nil? || !user.is_a?(User)
    assigned_to_id == user.id || user.group_ids.include?(assigned_to_id)
  end

  private

  def normalize
    self.subject = subject.to_s.strip
    if is_section
      self.is_done = false
      self.assigned_to_id = nil
      self.due_date = nil
    end
    unless is_done
      self.done_by_id = nil
      self.done_at = nil
    end
    self.position ||= next_position
  end

  def next_position
    siblings = issue ? issue.friendly_checklist_items.map(&:position).compact : []
    (siblings.max || 0) + 1
  end

  def assignee_is_assignable
    return if assigned_to_id.blank? || issue.blank? || skip_assignee_validation
    return unless new_record? || will_save_change_to_assigned_to_id?
    return if issue.assignable_users.to_a.any? { |p| p.id == assigned_to_id }

    errors.add(:assigned_to, :invalid)
  end

  def watch_issue_as_assignee
    return if assigned_to.nil? || !saved_change_to_assigned_to_id? || !issue.persisted?
    return if issue.watched_by?(assigned_to)

    issue.add_watcher(assigned_to)
  end
end
