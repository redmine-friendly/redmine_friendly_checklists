# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class FriendlyChecklistMailerTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  def setup
    @issue = Issue.find(1)
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_m_editor')
    @assignee = member_with(%i[view_friendly_checklists done_friendly_checklists], 'fcl_m_assignee')
    @blind = member_with([], 'fcl_m_blind')
    @items = [{ 'id' => 11, 'subject' => 'Objednat HW', 'due_date' => '2026-10-20' }]
    ActionMailer::Base.deliveries.clear
  end

  def notifying(events: ['issue_updated'], &block)
    with_settings(notified_events: events, plain_text_mail: '0') do
      with_fcl_settings('notify_assignee' => '1', &block)
    end
  end

  def deliver(user, items = @items, author: @editor)
    FriendlyChecklistMailer.item_assigned(user, @issue, items, author).deliver_now
  end

  def mails
    ActionMailer::Base.deliveries
  end

  def body(mail = mails.last)
    mail.parts.map(&:decoded).join("\n")
  end

  def test_default_setting_is_on
    assert_equal '1', Redmine::Plugin.find(:redmine_friendly_checklists).settings[:default]['notify_assignee']
  end

  def test_mail_to_assignee_has_core_like_headers
    notifying { deliver(@assignee) }
    assert_equal 1, mails.size
    mail = mails.last
    assert_equal [@assignee.mail], mail.to
    assert_equal "[#{@issue.project.name} - #{@issue.tracker.name} ##{@issue.id}] #{@issue.subject}", mail.subject
    assert_match(/\Aredmine\.friendly_checklist-#{@issue.id}-11\.\d+\.#{@assignee.id}@/, mail.message_id)
    assert_includes mail.header['References'].to_s, Mailer.references_for(@issue, @assignee)
    assert_nil mail.header['In-Reply-To']
    assert_equal @issue.id.to_s, mail.header['X-Redmine-Issue-Id'].to_s
    assert_includes body, 'Objednat HW'
    assert_includes body, "/issues/#{@issue.id}"
  end

  def test_english_and_czech_text_in_both_parts
    notifying { deliver(@assignee) }
    mail = mails.last
    assert_equal 2, mail.parts.size
    mail.parts.each { |part| assert_includes part.decoded, "#{@editor.name} assigned you a checklist item:" }

    @assignee.update!(language: 'cs')
    notifying { deliver(@assignee, @items + [{ 'id' => 12, 'subject' => 'Druha', 'due_date' => nil }]) }
    mails.last.parts.each do |part|
      assert_includes part.decoded, "Byly vám přiřazeny položky checklistu (přiřadil uživatel #{@editor.name}):"
      assert_includes part.decoded, 'Druha'
    end
    notifying { deliver(@assignee) }
    assert_includes body, "Byla vám přiřazena položka checklistu (přiřadil uživatel #{@editor.name}):"
  end

  def test_html_part_escapes_subject
    notifying { deliver(@assignee, [{ 'id' => 11, 'subject' => '<b>x</b>', 'due_date' => nil }]) }
    html = mails.last.parts.detect { |p| p.content_type.to_s.start_with?('text/html') }.decoded
    assert_includes html, '&lt;b&gt;x&lt;/b&gt;'
    assert_not_includes html, '<b>x</b>'
  end

  def test_no_mail_without_view_permission
    notifying { deliver(@blind) }
    assert_empty mails
  end

  def test_no_mail_to_author
    notifying { deliver(@editor) }
    assert_empty mails
  end

  def test_no_mail_to_locked_user
    @assignee.lock!
    notifying { deliver(@assignee) }
    assert_empty mails
  end

  def test_only_none_mail_notification_blocks
    User::MAIL_NOTIFICATION_OPTIONS.map(&:first).each do |option|
      @assignee.update_column(:mail_notification, option)
      mails.clear
      notifying { deliver(User.find(@assignee.id)) }
      expected = option == 'none' ? 0 : 1
      assert_equal expected, mails.size, "mail_notification=#{option}"
    end
  end

  def test_setting_off_blocks
    with_settings(notified_events: ['issue_updated']) do
      with_fcl_settings('notify_assignee' => '0') { deliver(@assignee) }
    end
    assert_empty mails
  end

  def test_missing_setting_key_means_enabled
    with_settings(notified_events: ['issue_updated'], plugin_redmine_friendly_checklists: { 'enabled' => '1' }) do
      assert FriendlyChecklists.notify_assignee?
      deliver(@assignee)
    end
    assert_equal 1, mails.size
  end

  def test_plugin_disabled_blocks
    with_settings(notified_events: ['issue_updated']) do
      with_fcl_settings('enabled' => '0', 'notify_assignee' => '1') { deliver(@assignee) }
    end
    assert_empty mails
  end

  def test_notified_events_filter
    notifying(events: []) { deliver(@assignee) }
    assert_empty mails
    notifying(events: ['issue_added']) { deliver(@assignee) }
    assert_empty mails
    notifying(events: ['issue_assigned_to_updated']) { deliver(@assignee) }
    assert_equal 1, mails.size
  end
end
