# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class IssueQueryTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :queries

  def setup
    @me = member_with([:view_friendly_checklists], 'fcl_q_me')
    member_with([], 'fcl_q_blind')
    @i1 = Issue.find(1)
    @i2 = Issue.find(2)
    @i1.friendly_checklist_items.create!(subject: 'S', position: 1, is_section: true)
    @i1.friendly_checklist_items.create!(subject: 'A', position: 2, is_done: true)
    @i1.friendly_checklist_items.create!(subject: 'B', position: 3, assigned_to_id: @me.id)
    @i2.friendly_checklist_items.create!(subject: 'C', position: 1, is_done: true)
  end

  def ids_for(filters)
    User.current = User.find_by(login: 'fcl_q_me')
    q = IssueQuery.new(name: '_', project: Project.find(1))
    filters.each { |f, (op, vals)| q.add_filter(f, op, vals) }
    q.issues.map(&:id)
  end

  def test_filters
    assert_includes ids_for('friendly_checklist' => ['=', ['open']]), 1
    assert_not_includes ids_for('friendly_checklist' => ['=', ['open']]), 2
    assert_includes ids_for('friendly_checklist' => ['=', ['done']]), 2
    assert_not_includes ids_for('friendly_checklist' => ['=', ['done']]), 1
    assert_equal [1, 2].sort, (ids_for('friendly_checklist' => ['=', ['any']]) & [1, 2]).sort
    assert_equal [1], ids_for('friendly_checklist_assignee' => ['=', ['me']])
    assert_not_includes ids_for('friendly_checklist_assignee' => ['!', ['me']]), 1
  end

  def test_negated_filter_stays_inside_allowed_projects
    User.current = User.find_by(login: 'fcl_q_me')
    q = IssueQuery.new(name: '_')
    q.add_filter('friendly_checklist', '!', ['any'])
    list = q.issues
    assert_includes list.map(&:id), 3
    assert_empty Issue.find(3).friendly_checklist_items
    projects = list.map(&:project_id).uniq
    assert projects.all? { |pid| User.current.allowed_to?(:view_friendly_checklists, Project.find(pid)) },
           'negated filter must not return issues from projects without checklist permission'
  end

  def test_filter_count_has_no_duplicates
    User.current = User.find_by(login: 'fcl_q_me')
    q = IssueQuery.new(name: '_', project: Project.find(1))
    q.add_filter('friendly_checklist', '=', %w[any open])
    assert_equal q.issues.size, q.issue_count
  end

  def test_column_html_and_no_n_plus_one
    30.times do |i|
      issue = Issue.generate!(project_id: 1, subject: "fcl n+1 #{i}")
      issue.friendly_checklist_items.create!(subject: 'x', position: 1)
    end
    log_user('fcl_q_me', 'fcl12345')
    get '/projects/ecookbook/issues', params: { set_filter: 1, c: %w[subject friendly_checklist], f: [''], sort: 'id' }
    assert_response :success
    assert_select 'td.friendly_checklist', text: /1\/2/
    params = ->(n) { { set_filter: 1, c: %w[subject friendly_checklist], f: [''], per_page: n, sort: 'id' } }
    with_settings(per_page_options: '5,25') do
      get '/projects/ecookbook/issues', params: params.call(5)
      get '/projects/ecookbook/issues', params: params.call(25)
      n5 = count_queries { get '/projects/ecookbook/issues', params: params.call(5) }
      n25 = count_queries { get '/projects/ecookbook/issues', params: params.call(25) }
      assert_select 'tr.issue', 25
      assert n25 - n5 <= 2, "N+1 suspected: #{n5} vs #{n25}"
    end
  end

  def test_assignee_filter_with_group
    group = Group.generate!
    group.users << User.find(@me.id)
    Member.create!(principal: group, project: Project.find(1), roles: [Role.find_by(name: 'Manager') || Role.first])
    with_settings(issue_group_assignment: '1') do
      @i2.friendly_checklist_items.create!(subject: 'G', position: 2, assigned_to_id: group.id)
      assert_equal [1, 2], ids_for('friendly_checklist_assignee' => ['=', ['me']]).sort
      assert_equal [2], ids_for('friendly_checklist_assignee' => ['=', [group.id.to_s]])
    end
  end

  def test_other_project_without_permission_has_empty_cell
    issue = Issue.find(5)
    assert_not_equal 1, issue.project_id
    issue.friendly_checklist_items.create!(subject: 'Hidden', position: 1)
    log_user('fcl_q_me', 'fcl12345')
    get '/issues', params: { set_filter: 1, c: %w[subject friendly_checklist], f: [''], sort: 'id', per_page: 100 }
    assert_response :success
    assert_select 'tr#issue-1 td.friendly_checklist', text: /1\/2/
    assert_select 'tr#issue-5', 1
    assert_select 'tr#issue-5 td.friendly_checklist', text: ''
    get '/issues.csv', params: { set_filter: 1, c: %w[subject friendly_checklist], f: [''], sort: 'id' }
    row = CSV.parse(response.body, headers: true).detect { |r| r['#'] == '5' }
    assert_not_nil row
    assert_nil row['Checklist'].presence
    assert_includes response.body, '1/2'
  end

  def test_csv_export
    log_user('fcl_q_me', 'fcl12345')
    get '/projects/ecookbook/issues.csv', params: { set_filter: 1, c: %w[subject friendly_checklist], f: [''] }
    assert_response :success
    assert_includes response.body, '1/2'
  end

  def test_pdf_export
    log_user('fcl_q_me', 'fcl12345')
    get '/projects/ecookbook/issues.pdf', params: { set_filter: 1, c: %w[subject friendly_checklist], f: [''] }
    assert_response :success
    assert_equal 'application/pdf', response.media_type
  end

  def test_available_columns_has_single_progress_column
    User.current = User.find_by(login: 'fcl_q_me')
    q = IssueQuery.new(name: '_', project: Project.find(1))
    2.times { assert_equal 1, q.available_columns.count { |c| c.is_a?(FriendlyChecklists::ProgressColumn) } }
  end

  def test_progress_column_value_for_generic_callers
    User.current = User.find_by(login: 'fcl_q_me')
    column = FriendlyChecklists::ProgressColumn.new
    assert_equal '1/2', column.value(@i1).to_s
  end

  def test_blind_user_has_no_column_or_filter
    User.current = User.find_by(login: 'fcl_q_blind')
    q = IssueQuery.new(name: '_', project: Project.find(1))
    assert_nil q.available_columns.detect { |c| c.name == :friendly_checklist }
    assert_nil q.available_filters['friendly_checklist']
  end
end
