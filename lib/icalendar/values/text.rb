# frozen_string_literal: true

module Icalendar
  module Values
    class Text < Value
      UNESCAPE_GSUB_REGEX = /\\[\\,;nN]/.freeze
      UNESCAPES = {
        '\\\\' => '\\',
        '\\,' => ',',
        '\\;' => ';',
        '\\n' => "\n",
        '\\N' => "\n"
      }.freeze

      def initialize(value, params = ::Icalendar::Value::EMPTY_HASH, context = ::Icalendar::Value::EMPTY_HASH)
        # One left-to-right pass keeps unescape the exact inverse of value_ical; \n and \N are newline.
        value = value.gsub(UNESCAPE_GSUB_REGEX, UNESCAPES)
        super value, params, context
      end

      VALUE_ICAL_ESCAPE_REGEX = /[\\;,\n]|\r\n/.freeze
      VALUE_ICAL_ESCAPES = {
        "\\" => "\\\\",
        ";" => "\\;",
        "," => "\\,",
        "\n" => "\\n",
        "\r\n" => "\\n"
      }.freeze

      def value_ical
        value.gsub(VALUE_ICAL_ESCAPE_REGEX, VALUE_ICAL_ESCAPES)
      end
    end
  end
end
