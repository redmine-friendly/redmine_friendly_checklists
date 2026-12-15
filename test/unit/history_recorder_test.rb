# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class HistoryRecorderTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details

  R = FriendlyChecklists::HistoryRecorder

  def setup
    @issue = Issue.find(1)
    @user = User.find(2)
    @other = User.find(3)
    ActionMailer::Base.deliveries.clear
  end

  def snap(done)
    { 'subject' => 'A', 'section' => false, 'done' => done, 'assigned_to_id' => nil, 'due_date' => nil }
  end

  def record(user, id, before, after)
    Issue.transaction { R.new(@issue, user).record(id, before, after) }
  end

  def test_creates_journal_with_detail_and_no_mail
    with_settings(notified_events: %w[issue_updated]) do
      j = nil
      assert_difference 'Journal.count', 1 do
        j = record(@user, 10, nil, snap(false))
      end
      d = j.details.first
      assert_equal 'friendly_checklist', d.property
      assert_equal '10', d.prop_key
      assert_nil d.old_value
      assert_equal snap(false), JSON.parse(d.value)
      assert_equal '', j.notes.to_s
      assert_equal 0, ActionMailer::Base.deliveries.size
    end
  end

  def test_no_op_when_equal
    assert_no_difference 'Journal.count' do
      assert_nil record(@user, 10, snap(true), snap(true))
    end
  end

  def test_merges_into_recent_own_checklist_journal
    j1 = record(@user, 10, snap(false), snap(true))
    j2 = record(@user, 10, snap(true), snap(false))
    assert_equal j1.id, j2.id
    assert_equal 2, j1.reload.details.count, 'mistaken toggle stays as two rows'
    assert_equal [snap(true), snap(false)], j1.details.order(:id).map { |d| JSON.parse(d.value) }
  end

  def test_new_journal_after_window
    j1 = record(@user, 10, snap(false), snap(true))
    j1.update_column(:created_on, 6.minutes.ago)
    assert_not_equal j1.id, record(@user, 10, snap(true), snap(false)).id
  end

  def test_new_journal_for_other_user
    j1 = record(@user, 10, snap(false), snap(true))
    assert_not_equal j1.id, record(@other, 10, snap(true), snap(false)).id
  end

  def test_no_merge_into_journal_with_notes_or_other_details
    j = Journal.create!(journalized: @issue, user: @user, notes: 'komentar')
    assert_not_equal j.id, record(@user, 10, nil, snap(false)).id
    j2 = Journal.new(journalized: @issue, user: @user, notes: '')
    j2.details.build(property: 'attr', prop_key: 'status_id', old_value: '1', value: '2')
    j2.save!
    assert_not_equal j2.id, record(@user, 11, nil, snap(false)).id
  end

  def test_no_merge_into_private_notes_journal
    j = record(@user, 9, nil, snap(false))
    j.update_column(:private_notes, true)
    assert_not_equal j.id, record(@user, 10, nil, snap(false)).id
  end

  def test_done_ratio_detail_updated_then_removed
    j = record(@user, 10, nil, snap(false))
    rec = R.new(@issue, @user)
    rec.record_done_ratio(j, 0, 50)
    rec.record_done_ratio(j, 50, 100)
    d = j.details.where(property: 'attr', prop_key: 'done_ratio')
    assert_equal 1, d.count
    assert_equal ['0', '100'], [d.first.old_value, d.first.value]
    rec.record_done_ratio(j, 100, 0)
    assert_equal 0, j.details.where(property: 'attr', prop_key: 'done_ratio').count
  end

  def test_journal_with_done_ratio_detail_still_merges
    j = record(@user, 10, nil, snap(false))
    R.new(@issue, @user).record_done_ratio(j, 0, 50)
    assert_no_difference 'Journal.count' do
      record(@user, 10, snap(false), snap(true))
    end
  end

  def test_core_done_ratio_journal_is_not_merged
    core = Journal.new(journalized: @issue, user: @user, notes: '')
    core.details.build(property: 'attr', prop_key: 'done_ratio', old_value: '0', value: '30')
    core.save!
    j = nil
    assert_difference 'Journal.count', 1 do
      j = record(@user, 10, nil, snap(false))
    end
    assert_not_equal core.id, j.id
    assert_equal 1, core.reload.details.count
  end
end
