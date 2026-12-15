# frozen_string_literal: true

class FriendlyChecklistMailer < Mailer
  def self.assignment_token(issue, items, user)
    host = Setting.mail_from.to_s.strip.gsub(%r{^.*@|>}, '')
    host = "#{::Socket.gethostname}.redmine" if host.empty?
    ids = items.map { |item| item['id'] }.join('-')
    "redmine.friendly_checklist-#{issue.id}-#{ids}.#{Time.now.utc.strftime('%Y%m%d%H%M%S%L')}.#{user.id}@#{host}"
  end

  def item_assigned(user, issue, items, author)
    return unless FriendlyChecklists::AssigneeNotifier.deliverable?(user, issue, author)

    redmine_headers 'Project' => issue.project.identifier,
                    'Issue-Tracker' => issue.tracker.name,
                    'Issue-Id' => issue.id,
                    'Issue-Author' => issue.author&.login
    references issue
    @author = author
    @issue = issue
    @user = user
    @items = items
    @issue_url = url_for(controller: 'issues', action: 'show', id: issue)
    mail to: user,
         subject: "[#{issue.project.name} - #{issue.tracker.name} ##{issue.id}] #{issue.subject}",
         message_id: "<#{self.class.assignment_token(issue, items, user)}>"
  end
end
