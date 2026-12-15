# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class TextParserTest < ActiveSupport::TestCase
  P = FriendlyChecklists::TextParser

  def test_single_line
    assert_equal [{ subject: 'Koupit', is_section: false }], P.parse('  Koupit ')
  end

  def test_multi_line_skips_blank_and_detects_sections
    text = "# Priprava\r\n\n- Objednat HW\n  * Nainstalovat OS \n\n##  Predani\n[ ] Predat"
    assert_equal [
      { subject: 'Priprava', is_section: true },
      { subject: 'Objednat HW', is_section: false },
      { subject: 'Nainstalovat OS', is_section: false },
      { subject: 'Predani', is_section: true },
      { subject: 'Predat', is_section: false }
    ], P.parse(text)
  end

  def test_lone_hash_is_skipped
    assert_equal [], P.parse("#\n   \n")
  end

  def test_hash_without_space_is_item
    assert_equal [{ subject: '#1234 x', is_section: false }], P.parse('#1234 x')
    assert_equal [{ subject: '#Nadpis', is_section: false }], P.parse('#Nadpis')
  end

  def test_hash_space_is_section
    assert_equal [{ subject: 'Sekce', is_section: true }], P.parse('# Sekce')
  end

  def test_escaped_item_lines_keep_subject
    assert_equal [{ subject: '#1 a', is_section: false }, { subject: '- b', is_section: false },
                  { subject: '[ ] c', is_section: false }], P.parse("- #1 a\n- - b\n[ ] [ ] c")
  end

  def test_markdown_task_markers_are_removed
    text = "- [ ] a\n* [x] b\n- [X] c\n- [] d\n-  [ ]  e\n[x] f\n- [abc] g"
    assert_equal %w[a b c d e f] + ['[abc] g'], P.parse(text).map { |i| i[:subject] }
  end

  def test_lone_cr_splits_lines
    assert_equal %w[a b c d], P.parse("a\rb\r\nc\n\rd").map { |i| i[:subject] }
  end

  def test_nbsp_is_plain_space
    text = "\u00A0 Koupit\u00A0chleba \u00A0\n\u00A0\n\u202F#\u00A0Sekce\u2007a\n-\u00A0[\u00A0]\u00A0x"
    assert_equal [{ subject: 'Koupit chleba', is_section: false }, { subject: 'Sekce a', is_section: true },
                  { subject: 'x', is_section: false }], P.parse(text)
  end

  def test_form_line_round_trips_tricky_subjects
    subjects = ['#1 a', '# not section', '- b', '* c', '[ ] d', '[x] e', '[] f', '[abc] g', '- [ ] h', "-\u00A0i", 'plain']
    lines = subjects.map { |s| FriendlyChecklists::FormItems.line_for(FriendlyChecklistItem.new(subject: s)) }
    assert_equal subjects.map { |s| s.tr("\u00A0", ' ') }, P.parse(lines.join("\n")).map { |i| i[:subject] }
  end

  def test_unicode_whitespace_is_plain_space
    spaces = ["\uFEFF", "\u1680", "\u2000", "\u200A", "\u2028", "\u2029", "\u205F", "\u3000", "\f", "\v", "\t", "\0"]
    spaces.each do |sp|
      assert_equal [{ subject: 'Sekce', is_section: true }], P.parse("#{sp}##{sp}Sekce#{sp}"), sp.inspect
      assert_equal [{ subject: 'a b', is_section: false }], P.parse("-#{sp}[x]#{sp}a#{sp}b"), sp.inspect
    end
  end

  def test_form_line_round_trips_subjects_with_leading_wide_space
    ["\u00A0", "\uFEFF", "\u3000", ' '].each do |sp|
      ['# Heading', '- b', '* c', '[ ] d', '[x] e', '#1 f'].each do |subject|
        item = FriendlyChecklistItem.new(subject: "#{sp}#{subject}")
        parsed = P.parse(FriendlyChecklists::FormItems.line_for(item))
        assert_equal [{ subject: subject, is_section: false }], parsed, "#{sp.inspect} #{subject}"
      end
    end
  end

  def test_non_utf8_input_does_not_raise
    assert_equal [{ subject: "\uFFFD x", is_section: false }], P.parse("\xFF x".dup.force_encoding(Encoding::UTF_8))
    assert_equal 1, P.parse("\xA0 y".b).size
  end

  def test_nil
    assert_equal [], P.parse(nil)
  end
end
