# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class DetailRendererTest < ActionView::TestCase
  include ApplicationHelper
  include IssuesHelper
  include CustomFieldsHelper
  fixtures :users, :email_addresses, :projects, :issues, :trackers, :issue_statuses, :enumerations

  R = FriendlyChecklists::DetailRenderer

  def setup
    set_language_if_valid 'en'
    @issue = Issue.find(1)
  end

  def detail(old, new, property: 'friendly_checklist', key: '5')
    JournalDetail.new(property: property, prop_key: key, old_value: old, value: new)
  end

  def snap(attrs = {})
    { 'subject' => 'Buy <HW>', 'section' => false, 'done' => false, 'assigned_to_id' => nil, 'due_date' => nil }.merge(attrs).to_json
  end

  def test_checklist_detail_predicate
    assert R.checklist_detail?(detail(nil, snap))
    assert R.checklist_detail?(detail('[]', '[]', property: 'attr', key: 'checklist'))
    assert_not R.checklist_detail?(detail('1', '2', property: 'attr', key: 'status_id'))
  end

  def test_done_html_escapes_subject
    s = R.new(self, false).strings(detail(snap, snap('done' => true)))
    assert_equal 1, s.size
    assert_includes s.first, 'Checklist'
    assert_includes s.first, '&lt;HW&gt;'
    assert_not_includes s.first, '<HW>'
    assert s.first.html_safe?
  end

  def test_plain_text
    s = R.new(self, true).strings(detail(snap, snap('assigned_to_id' => 2)))
    assert_includes s.first, 'Buy <HW>'
    assert_includes s.first, User.find(2).name
    assert_not_includes s.first, '<i>'
  end

  def test_missing_principal_shows_id
    s = R.new(self, true).strings(detail(snap, snap('assigned_to_id' => 99_999)))
    assert_includes s.first, '#99999'
  end

  def test_legacy_multiple_sentences
    old = [{ id: 1, subject: 'a', is_done: false }, { id: 2, subject: 'b', is_done: false }].to_json
    new = [{ id: 1, subject: 'a', is_done: true }, { id: 2, subject: 'b', is_done: true }, { id: 3, subject: 'c' }].to_json
    s = R.new(self, true).strings(detail(old, new, property: 'attr', key: 'checklist'))
    assert_equal 3, s.size
  end

  def test_legacy_invalid_json_generic_sentence
    s = R.new(self, true).strings(detail('[{', '[]', property: 'attr', key: 'checklist'))
    assert_equal 1, s.size
    assert_includes s.first, 'Checklist'
  end

  def test_details_to_strings_mixes_core_and_checklist
    status = JournalDetail.new(property: 'attr', prop_key: 'status_id', old_value: '1', value: '2')
    s = details_to_strings([status, detail(snap, snap('done' => true))], true)
    assert_equal 2, s.size
  end

  def test_principal_name_with_markup_is_escaped
    user = User.find(2)
    User.where(id: user.id).update_all(firstname: '<b>x')
    s = R.new(self, false).strings(detail(snap, snap('assigned_to_id' => 2)))
    assert_not_includes s.first, '<b>x'
    assert_includes s.first, '&lt;b&gt;x'
  end

  def test_due_date_with_markup_falls_back_escaped
    s = R.new(self, false).strings(detail(snap, snap('due_date' => '<img src=x>')))
    assert_not_includes s.first, '<img'
    assert_includes s.first, '&lt;img src=x&gt;'
  end

  def test_new_format_both_invalid_gives_generic_sentence
    s = R.new(self, true).strings(detail('{', 'nope'))
    assert_equal ['Checklist: changed'], s
  end

  def test_legacy_pure_reorder_gives_no_lines
    a = { id: 1, subject: 'a' }.to_json
    b = { id: 2, subject: 'b' }.to_json
    s = R.new(self, true).strings(detail("[#{a},#{b}]", "[#{b},#{a}]", property: 'attr', key: 'checklist'))
    assert_equal [], s
  end
end
