# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class SnapshotTest < ActiveSupport::TestCase
  S = FriendlyChecklists::Snapshot

  def snap(attrs = {})
    { 'subject' => 'A', 'section' => false, 'done' => false, 'assigned_to_id' => nil, 'due_date' => nil }.merge(attrs)
  end

  def kinds(list)
    list.map(&:kind)
  end

  def test_of_item
    item = FriendlyChecklistItem.new(subject: 'X', is_done: true, assigned_to_id: 5, due_date: Date.new(2026, 10, 1))
    assert_equal({ 'subject' => 'X', 'section' => false, 'done' => true, 'assigned_to_id' => 5, 'due_date' => '2026-10-01' }, S.of(item))
  end

  def test_dump_load_roundtrip_and_invalid
    assert_equal snap, S.load(S.dump(snap))
    assert_nil S.dump(nil)
    assert_nil S.load(nil)
    assert_nil S.load('')
    assert_nil S.load('{not json')
    assert_nil S.load('[1,2]')
  end

  def test_added_and_deleted
    assert_equal [:added], kinds(S.changes(nil, snap))
    assert_equal [:section_added], kinds(S.changes(nil, snap('section' => true)))
    assert_equal [:deleted], kinds(S.changes(snap, nil))
    assert_equal [:section_deleted], kinds(S.changes(snap('section' => true), nil))
  end

  def test_field_changes
    assert_equal [:done], kinds(S.changes(snap, snap('done' => true)))
    assert_equal [:undone], kinds(S.changes(snap('done' => true), snap))
    ren = S.changes(snap, snap('subject' => 'B'))
    assert_equal [:renamed], kinds(ren)
    assert_equal %w[A B], [ren.first.from, ren.first.to]
    assert_equal [:assigned], kinds(S.changes(snap, snap('assigned_to_id' => 3)))
    assert_equal [:unassigned], kinds(S.changes(snap('assigned_to_id' => 3), snap))
    assert_equal [:due], kinds(S.changes(snap, snap('due_date' => '2026-10-01')))
    assert_equal [:due_cleared], kinds(S.changes(snap('due_date' => '2026-10-01'), snap))
    assert_equal [], S.changes(snap, snap)
  end

  def test_change_uses_after_subject_and_key
    c = S.changes(snap, snap('done' => true), key: '7').first
    assert_equal 'A', c.subject
    assert_equal '7', c.key
  end

  def test_legacy_changes
    old = [{ 'id' => 19, 'is_done' => false, 'subject' => 'saddasd', 'position' => 0, 'is_section' => false, 'assigned_to_id' => nil, 'due_date' => nil }].to_json
    new = [{ 'id' => '19', 'is_done' => true, 'subject' => 'saddasd', 'position' => 3, 'is_section' => false, 'assigned_to_id' => 1, 'due_date' => '2026-09-20' },
           { 'id' => 20, 'is_done' => false, 'subject' => 'test', 'is_section' => false }].to_json
    list = S.legacy_changes(old, new)
    assert_equal %i[done assigned due added], kinds(list)
    assert_equal '19', list.first.key
    assert_equal '20', list.last.key
  end

  def test_legacy_blank_old_and_removed_item
    assert_equal [:added], kinds(S.legacy_changes('[]', [{ 'id' => 1, 'subject' => 'x' }].to_json))
    assert_equal [:added], kinds(S.legacy_changes(nil, [{ 'id' => 1, 'subject' => 'x' }].to_json))
    assert_equal [:deleted], kinds(S.legacy_changes([{ 'id' => 1, 'subject' => 'x' }].to_json, '[]'))
  end

  def test_legacy_boolean_normalization
    old = [{ 'id' => 1, 'subject' => 'x', 'is_done' => 'false' }].to_json
    new = [{ 'id' => 1, 'subject' => 'x', 'is_done' => '1' }].to_json
    assert_equal [:done], kinds(S.legacy_changes(old, new))
  end

  def test_legacy_invalid_returns_nil
    assert_nil S.legacy_changes('[{"id":1,', '[]')
    assert_nil S.legacy_changes('{"a":1}', '[]')
  end
end
