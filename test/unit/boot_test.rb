# frozen_string_literal: true

require File.expand_path('../../test_helper', __FILE__)

class BootTest < ActiveSupport::TestCase
  def test_eager_load_has_no_zeitwerk_errors
    assert_nothing_raised { Rails.autoloaders.main.eager_load_namespace(FriendlyChecklists) }
  end
end
