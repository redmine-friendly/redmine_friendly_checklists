# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class AssetsTest < ActiveSupport::TestCase
  ROOT = File.expand_path('../..', __dir__)

  { 'assets/javascripts/friendly_checklists.js' => 20_000,
    'assets/stylesheets/friendly_checklists.css' => 12_000 }.each do |path, limit|
    define_method("test_#{File.basename(path).tr('.', '_')}_is_ascii_and_lean") do
      body = File.read(File.join(ROOT, path))
      assert body.ascii_only?, "#{path} must be ASCII only"
      assert body.bytesize < limit, "#{path} too big: #{body.bytesize}"
      assert_no_match %r{^\s*//}, body, "#{path} must not contain line comments"
      assert_no_match %r{/\*}, body, "#{path} must not contain block comments"
    end
  end

  def test_js_contract
    js = File.read(File.join(ROOT, 'assets/javascripts/friendly_checklists.js'))
    %w[FriendlyChecklistsConfig X-CSRF-Token data-fcl-block fcl-check fcl-add fcl-assign fcl-due fcl-delete
       sortable localStorage initEditor parseLines fcl-due-edit clear_date
       fcl-add-section fcl-add--section fcl-add-row sectionSubject aria-pressed relatedTarget isComposing
       lock_version done_ratio data.progress].each { |token| assert_includes js, token }
    assert_no_match %r{['"]/issues}, js, 'URLs must come from data attributes'
  end

  def test_css_styles_add_section_button
    css = File.read(File.join(ROOT, 'assets/stylesheets/friendly_checklists.css'))
    assert_match(/^\.fcl-add-row \{[^}]*display: flex/, css)
    assert_match(/^\.fcl-add-section\[aria-pressed="true"\]/, css)
    assert_match(/^\.fcl-add-section:focus-visible/, css)
    assert_match(/^\.fcl-add--section \{/, css)
  end

  def test_css_declares_light_color_scheme
    css = File.read(File.join(ROOT, 'assets/stylesheets/friendly_checklists.css'))
    assert_match(/^\.fcl \{[^}]*color-scheme: light/, css)
    assert_match(/^\.fcl-date-input \{[^}]*color-scheme: light/, css)
  end

  def test_css_uses_theme_tokens_with_fallbacks
    css = File.read(File.join(ROOT, 'assets/stylesheets/friendly_checklists.css'))
    assert_match(/var\(--rf-accent,\s*#/, css)
    assert_match(/var\(--rf-border,\s*#/, css)
  end

  def test_node_syntax_check
    skip 'node not available' unless system('which node > /dev/null 2>&1')
    result = `node --check #{File.join(ROOT, 'assets/javascripts/friendly_checklists.js')} 2>&1`
    assert $?.success?, "node --check failed: #{result}"
  end
end
