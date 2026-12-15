# frozen_string_literal: true

module FriendlyChecklists
  module TextParser
    MARKER = /\A(?:[-*]\s+\[[ xX]?\]\s*|[-*]\s+|\[[ xX]?\]\s*)/
    SECTION = /\A#+\s+(?=\S)/
    LINE_BREAK = /\r\n|\r|\n/
    WIDE_SPACE = /[\0\t\v\f\u00A0\u1680\u2000-\u200A\u2028\u2029\u202F\u205F\u3000\uFEFF]/

    module_function

    def parse(text)
      utf8(text).split(LINE_BREAK).filter_map do |line|
        line = clean(line)
        next if line.empty? || line.match?(/\A#+\z/)

        if line.match?(SECTION)
          { subject: line.sub(SECTION, '').strip, is_section: true }
        else
          subject = line.sub(MARKER, '').strip
          next if subject.empty?

          { subject: subject, is_section: false }
        end
      end
    end

    def clean(text)
      utf8(text).gsub(LINE_BREAK, ' ').gsub(WIDE_SPACE, ' ').strip
    end

    def utf8(text)
      s = text.to_s
      s = s.dup.force_encoding(Encoding::UTF_8) unless s.encoding == Encoding::UTF_8
      s.scrub
    end
  end
end
