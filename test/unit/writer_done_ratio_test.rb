# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class WriterDoneRatioTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  W = FriendlyChecklists::Writer

  def setup
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_d_editor')
    User.current = @editor
    @issue = Issue.find(1)
    @issue.update_columns(done_ratio: 0)
  end

  def writer(issue = @issue)
    W.new(Issue.find(issue.id), @editor)
  end

  def ratio_details(issue = @issue)
    JournalDetail.joins(:journal).where(journals: { journalized_type: 'Issue', journalized_id: issue.id,
                                                    user_id: @editor.id },
                                        property: 'attr', prop_key: 'done_ratio')
  end

  def on(&block)
    with_fcl_settings('auto_done_ratio' => '1', &block)
  end

  def test_toggle_add_destroy_recalculate
    on do
      a, b = writer.add_items([{ subject: 'A' }, { subject: 'B' }, { subject: 'S', is_section: '1' }])
      assert_equal 0, @issue.reload.done_ratio
      writer.toggle(a.id, true)
      assert_equal 50, @issue.reload.done_ratio
      c = writer.add_items([{ subject: 'C' }]).first
      assert_equal 30, @issue.reload.done_ratio
      writer.destroy_item(c.id)
      assert_equal 50, @issue.reload.done_ratio
      writer.toggle(b.id, true)
      assert_equal 100, @issue.reload.done_ratio
    end
  end

  def test_detail_in_same_journal_without_mail
    on do
      a = writer.add_items([{ subject: 'A' }, { subject: 'B' }]).first
      ActionMailer::Base.deliveries.clear
      with_settings(notified_events: %w[issue_updated]) { writer.toggle(a.id, true) }
      assert_equal 0, ActionMailer::Base.deliveries.size
      d = ratio_details.first
      assert d
      assert d.journal.details.any? { |x| x.property == 'friendly_checklist' }
    end
  end

  def test_toggle_back_and_forth_keeps_single_detail
    on do
      a = writer.add_items([{ subject: 'A' }, { subject: 'B' }]).first
      writer.toggle(a.id, true)
      writer.toggle(a.id, false)
      assert_equal 0, @issue.reload.done_ratio
      assert_equal 0, ratio_details.count
      writer.toggle(a.id, true)
      assert_equal 1, ratio_details.count
    end
  end

  def test_update_and_reorder_do_not_touch_ratio
    on do
      a, b = writer.add_items([{ subject: 'A' }, { subject: 'B' }])
      @issue.reload.update_columns(done_ratio: 70)
      writer.update_item(a.id, subject: 'A2')
      writer.reorder([b.id, a.id])
      assert_equal 70, @issue.reload.done_ratio
    end
  end

  def test_sections_only_and_disabled_do_nothing
    @issue.reload.update_columns(done_ratio: 40)
    on { writer.add_items([{ subject: 'S', is_section: '1' }]) }
    assert_equal 40, @issue.reload.done_ratio
    with_fcl_settings('auto_done_ratio' => '0') do
      a = writer.add_items([{ subject: 'A' }]).first
      writer.toggle(a.id, true)
    end
    assert_equal 40, @issue.reload.done_ratio, 'option off'
    with_fcl_settings('auto_done_ratio' => '1', 'enabled' => '0') do
      assert_not FriendlyChecklists::DoneRatio.applicable?(@issue)
    end
  end

  def test_status_mode_does_nothing
    on do
      with_settings(issue_done_ratio: 'issue_status') do
        a = writer.add_items([{ subject: 'A' }]).first
        writer.toggle(a.id, true)
        assert_equal 0, @issue.reload.read_attribute(:done_ratio)
      end
    end
  end

  def test_child_updates_derived_parent
    on do
      with_settings(parent_issue_done_ratio: 'derived') do
        parent = Issue.generate!(project_id: 1)
        child = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
        a = writer(child).add_items([{ subject: 'A' }, { subject: 'B' }]).first
        writer(child).toggle(a.id, true)
        assert_equal 50, child.reload.done_ratio
        assert_equal 50, parent.reload.done_ratio
        writer(parent).add_items([{ subject: 'P' }])
        assert_equal 50, parent.reload.done_ratio, 'derived parent ignores its own checklist'
      end
    end
  end

  def test_stale_parent_is_retried_once_then_ignored
    on do
      parent = Issue.generate!(project_id: 1)
      child = Issue.generate!(project_id: 1, parent_issue_id: parent.id)
      a = writer(child).add_items([{ subject: 'A' }, { subject: 'B' }]).first
      Issue.any_instance.expects(:recalculate_attributes_for).twice.raises(ActiveRecord::StaleObjectError.new)
      writer(child).toggle(a.id, true)
      assert FriendlyChecklistItem.find(a.id).is_done
      assert_equal 50, child.reload.done_ratio
    end
  end
end
