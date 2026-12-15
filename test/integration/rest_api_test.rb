# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class RestApiTest < Redmine::ApiTest::Base
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details, :watchers

  ITEM_KEYS = %w[id issue_id subject is_done is_section position assigned_to_id due_date
                 done_by_id done_at created_at updated_at].freeze

  def setup
    super
    @issue = Issue.find(1)
    @editor = member_with(FriendlyChecklistsTestHelper::ALL_PERMS, 'fcl_r_editor')
    @viewer = member_with([:view_friendly_checklists], 'fcl_r_viewer')
  end

  def json
    JSON.parse(response.body)
  end

  def key_for(user)
    { 'X-Redmine-API-Key' => user.api_key }
  end

  def list_url(issue = @issue)
    "/issues/#{issue.id}/checklists.json"
  end

  def item_url(item)
    "/checklists/#{item.id}.json"
  end

  def seed(*subjects, issue: @issue)
    FriendlyChecklists.add_items!(issue: issue, user: @editor, items: subjects.map { |s| { subject: s } })
  end

  def api_create(body = {}, user: @editor, issue: @issue, **fields)
    body = body.merge(fields)
    post list_url(issue), params: body.to_json,
                          headers: key_for(user).merge('CONTENT_TYPE' => 'application/json')
  end

  def api_update(item, body = {}, user: @editor, **fields)
    body = body.merge(fields)
    put item_url(item), params: body.to_json,
                        headers: key_for(user).merge('CONTENT_TYPE' => 'application/json')
  end

  def history_rows(item_id)
    JournalDetail.where(property: 'friendly_checklist', prop_key: item_id.to_s).count
  end

  def test_list_is_ordered_and_has_all_fields
    a, b = seed('A', 'B')
    FriendlyChecklists.reorder!(@issue, @editor, [b.id, a.id])
    get list_url, headers: key_for(@editor)
    assert_response :success
    items = json['checklists']
    assert_equal [b.id, a.id], items.map { |i| i['id'] }
    assert_equal ITEM_KEYS.sort, items.first.keys.sort
    assert_equal [1, 2], items.map { |i| i['position'] }
    assert_equal @issue.id, items.first['issue_id']
    assert_equal false, items.first['is_done']
    assert_nil items.first['done_at']
    assert Time.iso8601(items.first['created_at'])
  end

  def test_list_accepts_basic_auth
    seed('A')
    get list_url, headers: credentials('fcl_r_viewer', 'fcl12345')
    assert_response :success
    assert_equal ['A'], json['checklists'].map { |i| i['subject'] }
  end

  def test_create_returns_201_with_item
    api_create(checklist: { subject: 'Novy' })
    assert_response 201
    item = json['checklist']
    assert_equal ITEM_KEYS.sort, item.keys.sort
    assert_equal 'Novy', item['subject']
    assert_equal false, item['is_done']
    assert_equal 1, item['position']
    assert_equal FriendlyChecklistItem.last.id, item['id']
    assert_equal 1, history_rows(item['id'])
  end

  def test_create_honours_position_and_clamps
    a, b = seed('A', 'B')
    api_create(checklist: { subject: 'Z', position: 1 })
    assert_response 201
    z = json['checklist']
    assert_equal 1, z['position']
    assert_equal [z['id'], a.id, b.id], @issue.friendly_checklist_items.reload.map(&:id)
    api_create(checklist: { subject: 'END', position: 99 })
    assert_response 201
    assert_equal 4, json['checklist']['position']
    api_create(checklist: { subject: 'LOW', position: 0 })
    assert_equal 1, json['checklist']['position']
  end

  def test_create_with_is_done_ticks_by_same_user_in_one_journal
    journals_before = Journal.where(journalized: @issue).count
    api_create(checklist: { subject: 'Hotovo', is_done: true })
    assert_response 201
    item = json['checklist']
    assert_equal true, item['is_done']
    assert_equal @editor.id, item['done_by_id']
    assert Time.iso8601(item['done_at'])
    assert_equal 2, history_rows(item['id']), 'added + ticked'
    assert_equal journals_before + 1, Journal.where(journalized: @issue).count
  end

  def test_rest_create_and_update_recalculate_done_ratio
    with_fcl_settings('auto_done_ratio' => '1') do
      api_create(checklist: { subject: 'A' })
      assert_response 201
      a = FriendlyChecklistItem.find(json['checklist']['id'])
      api_create(checklist: { subject: 'B', is_done: true })
      assert_response 201
      assert_equal 50, @issue.reload.done_ratio
      api_update(a, checklist: { is_done: true })
      assert_response :success
      assert_equal 100, @issue.reload.done_ratio
      api_update(a, checklist: { is_done: false })
      assert_equal 50, @issue.reload.done_ratio
    end
  end

  def test_create_section
    api_create(checklist: { subject: 'Priprava', is_section: true })
    assert_response 201
    assert_equal true, json['checklist']['is_section']
    assert FriendlyChecklistItem.find(json['checklist']['id']).is_section
  end

  def test_create_section_done_is_422_and_rolls_back
    before = FriendlyChecklistItem.count
    api_create(checklist: { subject: 'S', is_section: true, is_done: true })
    assert_response 422
    assert_equal before, FriendlyChecklistItem.count
  end

  def test_create_invalid_shapes_are_422
    before = FriendlyChecklistItem.count
    api_create(checklist: 'x')
    assert_response 422
    assert json['errors'].present?
    api_create(subject: 'no wrapper')
    assert_response 422
    api_create(checklist: { subject: '  ' })
    assert_response 422
    assert json['errors'].present?
    api_create(checklist: { subject: %w[a b] })
    assert_response 422
    api_create(checklist: { subject: 'x', position: 'abc' })
    assert_response 422
    api_create(checklist: { subject: 'x', is_done: 'maybe' })
    assert_response 422
    assert_equal before, FriendlyChecklistItem.count
  end

  def test_create_over_issue_limit_is_422
    FriendlyChecklistItem.insert_all(Array.new(500) { |i| { issue_id: @issue.id, subject: "y#{i}", position: i + 1, created_at: Time.current, updated_at: Time.current } })
    api_create(checklist: { subject: 'over' })
    assert_response 422
    assert_equal [I18n.t(:fcl_error_too_many, count: 500)], json['errors']
  end

  def test_update_subject_is_done_position
    a, b, c = seed('A', 'B', 'C')
    api_update(a, checklist: { subject: 'A2' })
    assert_response 204
    assert response.body.blank?
    assert_equal 'A2', a.reload.subject
    api_update(a, checklist: { is_done: true })
    assert_response 204
    assert a.reload.is_done
    assert_equal @editor.id, a.done_by_id
    api_update(a, checklist: { is_done: '0' })
    assert_response 204
    assert_not a.reload.is_done
    api_update(c, checklist: { position: 1 })
    assert_response 204
    assert_equal [c.id, a.id, b.id], @issue.friendly_checklist_items.reload.map(&:id)
    api_update(c, checklist: { position: 50, unknown: 'ignored' })
    assert_response 204
    assert_equal [a.id, b.id, c.id], @issue.friendly_checklist_items.reload.map(&:id)
  end

  def test_update_same_state_is_noop_without_history
    a, = seed('A')
    api_update(a, checklist: { is_done: true })
    api_update(a, checklist: { is_done: true })
    assert_response 204
    assert_equal 2, history_rows(a.id), 'added + one done row'
  end

  def test_update_writes_history
    a, = seed('A')
    api_update(a, checklist: { subject: 'A2' })
    assert_equal 2, history_rows(a.id)
  end

  def test_update_invalid_shapes_are_422
    a, = seed('A')
    api_update(a, checklist: 'x')
    assert_response 422
    api_update(a, checklist: { subject: '' })
    assert_response 422
    api_update(a, checklist: { position: 'top' })
    assert_response 422
    api_update(a, checklist: { is_done: 'yes please' })
    assert_response 422
    assert_equal 'A', a.reload.subject
    assert_not a.is_done
  end

  def test_delete_is_204_and_writes_history
    a, b = seed('A', 'B')
    delete item_url(a), headers: key_for(@editor)
    assert_response 204
    assert_equal [b.id], @issue.friendly_checklist_items.reload.map(&:id)
    assert_equal 1, b.reload.position
    assert_equal 2, history_rows(a.id), 'added + deleted'
  end

  def test_missing_item_is_404
    put '/checklists/999999.json', params: { checklist: { subject: 'x' } }.to_json,
                                  headers: key_for(@editor).merge('CONTENT_TYPE' => 'application/json')
    assert_response 404
    delete '/checklists/999999.json', headers: key_for(@editor)
    assert_response 404
    get '/issues/999999/checklists.json', headers: key_for(@editor)
    assert_response 404
  end

  def test_viewer_can_list_but_not_write
    a, = seed('A')
    get list_url, headers: key_for(@viewer)
    assert_response :success
    api_create({ checklist: { subject: 'x' } }, user: @viewer)
    assert_response 403
    api_update(a, { checklist: { is_done: true } }, user: @viewer)
    assert_response 403
    api_update(a, { checklist: { subject: 'x' } }, user: @viewer)
    assert_response 403
    delete item_url(a), headers: key_for(@viewer)
    assert_response 403
    assert_equal 'A', a.reload.subject
    assert_not a.is_done
  end

  def test_assignee_without_done_permission_can_toggle_own_item
    a, = seed('A')
    a.update!(assigned_to_id: @viewer.id)
    api_update(a, { checklist: { is_done: true } }, user: @viewer)
    assert_response 204
    assert a.reload.is_done
  end

  def test_user_without_view_permission_gets_404
    a, = seed('A')
    blind = member_with([], 'fcl_r_blind')
    get list_url, headers: key_for(blind)
    assert_response 404
    api_create({ checklist: { subject: 'x' } }, user: blind)
    assert_response 404
    api_update(a, { checklist: { subject: 'x' } }, user: blind)
    assert_response 404
    delete item_url(a), headers: key_for(blind)
    assert_response 404
  end

  def test_item_from_invisible_issue_is_404
    hidden = Issue.find(4)
    other = hidden.friendly_checklist_items.create!(subject: 'cizi', position: 1)
    assert_not hidden.visible?(@editor)
    api_update(other, checklist: { subject: 'x' })
    assert_response 404
    delete item_url(other), headers: key_for(@editor)
    assert_response 404
    get list_url(hidden), headers: key_for(@editor)
    assert_response 404
    assert_equal 'cizi', other.reload.subject
  end

  def test_anonymous_without_key_is_401
    a, = seed('A')
    get list_url
    assert_response 401
    put item_url(a), params: { checklist: { subject: 'x' } }.to_json, headers: { 'CONTENT_TYPE' => 'application/json' }
    assert_response 401
    get list_url, headers: { 'X-Redmine-API-Key' => 'not-a-key' }
    assert_response 401
  end

  def test_disabled_plugin_is_404
    a, = seed('A')
    with_fcl_settings('enabled' => '0') do
      get list_url, headers: key_for(@editor)
      assert_response 404
      api_create(checklist: { subject: 'x' })
      assert_response 404
      delete item_url(a), headers: key_for(@editor)
      assert_response 404
    end
    assert FriendlyChecklistItem.exists?(a.id)
  end

  # Redmine standard: with the REST API switched off, require_login answers 403.
  def test_rest_api_disabled_is_refused
    with_settings(rest_api_enabled: '0') do
      get list_url, headers: key_for(@editor)
      assert_response 403
      assert response.body.blank?
    end
  end

  def test_non_json_format_is_not_served
    get "/issues/#{@issue.id}/checklists.xml", headers: key_for(@editor)
    assert_response 404
  end

  def test_malformed_json_body_is_400
    before = FriendlyChecklistItem.count
    post list_url, params: '{"checklist": {"subject": ', headers: key_for(@editor).merge('CONTENT_TYPE' => 'application/json')
    assert_response 400
    assert_equal before, FriendlyChecklistItem.count
  end

  def test_create_invalid_is_section_is_422
    before = FriendlyChecklistItem.count
    api_create(checklist: { subject: 'x', is_section: 'maybe' })
    assert_response 422
    assert json['errors'].present?
    api_create(checklist: { subject: 'x', is_section: false })
    assert_response 201
    assert_equal false, json['checklist']['is_section']
    assert_equal before + 1, FriendlyChecklistItem.count
  end

  def test_partly_failing_update_rolls_back
    section = FriendlyChecklists.add_items!(issue: @issue, user: @editor, items: [{ subject: 'S', is_section: true }]).first
    api_update(section, checklist: { subject: 'S2', is_done: true })
    assert_response 422
    assert_equal 'S', section.reload.subject
    assert_equal 1, history_rows(section.id), 'only the added row'
  end

  def test_patch_route_updates
    a, = seed('A')
    patch item_url(a), params: { checklist: { subject: 'A2' } }.to_json,
                       headers: key_for(@editor).merge('CONTENT_TYPE' => 'application/json')
    assert_response 204
    assert_equal 'A2', a.reload.subject
  end

  def test_toggle_only_user_cannot_reorder
    a, b = seed('A', 'B')
    ticker = member_with(%i[view_friendly_checklists done_friendly_checklists], 'fcl_r_ticker')
    api_update(b, { checklist: { is_done: true } }, user: ticker)
    assert_response 204
    api_update(b, { checklist: { position: 1 } }, user: ticker)
    assert_response 403
    assert_equal [a.id, b.id], @issue.friendly_checklist_items.reload.map(&:id)
  end

  def test_api_write_increases_lock_version
    a, = seed('A')
    before = @issue.reload.lock_version
    api_update(a, checklist: { is_done: true })
    assert_response 204
    assert_operator @issue.reload.lock_version, :>, before
    before = @issue.lock_version
    api_create(checklist: { subject: 'B' })
    assert_operator @issue.reload.lock_version, :>, before
  end

  # Mirrors the request/response shapes of the internal timelog tool.
  def test_timelog_tool_flow
    admin = User.find(1)
    headers = key_for(admin).merge('CONTENT_TYPE' => 'application/json', 'HTTP_ACCEPT' => 'application/json')
    created = [['Objednat', false], ['Hotova vec', true], ['Instalace', false]].each_with_index.map do |(subj, done), i|
      post list_url, params: { checklist: { subject: subj, is_done: done, position: i + 1 } }.to_json, headers: headers
      assert_response 201
      cl = json['checklist']
      assert cl['id']
      assert_equal done, cl['is_done']
      cl
    end
    get list_url, headers: headers
    assert_response :success
    items = json['checklists']
    assert_equal created.map { |c| c['id'] }, items.map { |i| i['id'] }
    assert_equal [false, true, false], items.map { |i| i['is_done'] }
    first = items.first
    put "/checklists/#{first['id']}.json", params: { checklist: { is_done: !first['is_done'] } }.to_json, headers: headers
    assert_response 204
    assert response.body.blank?
    assert FriendlyChecklistItem.find(first['id']).is_done
    delete "/checklists/#{first['id']}.json", headers: headers
    assert_response 204
    get list_url, headers: headers
    assert_equal created[1..].map { |c| c['id'] }, json['checklists'].map { |i| i['id'] }
  end

  def cs(key, **args)
    I18n.t(key, locale: :cs, **args)
  end

  def test_api_errors_are_localized_in_user_language
    @editor.update!(language: 'cs')
    api_create(checklist: 'x')
    assert_equal [cs(:fcl_error_not_object, name: 'checklist')], json['errors']
    api_create(checklist: { subject: %w[a b] })
    assert_equal [cs(:fcl_error_not_string, name: 'subject')], json['errors']
    api_create(checklist: { subject: 'x', position: 'abc' })
    assert_equal [cs(:fcl_error_not_integer, name: 'position')], json['errors']
    api_create(checklist: { subject: 'x', is_done: 'maybe' })
    assert_equal [cs(:fcl_error_not_boolean, name: 'is_done')], json['errors']
    api_create(checklist: { subject: 'S', is_section: true, is_done: true })
    assert_equal [cs(:fcl_error_section_tick)], json['errors']
    item = seed('a').first
    api_update(item, checklist: { is_done: 'maybe' })
    assert_response 422
    assert_equal [cs(:fcl_error_not_boolean, name: 'is_done')], json['errors']
  end

  def test_api_errors_default_to_english_without_language
    @editor.update!(language: '')
    with_settings default_language: 'en' do
      api_create(checklist: { subject: 'x', is_done: 'maybe' })
      assert_equal [I18n.t(:fcl_error_not_boolean, locale: :en, name: 'is_done')], json['errors']
    end
  end

  def test_create_done_without_done_permission_is_403_and_creates_nothing
    nodone = member_with(%i[view_friendly_checklists edit_friendly_checklists], 'fcl_r_nodone')
    items = FriendlyChecklistItem.count
    journals = Journal.count
    details = JournalDetail.count
    api_create({ checklist: { subject: 'Bez prava', is_done: true } }, user: nodone)
    assert_response 403
    assert_equal items, FriendlyChecklistItem.count
    assert_equal journals, Journal.count
    assert_equal details, JournalDetail.count
    assert_not FriendlyChecklistItem.exists?(subject: 'Bez prava')
    api_create({ checklist: { subject: 'Bez prava' } }, user: nodone)
    assert_response 201
    assert_equal false, json['checklist']['is_done']
    assert_equal items + 1, FriendlyChecklistItem.count
  end

  def test_issue_close_via_api_returns_422
    seed('A')
    allow_closing(@editor)
    with_fcl_settings('block_closing' => '1') do
      put "/issues/#{@issue.id}.json", params: { issue: { status_id: 5 } }.to_json,
                                        headers: key_for(@editor).merge('CONTENT_TYPE' => 'application/json')
    end
    assert_response 422
    assert_includes json['errors'], I18n.t(:fcl_error_close_open_items, count: 1)
    assert_not @issue.reload.closed?
  end
end
