# frozen_string_literal: true

module FriendlyChecklists
  module IssueCopyPatch
    def copy_from(arg, options = {})
      super
      FriendlyChecklists::Copier.build(self, @copied_from, User.current)
      self
    end
  end
end
