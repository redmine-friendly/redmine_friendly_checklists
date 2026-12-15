# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class AssigneeNotifierTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  def setup
    @issue = Issue.find(1)
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_n_editor')
    @assignee = member_with(%i[view_friendly_checklists done_friendly_checklists], 'fcl_n_assignee')
    @other = member_with(%i[view_friendly_checklists done_friendly_checklists], 'fcl_n_other')
    User.current = @editor
    ActionMailer::Base.deliveries.clear
  end

  def notifying(&block)
    with_settings(notified_events: ['issue_updated'], issue_group_assignment: '1') do
      with_fcl_settings('notify_assignee' => '1', &block)
    end
  end

  def writer
    FriendlyChecklists::Writer.new(Issue.find(@issue.id), @editor)
  end

  def item(subject = 'A')
    writer.add_items([{ subject: subject }]).first
  end

  def mails
    ActionMailer::Base.deliveries
  end

  def recipients
    mails.flat_map(&:to).sort
  end

  def body_of(user)
    mails.detect { |m| m.to == [user.mail] }.parts.map(&:decoded).join("\n")
  end

  def team(*users)
    group = Group.generate!
    users.each { |u| group.users << u }
    role = assignable_role(%i[view_issues view_friendly_checklists])
    Member.create!(principal: group, project: @issue.project, roles: [role])
    group.reload
  end

  def test_update_item_assigning_user_sends_one_mail
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    assert_equal [@assignee.mail], recipients
    assert_includes body_of(@assignee), 'A'
  end

  def test_same_assignee_or_other_fields_send_nothing
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    mails.clear
    notifying do
      writer.update_item(it.id, assigned_to_id: @assignee.id)
      writer.update_item(it.id, subject: 'A2', due_date: '2026-10-20')
    end
    assert_empty mails
  end

  def test_reassign_mails_only_new_assignee
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    mails.clear
    notifying { writer.update_item(it.id, assigned_to_id: @other.id) }
    assert_equal [@other.mail], recipients
  end

  def test_unassign_sends_nothing
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    mails.clear
    notifying { writer.update_item(it.id, assigned_to_id: '') }
    assert_empty mails
  end

  def test_self_assign_sends_nothing
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @editor.id) }
    assert_empty mails
  end

  def test_section_sends_nothing
    notifying { writer.add_items([{ subject: 'Sekce', is_section: '1', assigned_to_id: @assignee.id }]) }
    assert_empty mails
  end

  def test_add_items_batch_sends_one_mail_per_user
    notifying do
      writer.add_items([{ subject: 'P1', assigned_to_id: @assignee.id },
                        { subject: 'P2', assigned_to_id: @assignee.id },
                        { subject: 'P3', assigned_to_id: @assignee.id },
                        { subject: 'Q1', assigned_to_id: @other.id },
                        { subject: 'Bez' }])
    end
    assert_equal [@assignee.mail, @other.mail].sort, recipients
    body = body_of(@assignee)
    %w[P1 P2 P3].each { |s| assert_includes body, s }
    assert_not_includes body, 'Q1'
  end

  def test_group_assignment_mails_members_except_author
    group = team(@assignee, @other, @editor)
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: group.id) }
    assert_equal [@assignee.mail, @other.mail].sort, recipients
  end

  def test_direct_and_group_assignee_gets_one_mail
    group = team(@assignee)
    notifying do
      writer.add_items([{ subject: 'Primo', assigned_to_id: @assignee.id },
                        { subject: 'Skupinou', assigned_to_id: group.id }])
    end
    assert_equal [@assignee.mail], recipients
    body = body_of(@assignee)
    assert_includes body, 'Primo'
    assert_includes body, 'Skupinou'
  end

  def test_private_issue_invisible_to_assignee_sends_nothing
    @editor.roles_for_project(@issue.project).each { |r| r.update!(issues_visibility: 'all') }
    @issue.update_column(:is_private, true)
    it = item
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    assert_empty mails
  end

  def test_outer_rollback_sends_nothing
    it = item
    notifying do
      Issue.transaction do
        FriendlyChecklists.update_item!(FriendlyChecklistItem.find(it.id), @editor, 'assigned_to_id' => @assignee.id)
        raise ActiveRecord::Rollback
      end
    end
    assert_empty mails
    assert_nil it.reload.assigned_to_id
  end

  def test_outer_transaction_sends_after_commit
    it = item
    notifying do
      Issue.transaction do
        FriendlyChecklists.update_item!(FriendlyChecklistItem.find(it.id), @editor, 'assigned_to_id' => @assignee.id)
        assert_empty mails, 'nothing before the outer commit'
      end
    end
    assert_equal [@assignee.mail], recipients
  end

  def test_deleted_item_still_mails_snapshot
    it = item('Smazana')
    notifier = FriendlyChecklists::AssigneeNotifier.new(@issue, @editor)
    notifying do
      Issue.transaction do
        it.update_column(:assigned_to_id, @assignee.id)
        notifier.add(it.reload)
        notifier.schedule
        it.destroy!
      end
    end
    assert_includes body_of(@assignee), 'Smazana'
  end

  def test_delivery_error_does_not_break_the_write
    it = item
    FriendlyChecklistMailer.stubs(:item_assigned).raises(StandardError, 'smtp down')
    notifying { writer.update_item(it.id, assigned_to_id: @assignee.id) }
    assert_equal @assignee.id, it.reload.assigned_to_id
    assert_empty mails
  end

  def test_reused_writer_does_not_mail_rolled_back_items
    w = writer
    target = item('Pozdeji')
    notifying do
      assert_raises(ActiveRecord::RecordInvalid) do
        w.add_items([{ subject: 'Vracena', assigned_to_id: @assignee.id }, { subject: 'x' * 600 }])
      end
      w.update_item(target.id, assigned_to_id: @other.id)
    end
    assert_equal [@other.mail], recipients
    assert_not_includes body_of(@other), 'Vracena'
  end
end
