# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class SearchTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues

  def setup
    @me = member_with([:view_friendly_checklists], 'fcl_s_me')
    @blind = member_with([], 'fcl_s_blind')
    @issue = Issue.find(1)
    @issue.friendly_checklist_items.create!(subject: 'Objednat zxqgiriton', position: 1)
  end

  def ids(user, tokens, options = {})
    Issue.search_result_ranks_and_ids(tokens, user, nil, options).map(&:last)
  end

  def test_finds_issue_by_checklist_item
    assert_includes ids(@me, 'zxqgiriton'), 1
  end

  def test_finds_issue_by_section_heading
    @issue.friendly_checklist_items.create!(subject: 'Faze qwvsekce', position: 2, is_section: true)
    assert_includes ids(@me, 'qwvsekce'), 1
  end

  def test_requires_view_permission
    assert_not_includes ids(@blind, 'zxqgiriton'), 1
  end

  def test_disabled_plugin_does_not_search_checklists
    with_fcl_settings('enabled' => '0') do
      assert_not_includes ids(@me, 'zxqgiriton'), 1
    end
  end

  def test_titles_only_skips_checklists
    assert_not_includes ids(@me, 'zxqgiriton', titles_only: true), 1
  end

  def test_attachments_only_skips_checklists
    assert_not_includes ids(@me, 'zxqgiriton', attachments: 'only'), 1
  end

  def test_open_issues_scope_is_kept
    closed = Issue.find(8)
    assert closed.closed?
    closed.friendly_checklist_items.create!(subject: 'zxqgiriton zavrene', position: 1)
    admin = User.find(1)
    assert_includes ids(admin, 'zxqgiriton'), 8
    assert_not_includes ids(admin, 'zxqgiriton', open_issues: true), 8
  end

  def test_all_words_and_limit
    Issue.find(2).friendly_checklist_items.create!(subject: 'zxqgiriton jine', position: 1)
    assert_equal [1], ids(@me, %w[zxqgiriton objednat], all_words: true)
    assert_equal 1, ids(@me, 'zxqgiriton', limit: 1).size
    assert_equal 1, ids(@me, 'zxqgiriton').count(1), 'no duplicate ids'
  end

  def test_many_matching_items_do_not_eat_the_limit
    20.times { |i| @issue.friendly_checklist_items.create!(subject: "zxqgiriton #{i}", position: 10 + i) }
    Issue.find(2).friendly_checklist_items.create!(subject: 'zxqgiriton jine', position: 1)
    assert_equal [1, 2].sort, ids(@me, 'zxqgiriton', limit: 2).sort
  end

  def test_issue_matching_subject_and_checklist_is_listed_once
    @issue.friendly_checklist_items.create!(subject: @issue.subject, position: 2)
    assert_equal 1, ids(@me, @issue.subject.split.first).count(1)
  end

  def test_project_scope_and_other_project_without_permission
    other = Issue.find(5)
    assert_not_equal 1, other.project_id
    other.friendly_checklist_items.create!(subject: 'zxqgiriton cizi', position: 1)
    admin = User.find(1)
    assert_includes ids(admin, 'zxqgiriton'), 5
    assert_not_includes Issue.search_result_ranks_and_ids('zxqgiriton', admin, Project.find(1)).map(&:last), 5
    assert_empty Issue.search_result_ranks_and_ids('zxqgiriton', admin, [])
    assert_not_includes ids(@me, 'zxqgiriton'), 5
  end

  def test_search_page_lists_issue
    log_user('fcl_s_me', 'fcl12345')
    get '/search', params: { q: 'zxqgiriton', issues: 1 }
    assert_response :success
    assert_select 'dl#search-results dt a[href=?]', '/issues/1'
  end
end
