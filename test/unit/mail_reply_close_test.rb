# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class MailReplyCloseTest < ActiveSupport::TestCase
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers, :workflows

  def setup
    ActionMailer::Base.deliveries.clear
    User.current = nil
    allow_closing(User.find(2))
    @issue = Issue.generate!(project_id: 1, tracker_id: 1, status_id: 1, author_id: 2)
    assert_not @issue.closed?
  end

  # Keyword lines are read from a plain text body; text formatting plugins
  # (e.g. redmine_ckeditor) may rewrite the body, so the test pins it.
  def reply(note)
    <<~EML
      From: "John Smith" <jsmith@somenet.foo>
      To: <redmine@somenet.foo>
      Subject: Re: [eCookbook - Bug ##{@issue.id}] Cannot print recipes
      Message-ID: <fcl-#{note}@somenet.foo>
      Date: Sat, 21 Jun 2008 18:41:39 +0200
      MIME-Version: 1.0
      Content-Type: text/plain; charset=utf-8

      #{note}

      Status: Closed
    EML
  end

  def receive(note)
    MailHandler.any_instance.stubs(:cleaned_up_text_body).returns(String.new("#{note}\n\nStatus: Closed\n"))
    with_fcl_settings('block_closing' => '1') do
      MailHandler.receive(reply(note), allow_override: ['status'])
    end
  end

  def noted?(text)
    Journal.where(journalized: @issue).pluck(:notes).any? { |n| n.to_s.include?(text) }
  end

  def test_reply_closing_issue_without_open_items_closes_it
    result = receive('fcl-closed')
    assert_kind_of Journal, result
    assert @issue.reload.closed?
    assert noted?('fcl-closed')
  end

  def test_reply_closing_issue_with_open_item_is_rejected_with_comment
    @issue.friendly_checklist_items.create!(subject: 'A', position: 1)
    assert_not User.find_by_mail('jsmith@somenet.foo').admin?
    assert_equal false, receive('fcl-blocked')
    assert_not @issue.reload.closed?
    assert_not noted?('fcl-blocked')
  end
end
