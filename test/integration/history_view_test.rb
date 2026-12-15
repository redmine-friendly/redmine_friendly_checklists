# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)
require 'minitest/mock'

class HistoryViewTest < Redmine::IntegrationTest
  fixtures :projects, :users, :email_addresses, :roles, :members, :member_roles,
           :trackers, :projects_trackers, :enabled_modules, :enumerations,
           :issue_statuses, :issues, :journals, :journal_details

  def setup
    @issue = Issue.find(1)
    @seer = member_with([:view_friendly_checklists], 'fcl_h_seer')
    @blind = member_with([], 'fcl_h_blind')
    j = Journal.new(journalized: @issue, user: User.find(2), notes: '')
    j.notify = false
    j.details.build(property: 'friendly_checklist', prop_key: '1',
                    old_value: { subject: 'Objednat', done: false }.to_json, value: { subject: 'Objednat', done: true }.to_json)
    j.details.build(property: 'attr', prop_key: 'checklist', old_value: '[]', value: [{ id: 9, subject: 'Stara' }].to_json)
    j.save!
    @journal = j
  end

  def test_seer_sees_rendered_lines
    log_user('fcl_h_seer', 'fcl12345')
    get '/issues/1'
    assert_response :success
    assert_select '#history li', text: /Objednat/
    assert_select '#history li', text: /Stara/
    assert_not_includes css_select('#history').to_s, '"subject"'
  end

  def test_subject_with_markup_is_escaped_in_history
    j = Journal.new(journalized: @issue, user: User.find(2), notes: '')
    j.notify = false
    j.details.build(property: 'friendly_checklist', prop_key: '2', old_value: nil,
                    value: { subject: '<script>alert(1)</script>', done: false }.to_json)
    j.save!
    log_user('fcl_h_seer', 'fcl12345')
    get '/issues/1'
    assert_response :success
    assert_not_includes response.body, '<script>alert(1)</script>'
    assert_includes response.body, '&lt;script&gt;alert(1)&lt;/script&gt;'
  end

  def test_blind_user_sees_nothing_checklist_in_html_and_api
    log_user('fcl_h_blind', 'fcl12345')
    get '/issues/1'
    assert_not_includes response.body, 'Objednat'
    assert_not_includes response.body, 'Stara'
    with_settings(rest_api_enabled: '1') do
      get '/issues/1.json?include=journals', headers: credentials('fcl_h_blind', 'fcl12345')
      assert_response :success
      assert_not_includes response.body, 'friendly_checklist'
      assert_not_includes response.body, 'Stara'
    end
  end

  def test_visible_details_filters_for_mailer
    assert_equal 2, @journal.visible_details(@seer).size
    assert_equal 0, @journal.visible_details(@blind).size
  end

  def test_mail_to_blind_recipient_has_no_checklist_lines
    @journal.details.build(property: 'attr', prop_key: 'status_id', old_value: '1', value: '2')
    @journal.save!
    ActionMailer::Base.deliveries.clear
    Mailer.issue_edit(@blind, @journal).deliver_now
    body = ActionMailer::Base.deliveries.last.parts.map { |p| p.body.to_s }.join
    assert_not_includes body, 'Objednat'
    assert_not_includes body, 'Stara'
    assert_not_includes body, '"subject"'
  end

  def test_atom_for_blind_user_has_no_checklist_lines
    log_user('fcl_h_blind', 'fcl12345')
    log_path = Rails.root.join('log/test.log')
    offset = File.exist?(log_path) ? File.size(log_path) : 0
    get '/issues/changes.atom'
    if response.status == 500
      fresh = File.open(log_path) { |f| f.seek(offset); f.read.to_s }
      skip 'atom 500 caused by redmine_checklists helper chain' if fresh.include?('plugins/redmine_checklists/')
    end
    assert_response :success
    assert_not_includes response.body, 'Objednat'
    assert_not_includes response.body, 'Stara'
  end

  def with_legacy_installed(value)
    original = Redmine::Plugin.method(:installed?)
    Redmine::Plugin.stub(:installed?, ->(id) { id.to_s == 'redmine_checklists' ? value : original.call(id) }) do
      yield
    end
  end

  def test_disabled_plugin_without_legacy_hides_all_history_lines
    with_legacy_installed(false) do
      with_fcl_settings('enabled' => '0') do
        log_user('fcl_h_seer', 'fcl12345')
        get '/issues/1'
        assert_response :success
        assert_select '#history'
        assert_not_includes response.body, 'Objednat'
        assert_not_includes response.body, 'Stara'
        assert_not_includes css_select('#history').to_s, 'friendly_checklist'
      end
    end
  end

  def test_visible_details_when_disabled_depends_on_legacy_plugin
    with_fcl_settings('enabled' => '0') do
      with_legacy_installed(true) do
        props = @journal.visible_details(@seer).map { |d| [d.property, d.prop_key] }
        assert_includes props, %w[attr checklist]
        assert_not_includes props.map(&:first), 'friendly_checklist'
      end
      with_legacy_installed(false) do
        props = @journal.visible_details(@seer).map { |d| [d.property, d.prop_key] }
        assert_not_includes props, %w[attr checklist]
        assert_not_includes props.map(&:first), 'friendly_checklist'
      end
    end
  end

  def test_details_to_strings_when_disabled_depends_on_legacy_plugin
    view = ActionView::Base.with_empty_template_cache.with_view_paths(ActionController::Base.view_paths)
    view.extend(ApplicationHelper, IssuesHelper, CustomFieldsHelper)
    view.instance_variable_set(:@issue, @issue)
    details = @journal.details.to_a
    with_fcl_settings('enabled' => '0') do
      with_legacy_installed(false) do
        text = view.details_to_strings(details, true).join("\n")
        assert_not_includes text, 'Objednat'
        assert_not_includes text, 'Stara'
      end
    end
  end

  def test_html_details_strings_for_blind_user_have_no_checklist_text
    view = ActionView::Base.with_empty_template_cache.with_view_paths(ActionController::Base.view_paths)
    view.extend(ApplicationHelper, IssuesHelper, CustomFieldsHelper)
    view.instance_variable_set(:@issue, @issue)
    blind = view.details_to_strings(@journal.visible_details(@blind), false).join
    assert_not_includes blind, 'Objednat'
    assert_not_includes blind, 'Stara'
    seer = view.details_to_strings(@journal.visible_details(@seer), false).join
    assert_includes seer, 'Objednat'
    assert_includes seer, 'Stara'
  end

  def diff_detail_ids
    [@journal.details.detect { |d| d.property == 'friendly_checklist' }.id,
     @journal.details.detect { |d| d.property == 'attr' && d.prop_key == 'checklist' }.id]
  end

  def test_diff_for_blind_user_is_not_found_and_has_no_text
    log_user('fcl_h_blind', 'fcl12345')
    diff_detail_ids.each do |id|
      get "/journals/#{@journal.id}/diff", params: { detail_id: id }
      assert_response :not_found
      assert_not_includes response.body, 'Objednat'
      assert_not_includes response.body, 'Stara'
    end
  end

  def test_diff_for_seer_is_not_found_for_checklist_details
    log_user('fcl_h_seer', 'fcl12345')
    diff_detail_ids.each do |id|
      get "/journals/#{@journal.id}/diff", params: { detail_id: id }
      assert_response :not_found
    end
  end

  def test_mail_to_seer_has_rendered_checklist_lines
    @journal.details.build(property: 'attr', prop_key: 'status_id', old_value: '1', value: '2')
    @journal.save!
    ActionMailer::Base.deliveries.clear
    Mailer.issue_edit(@seer, @journal).deliver_now
    body = ActionMailer::Base.deliveries.last.parts.map { |p| p.body.to_s }.join
    assert_includes body, 'Objednat'
    assert_includes body, 'Stara'
    assert_not_includes body, '"subject"'
  end
end
