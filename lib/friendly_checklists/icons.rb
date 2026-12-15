# frozen_string_literal: true

module FriendlyChecklists
  module Icons
    PATHS = {
      assign: 'M12 12a4 4 0 1 0 0-8 4 4 0 0 0 0 8zM4 21a8 8 0 0 1 16 0',
      due: 'M3 5h18v16H3zM3 9h18M8 3v4M16 3v4',
      delete: 'M6 6l12 12M18 6 6 18'
    }.freeze

    HANDLE = '<svg class="fcl-icon" width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" fill="currentColor" stroke="none">' \
             '<circle cx="9" cy="6" r="1.5"/><circle cx="15" cy="6" r="1.5"/><circle cx="9" cy="12" r="1.5"/>' \
             '<circle cx="15" cy="12" r="1.5"/><circle cx="9" cy="18" r="1.5"/><circle cx="15" cy="18" r="1.5"/></svg>'

    module_function

    def svg(name)
      return HANDLE.html_safe if name.to_sym == :handle

      path = PATHS.fetch(name.to_sym)
      ('<svg class="fcl-icon" width="16" height="16" viewBox="0 0 24 24" aria-hidden="true" fill="none" stroke="currentColor" ' \
       "stroke-width=\"1.8\" stroke-linecap=\"round\" stroke-linejoin=\"round\"><path d=\"#{path}\"/></svg>").html_safe
    end
  end
end
