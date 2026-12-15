# frozen_string_literal: true

module FriendlyChecklists
  class HistoryRecorder
    def initialize(issue, user)
      @issue = issue
      @user = user
    end

    def record(item_id, before, after)
      return nil if before == after

      attrs = { property: PROPERTY, prop_key: item_id.to_s,
                old_value: Snapshot.dump(before), value: Snapshot.dump(after) }
      journal = mergeable_journal
      if journal
        journal.details.create!(attrs)
      else
        journal = Journal.new(journalized: @issue, user: @user, notes: '')
        journal.notify = false
        journal.details.build(attrs)
        journal.save!
      end
      journal
    end

    def record_done_ratio(journal, old_ratio, new_ratio)
      detail = journal.details.find_by(property: 'attr', prop_key: DONE_RATIO_KEY)
      if detail.nil?
        journal.details.create!(property: 'attr', prop_key: DONE_RATIO_KEY,
                                old_value: old_ratio.to_s, value: new_ratio.to_s)
      elsif detail.old_value.to_s == new_ratio.to_s
        detail.destroy!
      else
        detail.update!(value: new_ratio.to_s)
      end
      nil
    end

    private

    def mergeable_journal
      last = Journal.where(journalized_type: 'Issue', journalized_id: @issue.id).order(id: :desc).first
      return nil unless last
      return nil unless last.user_id == @user.id
      return nil unless last.created_on >= MERGE_WINDOW.ago
      return nil if last.notes.present? || last.private_notes?

      details = last.details.to_a
      return nil unless details.any? { |d| d.property == PROPERTY }
      return nil unless details.all? { |d| d.property == PROPERTY || done_ratio_detail?(d) }

      last
    end

    def done_ratio_detail?(detail)
      detail.property == 'attr' && detail.prop_key == DONE_RATIO_KEY
    end
  end
end
