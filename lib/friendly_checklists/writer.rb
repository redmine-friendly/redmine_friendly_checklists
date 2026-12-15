# frozen_string_literal: true

module FriendlyChecklists
  class Writer
    UPDATABLE = %w[subject assigned_to_id due_date].freeze

    def initialize(issue, user)
      @issue = issue
      @user = user
    end

    def add_items(list)
      raise Invalid.new('no items', key: :fcl_error_no_items) if list.blank?
      if list.size > MAX_PER_REQUEST
        raise LimitExceeded.new("max #{MAX_PER_REQUEST} items per request", limit: MAX_PER_REQUEST, scope: :request)
      end

      transaction do
        authorize!(Policy.can_edit?(@user, @issue))
        if scope.count + list.size > MAX_PER_ISSUE
          raise LimitExceeded.new("max #{MAX_PER_ISSUE} items per issue", limit: MAX_PER_ISSUE)
        end

        position = scope.maximum(:position).to_i
        journal = nil
        created = list.map do |attrs|
          attrs = attrs.to_h.symbolize_keys
          position += 1
          item = scope.new(subject: attrs[:subject], is_section: FriendlyChecklists.truthy?(attrs[:is_section]),
                           assigned_to_id: attrs[:assigned_to_id].presence, due_date: parse_date(attrs[:due_date]),
                           position: position, author: @user)
          item.save!
          notifier.add(item)
          journal = recorder.record(item.id, nil, Snapshot.of(item)) || journal
          item
        end
        @issue.touch
        sync_done_ratio(journal)
        notifier.schedule
        created
      end
    end

    def toggle(item_id, done)
      done = FriendlyChecklists.truthy?(done)
      transaction do
        item = scope.lock.find(item_id)
        authorize!(Policy.can_toggle?(@user, item))
        raise Invalid.new('section cannot be ticked', key: :fcl_error_section_tick) if item.is_section

        if item.is_done != done
          before = Snapshot.of(item)
          item.is_done = done
          item.done_by = done ? @user : nil
          item.done_at = done ? Time.current : nil
          item.save!
          journal = recorder.record(item.id, before, Snapshot.of(item))
          @issue.touch
          sync_done_ratio(journal)
        end
        item
      end
    end

    def update_item(item_id, attrs)
      attrs = attrs.to_h.stringify_keys.slice(*UPDATABLE)
      transaction do
        authorize!(Policy.can_edit?(@user, @issue))
        item = scope.lock.find(item_id)
        before = Snapshot.of(item)
        item.subject = attrs['subject'] if attrs.key?('subject')
        item.assigned_to_id = attrs['assigned_to_id'].presence if attrs.key?('assigned_to_id')
        item.due_date = parse_date(attrs['due_date']) if attrs.key?('due_date')
        item.save!
        notifier.add(item) if item.saved_change_to_assigned_to_id?
        after = Snapshot.of(item)
        if before != after
          recorder.record(item.id, before, after)
          @issue.touch
        end
        notifier.schedule
        item
      end
    end

    def destroy_item(item_id)
      transaction do
        authorize!(Policy.can_edit?(@user, @issue))
        item = scope.lock.find(item_id)
        before = Snapshot.of(item)
        item.destroy!
        renumber(scope.order(:position, :id).pluck(:id))
        journal = recorder.record(item_id, before, nil)
        @issue.touch
        sync_done_ratio(journal)
      end
      nil
    end

    def reorder(ids)
      given = Array(ids).map { |v| Integer(v.to_s, 10, exception: false) }
      raise Invalid.new('invalid ids', key: :fcl_error_invalid_order) if given.any?(&:nil?)

      transaction do
        authorize!(Policy.can_edit?(@user, @issue))
        current = scope.order(:position, :id).pluck(:id)
        unless given.uniq.size == given.size && given.sort == current.sort
          raise Invalid.new('reorder needs the full list of item ids', key: :fcl_error_reorder_stale)
        end

        if given != current
          renumber(given)
          @issue.touch
        end
      end
      nil
    end

    private

    def transaction(&block)
      @notifier = nil
      Issue.transaction do
        @issue.lock!
        block.call
      end
    end

    def scope
      FriendlyChecklistItem.where(issue_id: @issue.id)
    end

    def recorder
      @recorder ||= HistoryRecorder.new(@issue, @user)
    end

    def sync_done_ratio(journal)
      return unless DoneRatio.applicable?(@issue)

      ratio = DoneRatio.for_issue_db(@issue)
      old = @issue.done_ratio.to_i
      return if ratio.nil? || ratio == old

      @issue.update_columns(done_ratio: ratio)
      recorder.record_done_ratio(journal, old, ratio) if journal
      recalculate_parent
    end

    def recalculate_parent
      return unless @issue.parent_id

      attempts = 0
      begin
        Issue.transaction(requires_new: true) { @issue.send(:recalculate_attributes_for, @issue.parent_id) }
      rescue ActiveRecord::StaleObjectError
        attempts += 1
        retry if attempts < 2
        Rails.logger.warn("friendly_checklists: done ratio of parent ##{@issue.parent_id} not recalculated (stale)")
      end
    end

    def notifier
      @notifier ||= AssigneeNotifier.new(@issue, @user)
    end

    def renumber(ids)
      ids.each_with_index do |id, index|
        FriendlyChecklistItem.where(id: id).where.not(position: index + 1).update_all(position: index + 1)
      end
    end

    def parse_date(value)
      return nil if value.blank?
      return value if value.is_a?(Date)

      Date.iso8601(value.to_s)
    rescue ArgumentError
      raise Invalid.new('invalid date', key: :fcl_error_invalid_date)
    end

    def authorize!(allowed)
      raise NotAuthorized unless allowed
    end
  end
end
