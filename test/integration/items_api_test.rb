# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class ItemsApiTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  def setup
    @issue = Issue.find(1)
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_i_editor')
    @viewer = member_with([:view_friendly_checklists], 'fcl_i_viewer')
    log_user('fcl_i_editor', 'fcl12345')
  end

  def json
    JSON.parse(response.body)
  end

  def base
    "/issues/#{@issue.id}/checklist_items"
  end

  def create_items(text)
    post base, params: { text: text }, as: :json
  end

  def test_create_from_multiline_text_returns_block
    create_items("# Priprava\nObjednat HW\nNainstalovat")
    assert_response :success
    assert json['ok']
    assert_includes json['html'], 'Objednat HW'
    assert_equal [true, false, false], @issue.friendly_checklist_items.map(&:is_section)
  end

  def test_create_heading_with_hash_reference_is_one_section
    create_items('# #1234 oprava')
    assert_response :success
    assert_equal [['#1234 oprava', true]], @issue.friendly_checklist_items.map { |i| [i.subject, i.is_section] }
  end

  def test_create_blank_is_422
    create_items("  \n ")
    assert_response 422
    assert_equal false, json['ok']
  end

  def test_create_over_limit_is_422
    create_items(Array.new(101) { |i| "x#{i}" }.join("\n"))
    assert_response 422
    assert_equal [I18n.t(:fcl_error_too_many_at_once, count: 100)], json['errors']
  end

  def test_create_over_issue_limit_is_localized
    FriendlyChecklistItem.insert_all(Array.new(500) { |i| { issue_id: @issue.id, subject: "y#{i}", position: i + 1, created_at: Time.current, updated_at: Time.current } })
    create_items('over')
    assert_response 422
    assert_equal [I18n.t(:fcl_error_too_many, count: 500)], json['errors']
  end

  def test_success_responses_include_fresh_lock_version
    create_items('A')
    assert_response :success
    assert_equal @issue.reload.lock_version, json['lock_version']
    a = @issue.friendly_checklist_items.first
    before = @issue.lock_version
    post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    assert_response :success
    assert_operator json['lock_version'], :>, before
    assert_equal @issue.reload.lock_version, json['lock_version']
    patch "#{base}/#{a.id}", params: { item: { subject: 'A2' } }, as: :json
    assert_equal @issue.reload.lock_version, json['lock_version']
    post "#{base}/reorder", params: { ids: [a.id] }, as: :json
    assert_equal @issue.reload.lock_version, json['lock_version']
    delete "#{base}/#{a.id}", as: :json
    assert_equal @issue.reload.lock_version, json['lock_version']
  end

  def test_success_responses_include_done_ratio_and_progress
    @issue.update_columns(done_ratio: 70)
    with_fcl_settings('auto_done_ratio' => '1') do
      create_items("A\nB")
      assert_response :success
      assert_equal 0, json['done_ratio']
      a = @issue.friendly_checklist_items.first
      post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
      assert_response :success
      assert_equal 50, @issue.reload.done_ratio
      assert_equal 50, json['done_ratio']
      assert_includes json['progress'], 'progress-50'
      assert_includes json['progress'], '50%'
    end
  end

  def test_done_ratio_only_sent_when_the_request_changed_it
    create_items("A\nB")
    a, b = @issue.friendly_checklist_items.to_a
    with_fcl_settings('auto_done_ratio' => '0') do
      post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    end
    assert_response :success
    assert_not json.key?('done_ratio'), 'option off'
    assert_not json.key?('progress')
    with_fcl_settings('auto_done_ratio' => '1') do
      post "#{base}/#{b.id}/toggle", params: { done: '1' }, as: :json
      assert_equal 100, json['done_ratio']
      assert json['progress'].present?
      patch "#{base}/#{a.id}", params: { item: { subject: 'A2' } }, as: :json
      assert_response :success
      assert_not json.key?('done_ratio'), 'rename'
      post "#{base}/reorder", params: { ids: [b.id, a.id] }, as: :json
      assert_response :success
      assert_not json.key?('done_ratio'), 'reorder'
      assert_not json.key?('progress')
    end
  end

  def test_edit_form_submitted_with_refreshed_done_ratio_keeps_auto_ratio
    with_fcl_settings('auto_done_ratio' => '1') do
      create_items("A\nB\nC")
      a = @issue.friendly_checklist_items.first
      post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
      assert_equal 30, json['done_ratio'], 'ratio must be on the percent step grid'
      patch "/issues/#{@issue.id}", params: { issue: { notes: 'po odskrtnuti', lock_version: json['lock_version'], done_ratio: json['done_ratio'] } }
      assert_response :redirect
      assert_equal 30, @issue.reload.done_ratio
    end
  end

  def test_edit_form_submitted_with_refreshed_lock_version_has_no_conflict
    create_items('A')
    a = @issue.friendly_checklist_items.first
    stale = @issue.reload.lock_version
    post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    fresh = json['lock_version']
    patch "/issues/#{@issue.id}", params: { issue: { subject: 'se starou verzi', lock_version: stale } }
    assert_response :success
    assert_select '.conflict'
    assert_not_equal 'se starou verzi', @issue.reload.subject
    patch "/issues/#{@issue.id}", params: { issue: { subject: 'po odskrtnuti', lock_version: fresh } }
    assert_response :redirect
    assert_equal 'po odskrtnuti', @issue.reload.subject
  end

  def test_toggle_update_destroy_reorder
    create_items("A\nB")
    a, b = @issue.friendly_checklist_items.to_a
    post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    assert_response :success
    assert a.reload.is_done
    patch "#{base}/#{b.id}", params: { item: { subject: 'B2', due_date: '2026-10-01' } }, as: :json
    assert_response :success
    assert_equal 'B2', b.reload.subject
    post "#{base}/reorder", params: { ids: [b.id, a.id] }, as: :json
    assert_response :success
    assert_equal [b.id, a.id], @issue.friendly_checklist_items.reload.map(&:id)
    delete "#{base}/#{a.id}", as: :json
    assert_response :success
    assert_equal [b.id], @issue.friendly_checklist_items.reload.map(&:id)
  end

  def test_empty_due_date_clears_the_date
    create_items('A')
    a, = @issue.friendly_checklist_items.to_a
    patch "#{base}/#{a.id}", params: { item: { due_date: '2026-10-01' } }, as: :json
    assert_equal Date.new(2026, 10, 1), a.reload.due_date
    patch "#{base}/#{a.id}", params: { item: { due_date: '' } }, as: :json
    assert_response :success
    assert_nil a.reload.due_date
  end

  def test_bad_date_and_bad_reorder_are_422
    create_items("A\nB")
    a, = @issue.friendly_checklist_items.to_a
    patch "#{base}/#{a.id}", params: { item: { due_date: 'banana' } }, as: :json
    assert_response 422
    post "#{base}/reorder", params: { ids: [a.id, a.id] }, as: :json
    assert_response 422
  end

  def test_malformed_params_are_422
    create_items('A')
    a = @issue.friendly_checklist_items.first
    patch "#{base}/#{a.id}", params: { item: 'x' }, as: :json
    assert_response 422
    patch "#{base}/#{a.id}", params: {}, as: :json
    assert_response 422
    post "#{base}/#{a.id}/toggle", params: { done: 'yes' }, as: :json
    assert_response 422
    post "#{base}/reorder", params: { ids: 'abc' }, as: :json
    assert_response 422
    post "#{base}/reorder", params: { ids: { a: 1 } }, as: :json
    assert_response 422
    assert_not a.reload.is_done
    before = FriendlyChecklistItem.count
    post base, params: { text: %w[a b] }, as: :json
    assert_response 422
    post base, params: { text: { a: 'b' } }, as: :json
    assert_response 422
    assert_equal before, FriendlyChecklistItem.count
  end

  def test_item_from_other_issue_is_404_with_block
    other = Issue.find(2).friendly_checklist_items.create!(subject: 'cizi', position: 1)
    post "#{base}/#{other.id}/toggle", params: { done: '1' }, as: :json
    assert_response 404
    assert json['html'].present?
    assert_not_includes json['html'], 'cizi'
    assert_includes json['html'], "/issues/#{@issue.id}/"
    assert_not_includes json['html'], "/issues/#{other.issue_id}/"
    assert_not other.reload.is_done
  end

  def test_invisible_issue_is_empty_404
    post '/issues/4/checklist_items', params: { text: 'x' }, as: :json
    assert_response 404
    assert response.body.blank?
  end

  def test_viewer_cannot_write_403
    create_items('A')
    a = @issue.friendly_checklist_items.first
    reset!
    log_user('fcl_i_viewer', 'fcl12345')
    post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    assert_response 403
    assert_equal false, json['ok']
    assert json['html'].present?
    post base, params: { text: 'x' }, as: :json
    assert_response 403
  end

  def test_visible_issue_without_view_permission_is_empty_404
    create_items('A')
    a = @issue.friendly_checklist_items.first
    member_with([], 'fcl_i_blind')
    reset!
    log_user('fcl_i_blind', 'fcl12345')
    post base, params: { text: 'x' }, as: :json
    assert_response 404
    assert response.body.blank?
    post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
    assert_response 404
    assert response.body.blank?
  end

  def test_disabled_switch_404
    with_fcl_settings('enabled' => '0') do
      create_items('A')
      assert_response 404
      assert response.body.blank?
    end
  end

  def test_retry_of_same_target_state_writes_one_history_row
    create_items('A')
    a = @issue.friendly_checklist_items.first
    2.times do
      post "#{base}/#{a.id}/toggle", params: { done: '1' }, as: :json
      assert_response :success
    end
    assert a.reload.is_done
    assert_equal 2, JournalDetail.where(property: 'friendly_checklist', prop_key: a.id.to_s).count, 'added + one done row'
  end

  def cs(key, **args)
    I18n.t(key, locale: :cs, **args)
  end

  def test_error_keys_exist_in_both_locales
    %i[fcl_error_no_items fcl_error_section_tick fcl_error_invalid_date fcl_error_invalid_order
       fcl_error_reorder_stale fcl_error_bad_request fcl_error_not_string fcl_error_not_object
       fcl_error_not_boolean fcl_error_not_integer].each do |key|
      en = I18n.t(key, locale: :en, name: 'x')
      assert_not_includes en, 'Translation missing', key
      assert_not_includes cs(key, name: 'x'), 'Translation missing', key
      assert_not_equal en, cs(key, name: 'x'), key
    end
  end

  def test_errors_are_localized_in_user_language
    @editor.update!(language: 'cs')
    create_items("  \n ")
    assert_equal [cs(:fcl_error_no_items)], json['errors']
    post base, params: { text: 5 }, as: :json
    assert_equal [cs(:fcl_error_not_string, name: 'text')], json['errors']
    section, item = FriendlyChecklists.add_items!(issue: @issue, user: @editor,
                                                  items: [{ subject: 'S', is_section: true }, { subject: 'I' }])
    post "#{base}/#{section.id}/toggle", params: { done: '1' }, as: :json
    assert_response 422
    assert_equal [cs(:fcl_error_section_tick)], json['errors']
    post "#{base}/#{item.id}/toggle", params: { done: 'x' }, as: :json
    assert_equal [cs(:fcl_error_bad_request)], json['errors']
    patch "#{base}/#{item.id}", params: { item: { due_date: 'zitra' } }, as: :json
    assert_response 422
    assert_equal [cs(:fcl_error_invalid_date)], json['errors']
    patch "#{base}/#{item.id}", params: { item: 'x' }, as: :json
    assert_equal [cs(:fcl_error_not_object, name: 'item')], json['errors']
    post "#{base}/reorder", params: { ids: [item.id] }, as: :json
    assert_response 422
    assert_equal [cs(:fcl_error_reorder_stale)], json['errors']
    post "#{base}/reorder", params: { ids: 'x' }, as: :json
    assert_equal [cs(:fcl_error_invalid_order)], json['errors']
  end

  def test_assigning_from_popover_mails_the_assignee
    assignee = member_with([:view_friendly_checklists], 'fcl_i_assignee')
    a = FriendlyChecklists.add_items!(issue: @issue, user: @editor, items: [{ subject: 'A' }]).first
    ActionMailer::Base.deliveries.clear
    with_settings(notified_events: ['issue_updated']) do
      patch "#{base}/#{a.id}", params: { item: { assigned_to_id: assignee.id } }, as: :json
    end
    assert_response :success
    assert_equal [[assignee.mail]], ActionMailer::Base.deliveries.map(&:to)
    assert_includes ActionMailer::Base.deliveries.last.subject, "##{@issue.id}"
  end
end
