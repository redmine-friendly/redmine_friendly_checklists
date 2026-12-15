# frozen_string_literal: true

module FriendlyChecklists
  module IssuePatch
    def self.prepended(base)
      base.has_many :friendly_checklist_items, -> { order(:position, :id) },
                    class_name: 'FriendlyChecklistItem', dependent: :delete_all,
                    autosave: true, inverse_of: :issue
      base.before_validation :friendly_checklist_drop_unpermitted_copy, if: :new_record?
      base.before_save :friendly_checklist_apply_done_ratio, if: :new_record?
      base.validate :friendly_checklist_items_within_limit
      base.validate :friendly_checklist_closing_allowed
      base.before_save :friendly_checklist_guard_closing, prepend: true
    end

    attr_writer :friendly_checklist_progress
    attr_accessor :fcl_copied_items

    def friendly_checklist_progress
      return @friendly_checklist_progress if defined?(@friendly_checklist_progress)

      @friendly_checklist_progress = FriendlyChecklists::Progress.for_issue(self, User.current)
    end

    private

    def friendly_checklist_drop_unpermitted_copy
      return unless fcl_copied_items
      return if FriendlyChecklists::FormItems.editable?(self, User.current)

      FriendlyChecklists::FormItems.discard(self)
    end

    def friendly_checklist_apply_done_ratio
      return unless FriendlyChecklists::DoneRatio.applicable?(self)

      ratio = FriendlyChecklists::DoneRatio.for_items(friendly_checklist_items.target)
      self.done_ratio = ratio unless ratio.nil?
    end

    def friendly_checklist_closing_allowed
      message = friendly_checklist_closing_error
      errors.add(:base, message) if message
    end

    def friendly_checklist_guard_closing
      message = friendly_checklist_closing_error
      return unless message

      errors.add(:base, message)
      throw :abort
    end

    def friendly_checklist_closing_error
      return nil unless FriendlyChecklists.block_closing?
      return nil if User.current.admin? || friendly_checklist_copy_keeps_status? || !closing?

      count = friendly_checklist_open_count
      return nil if count.zero?

      if FriendlyChecklists::Policy.can_view_project?(User.current, project)
        ::I18n.t(:fcl_error_close_open_items, count: count)
      else
        ::I18n.t(:fcl_error_close_open_checklist)
      end
    end

    def friendly_checklist_copy_keeps_status?
      copy? && status_id == @copied_from.status_id
    end

    def friendly_checklist_open_count
      if new_record?
        friendly_checklist_items.target.count { |i| !i.is_section && !i.is_done && !i.marked_for_destruction? }
      else
        FriendlyChecklistItem.open_items.where(issue_id: id).count
      end
    end

    def friendly_checklist_items_within_limit
      return unless association(:friendly_checklist_items).target.any?(&:new_record?)
      return if friendly_checklist_items.size <= FriendlyChecklists::MAX_PER_ISSUE

      errors.add(:base, ::I18n.t(:fcl_error_too_many, count: FriendlyChecklists::MAX_PER_ISSUE))
    end
  end
end
