# frozen_string_literal: true

require 'securerandom'

module Icalendar

  class Component
    include HasProperties
    include HasComponents

    attr_reader :name
    attr_reader :ical_name
    attr_accessor :parent

    def self.parse(source)
      _parse source
    rescue ArgumentError
      source.rewind if source.respond_to?(:rewind)
      _parse Parser.clean_bad_wrapping(source)
    end

    def initialize(name, ical_name = nil)
      @name = name
      @ical_name = ical_name || "V#{name.upcase}"
      super()
    end

    def new_uid
      SecureRandom.uuid
    end

    def to_ical
      buffer = String.new
      name = ical_name.to_s
      buffer << 'BEGIN:' << name << "\r\n"
      append_ical_properties(buffer)
      append_ical_components(buffer)
      buffer << 'END:' << name << "\r\n"
      buffer
    end

    private

    def append_ical_properties(buffer)
      self.class.renderable_properties.each do |metadata|
        value = __send__(metadata.reader)
        next if value.nil?
        if metadata.multi
          next if value.empty?
          value.each do |part|
            append_ical_line(buffer, metadata.wire_name, part.to_ical(metadata.default_type))
          end
        else
          append_ical_line(buffer, metadata.wire_name, value.to_ical(metadata.default_type))
        end
      end

      return if custom_properties.empty?
      custom_properties.each do |prop, values|
        next if values.nil? || values.empty?

        wire_name = ical_prop_name(prop)
        default_type = self.class.default_property_types[prop]
        values.each do |custom_value|
          append_ical_line(buffer, wire_name, custom_value.to_ical(default_type))
        end
      end
    end

    def append_ical_line(buffer, wire_name, value_ical)
      if wire_name.bytesize + value_ical.bytesize <= Icalendar::MAX_LINE_LENGTH
        buffer << wire_name << value_ical << "\r\n"
      else
        buffer << ical_fold(wire_name + value_ical) << "\r\n"
      end
    end

    def ical_prop_name(prop_name)
      prop_name.delete_prefix('ip_').tr('_', '-').upcase
    end

    ICAL_FOLD_LONG_LINE_SCAN_REGEX = /\P{M}\p{M}*/u.freeze

    def ical_fold(long_line, indent = "\x20")
      # rfc2445 says:
      # Lines of text SHOULD NOT be longer than 75 octets, excluding the line
      # break. Long content lines SHOULD be split into a multiple line
      # representations using a line "folding" technique. That is, a long
      # line can be split between any two characters by inserting a CRLF
      # immediately followed by a single linear white space character (i.e.,
      # SPACE, US-ASCII decimal 32 or HTAB, US-ASCII decimal 9). Any sequence
      # of CRLF followed immediately by a single linear white space character
      # is ignored (i.e., removed) when processing the content type.
      #
      # Note the usage of "octets" and "characters": a line should not be longer
      # than 75 octets, but you need to split between characters, not bytes.
      # This is challenging with Unicode composing accents, for example.

      return long_line if long_line.bytesize <= Icalendar::MAX_LINE_LENGTH

      if long_line.ascii_only?
        return fold_ascii(long_line, indent)
      end

      # The original scan skips leading marks and raises on invalid UTF-8.
      if long_line.encoding == Encoding::UTF_8 && long_line.valid_encoding? && !long_line.match?(/\A\p{M}/u)
        result = fold_utf8(long_line, indent)
        return result if result
      end

      max_line_length = Icalendar::MAX_LINE_LENGTH
      indent_bytesize = indent.bytesize
      size = long_line.bytesize
      continuation_length = max_line_length - indent_bytesize
      continuation_length = 1 if continuation_length < 1
      folded = String.new(
        capacity: size + ((size / continuation_length) + 1) * (2 + indent_bytesize),
        encoding: long_line.encoding
      )
      bytes = 0
      long_line.scan(ICAL_FOLD_LONG_LINE_SCAN_REGEX) do |c|
        c_bytesize = c.bytesize
        bytes += c_bytesize
        if bytes > max_line_length
          folded << "\r\n" << indent
          bytes = indent_bytesize + c_bytesize
        end
        folded << c
      end

      folded
    end

    def fold_utf8(line, indent)
      size = line.bytesize
      limit = Icalendar::MAX_LINE_LENGTH
      continuation = limit - indent.bytesize
      return if continuation <= 0

      folded = String.new(
        capacity: size + (size / continuation + 1) * (2 + indent.bytesize),
        encoding: line.encoding
      )
      offset = 0
      while limit < size
        # Skip UTF-8 continuation bytes. If the next character is a mark,
        # move its base to the next line too, just as the scan does.
        loop do
          limit -= 1 while (line.getbyte(limit) & 0xc0) == 0x80
          return if limit == offset # Let the scan handle an oversized group.
          break unless line.byteindex(/\G\p{M}/u, limit)
          limit -= 1
        end
        folded << line.byteslice(offset, limit - offset) << "\r\n" << indent
        offset = limit
        limit += continuation
      end
      folded << line.byteslice(offset, size - offset)
    end

    def fold_ascii(long_line, indent)
      max_line_length = Icalendar::MAX_LINE_LENGTH
      continuation_length = max_line_length - indent.bytesize
      continuation_length = 1 if continuation_length < 1
      size = long_line.bytesize
      folded = String.new(capacity: size + ((size / continuation_length) + 1) * (2 + indent.bytesize))

      folded << long_line.byteslice(0, max_line_length)
      offset = max_line_length
      while offset < size
        folded << "\r\n" << indent
        folded << long_line.byteslice(offset, continuation_length)
        offset += continuation_length
      end
      folded
    end

    def append_ical_components(buffer)
      self.class.components.each do |component_name|
        send(component_name).each do |component|
          buffer << component.to_ical
        end
      end

      return if custom_components.empty?
      custom_components.each_value do |components|
        components.each do |component|
          buffer << component.to_ical
        end
      end
    end

    class << self
      private def _parse(source)
        parser = Parser.new(source)
        parser.component_class = self
        parser.parse
      end
    end
  end

end
