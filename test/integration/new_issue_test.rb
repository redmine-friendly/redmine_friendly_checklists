# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class NewIssueTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :watchers, :journals, :journal_details

  def setup
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_n_editor')
    member_with([:view_friendly_checklists], 'fcl_n_viewer')
  end

  def issue_params(extra = {})
    { issue: { tracker_id: 1, subject: 'Novy ukol', priority_id: 5, status_id: 1 } }.merge(extra)
  end

  def test_form_shows_editor_for_editor
    log_user('fcl_n_editor', 'fcl12345')
    get '/projects/ecookbook/issues/new'
    assert_select '.fcl-editor textarea[name=?]', 'friendly_checklist[text]'
  end

  def test_form_hides_editor_for_viewer
    log_user('fcl_n_viewer', 'fcl12345')
    get '/projects/ecookbook/issues/new'
    assert_select '.fcl-editor', 0
  end

  def test_form_shows_add_section_button_in_editor
    log_user('fcl_n_editor', 'fcl12345')
    get '/projects/ecookbook/issues/new'
    assert_select '.fcl-editor .fcl-add-row' do
      assert_select 'textarea.fcl-editor-add', 1
      assert_select 'button.fcl-add-section[type=button][aria-pressed=false][data-placeholder]', 1
    end
  end

  def test_create_with_heading_serialized_by_button
    log_user('fcl_n_editor', 'fcl12345')
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: "# #1234 oprava\n# - s pomlckou\nPolozka" })
    issue = Issue.order(:id).last
    assert_equal [['#1234 oprava', true], ['- s pomlckou', true], ['Polozka', false]],
                 issue.friendly_checklist_items.map { |i| [i.subject, i.is_section] }
  end

  def test_create_with_items_in_same_transaction_and_no_journal
    log_user('fcl_n_editor', 'fcl12345')
    assert_difference 'Issue.count', 1 do
      assert_no_difference 'Journal.count' do
        post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: "# Priprava\nObjednat\nInstalovat" })
      end
    end
    issue = Issue.order(:id).last
    assert_equal %w[Priprava Objednat Instalovat], issue.friendly_checklist_items.map(&:subject)
    assert_equal [1, 2, 3], issue.friendly_checklist_items.map(&:position)
    assert_equal [@editor.id], issue.friendly_checklist_items.map(&:author_id).uniq
  end

  def test_validation_error_keeps_items_in_form
    log_user('fcl_n_editor', 'fcl12345')
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: "Objednat\nInstalovat" }).deep_merge(issue: { subject: '' })
    assert_response :success
    assert_select '.fcl-editor textarea', text: /Objednat\s+Instalovat/
  end

  def test_copy_get_then_post_does_not_duplicate
    source = Issue.find(1)
    source.friendly_checklist_items.create!(subject: 'A', position: 1)
    source.friendly_checklist_items.create!(subject: 'B', position: 2)
    log_user('fcl_n_editor', 'fcl12345')
    get '/projects/ecookbook/issues/1/copy'
    assert_select '.fcl-editor textarea', text: /A\s+B/
    post '/projects/ecookbook/issues', params: issue_params(copy_from: 1, friendly_checklist: { text: "A\nB" })
    issue = Issue.order(:id).last
    assert_equal %w[A B], issue.friendly_checklist_items.map(&:subject)
  end

  def test_copy_round_trip_keeps_marker_like_subjects
    source = Issue.find(1)
    ['#1 a', '- b', '[ ] c', '# not section', 'plain'].each_with_index do |s, i|
      source.friendly_checklist_items.create!(subject: s, position: i + 1)
    end
    source.friendly_checklist_items.create!(subject: 'Sekce', position: 6, is_section: true)
    log_user('fcl_n_editor', 'fcl12345')
    get '/projects/ecookbook/issues/1/copy'
    text = css_select('.fcl-editor textarea').first.text
    post '/projects/ecookbook/issues', params: issue_params(copy_from: 1, friendly_checklist: { text: text })
    issue = Issue.order(:id).last
    assert_equal ['#1 a', '- b', '[ ] c', '# not section', 'plain', 'Sekce'], issue.friendly_checklist_items.map(&:subject)
    assert_equal [false, false, false, false, false, true], issue.friendly_checklist_items.map(&:is_section)
  end

  def test_form_hides_editor_without_view_permission
    member_with([:edit_friendly_checklists], 'fcl_n_editonly')
    log_user('fcl_n_editonly', 'fcl12345')
    get '/projects/ecookbook/issues/new'
    assert_select '.fcl-editor', 0
  end

  def test_copy_by_user_without_edit_on_target_drops_items
    source = Issue.find(1)
    source.friendly_checklist_items.create!(subject: 'A', position: 1)
    member_with(%i[view_friendly_checklists], 'fcl_n_copier')
    log_user('fcl_n_copier', 'fcl12345')
    post '/projects/ecookbook/issues', params: issue_params(copy_from: 1)
    assert_empty Issue.order(:id).last.friendly_checklist_items.to_a
  end

  def test_more_than_500_items_is_form_error_not_truncation
    log_user('fcl_n_editor', 'fcl12345')
    text = Array.new(501) { |i| "x#{i}" }.join("\n")
    assert_no_difference 'Issue.count' do
      post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: text })
    end
    assert_select '#errorExplanation', text: /500/
    assert_select '.fcl-editor textarea', text: /x500/
  end

  def test_edit_form_has_no_editor
    log_user('fcl_n_editor', 'fcl12345')
    get '/issues/1'
    assert_select '#update .fcl-editor', 0
  end

  def test_non_hash_param_does_not_500
    log_user('fcl_n_editor', 'fcl12345')
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: 'x')
    assert_response :redirect
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: %w[a b])
    assert_response :redirect
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: %w[a] })
    assert_response :redirect
    get '/projects/ecookbook/issues/new', params: { friendly_checklist: 'x' }
    assert_response :success
  end

  def test_submitted_text_is_escaped
    log_user('fcl_n_editor', 'fcl12345')
    post '/projects/ecookbook/issues', params: issue_params(friendly_checklist: { text: '</textarea><script>x</script>' }).deep_merge(issue: { subject: '' })
    assert_response :success
    assert_select '.fcl-editor script', text: 'x', count: 0
    assert_includes response.body, '&lt;/textarea&gt;&lt;script&gt;x&lt;/script&gt;'
  end

  def test_issue_edit_page_has_no_editor
    log_user('fcl_n_editor', 'fcl12345')
    get '/issues/1/edit'
    assert_select '.fcl-editor', 0
  end
end
