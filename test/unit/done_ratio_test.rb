# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class DoneRatioTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues

  D = FriendlyChecklists::DoneRatio

  def test_ratio_floors_and_handles_empty
    assert_nil D.ratio(0, 0)
    assert_equal 0, D.ratio(0, 3)
    assert_equal 30, D.ratio(1, 3)
    assert_equal 60, D.ratio(2, 3)
    assert_equal 90, D.ratio(99, 100)
    assert_equal 100, D.ratio(3, 3)
  end

  def test_ratio_floors_to_redmine_interval
    with_settings(issue_done_ratio_interval: '10') do
      assert_equal 30, D.ratio(1, 3)
    end
    with_settings(issue_done_ratio_interval: '5') do
      assert_equal 30, D.ratio(1, 3)
      assert_equal 65, D.ratio(2, 3)
      assert_equal 100, D.ratio(3, 3)
    end
    with_settings(issue_done_ratio_interval: '30') do
      assert_equal 60, D.ratio(2, 3)
      assert_equal 100, D.ratio(3, 3)
      assert_equal 100, D.ratio(4, 3)
    end
    with_settings(issue_done_ratio_interval: '') { assert_equal 60, D.ratio(2, 3) }
    with_settings(issue_done_ratio_interval: '0') { assert_equal 60, D.ratio(2, 3) }
  end

  def test_not_applicable_when_tracker_disables_done_ratio
    tracker = Tracker.find(1)
    tracker.core_fields = Tracker::CORE_FIELDS - ['done_ratio']
    tracker.save!
    with_fcl_settings('auto_done_ratio' => '1') do
      assert_not D.applicable?(Issue.find(1))
      assert D.applicable?(Issue.find(1).tap { |i| i.tracker = Tracker.find(2) })
    end
  end

  def test_for_items_ignores_sections
    items = [
      FriendlyChecklistItem.new(subject: 'S', is_section: true),
      FriendlyChecklistItem.new(subject: 'A', is_done: true),
      FriendlyChecklistItem.new(subject: 'B', is_done: false)
    ]
    assert_equal 50, D.for_items(items)
    assert_nil D.for_items([FriendlyChecklistItem.new(subject: 'S', is_section: true)])
    assert_nil D.for_items([])
  end

  def test_for_issue_db_counts_saved_items
    issue = Issue.find(1)
    issue.friendly_checklist_items.create!(subject: 'S', is_section: true, position: 1)
    issue.friendly_checklist_items.create!(subject: 'A', is_done: true, position: 2)
    issue.friendly_checklist_items.create!(subject: 'B', position: 3)
    issue.friendly_checklist_items.create!(subject: 'C', position: 4)
    assert_equal 30, D.for_issue_db(issue)
    assert_nil D.for_issue_db(Issue.find(2))
  end

  def test_applicable_respects_settings_and_derived_parent
    issue = Issue.find(1)
    with_fcl_settings('auto_done_ratio' => '0') { assert_not D.applicable?(issue) }
    with_fcl_settings('auto_done_ratio' => '1') do
      assert D.applicable?(issue)
      with_settings(issue_done_ratio: 'issue_status') { assert_not D.applicable?(issue) }
      parent = Issue.generate!(project_id: 1)
      Issue.generate!(project_id: 1, parent_issue_id: parent.id)
      with_settings(parent_issue_done_ratio: 'derived') { assert_not D.applicable?(parent.reload) }
      with_settings(parent_issue_done_ratio: 'independent') { assert D.applicable?(parent.reload) }
      assert D.applicable?(Issue.new(project_id: 1))
    end
  end
end
