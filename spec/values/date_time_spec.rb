require 'spec_helper'

describe Icalendar::Values::DateTime do

  subject { described_class.new value, params }
  let(:value) { '20140209T194355Z' }
  let(:params) { {} }

  # not sure how to automatically test both sides of this.
  # For now - relying on commenting out dev dependency in gemspec
  # AND uninstalling gem manually
  if defined? ActiveSupport

    context 'with ActiveSupport' do
      it 'renders a UTC timestamp with fractional seconds using the original precision' do
        stamp = described_class.new(Time.utc(2024, 2, 29, 23, 59, 59, 999_999), 'tzid' => 'UTC')
        expect(stamp.send(:utc_format_value)).to equal stamp.value.time
        expect(stamp.value_ical).to eq '20240229T235959Z'
      end

      it 'keeps the adapter conversion for a Julian leap day' do
        stamp = described_class.new(::DateTime.new(1500, 2, 29), 'tzid' => 'UTC')
        expect(stamp.value_ical).to eq stamp.value.strftime(described_class::UTC_FORMAT)
      end

      it 'does not expose a custom formatter on the wrapped DateTime' do
        date = ::DateTime.new(2024, 2, 29)
        def date.strftime(format)
          'custom'
        end
        stamp = described_class.new(date, 'tzid' => 'UTC')
        expect(stamp.value_ical).to eq '20240229T000000Z'
      end

      it 'honours a formatter overridden on the UTC adapter after rendering' do
        expect(subject.value_ical).to eq value
        subject.value.define_singleton_method(:strftime) { |format| "custom #{format}" }
        expect(subject.value_ical).to eq "custom #{described_class::UTC_FORMAT}"
      end

      it 'uses the current delegate when the original UTC adapter has been replaced' do
        expect(subject.value_ical).to eq value
        subject.__setobj__(::DateTime.new(2024, 2, 29, 1, 2, 3))
        expect(subject.value_ical).to eq '20240229T010203Z'
      end

      it 'parses a string to an ActiveSupport::TimeWithZone instance' do
        expect(subject.value).to be_a_kind_of ActiveSupport::TimeWithZone
        expect(subject.value_ical).to eq value
      end

      context 'tzid in IANA format' do
        let(:value) { '20140209T160652' }
        let(:params) { {'tzid' => 'America/Denver'} }

        it 'parses the value as local time' do
          expect(subject.value.hour).to eq 16
          expect(subject.value.utc_offset).to eq -25200
          expect(subject.value.utc.hour).to eq 23
        end
      end

      context 'tzid with partial match' do
        let(:value) { '20230901T230404' }
        let(:params) { { 'tzid' => 'Singapore Time' } }

        it 'parses the value as local time' do
          expect(subject.value.hour).to eq 23
          expect(subject.value.utc_offset).to eq 28_800
          expect(subject.value.utc.hour).to eq 15
          expect(subject.value.utc.minute).to eq 04
        end

        it 'updates the tzid' do
          # use an array because that's how output from the parser will end up
          expect(subject.ical_params['tzid']).to eq ['Asia/Singapore']
        end
      end

      context 'tzid in windows format' do
        let(:value) { '20230901T230404' }
        let(:params) { { 'tzid' => 'India Standard Time' } }

        it 'parses the value as local time' do
          expect(subject.value.hour).to eq 23
          expect(subject.value.utc_offset).to eq 19_800
          expect(subject.value.utc.hour).to eq 17
          expect(subject.value.utc.minute).to eq 34
        end

        it 'updates the tzid' do
          # use an array because that's how output from the parser will end up
          expect(subject.ical_params['tzid']).to eq ['Asia/Kolkata']
        end
      end
    end
  else

    context 'without ActiveSupport' do
      it 'parses a string to a DateTime instance' do
        expect(subject.value).to be_a_kind_of ::DateTime
      end

      context 'local time' do
        let(:value) { '20140209T160652' }
        let(:params) { {'tzid' => 'America/Denver'} }

        it 'parses the value as local time' do
          expect(subject.value.hour).to eq 16
          # TODO better offset support without ActiveSupport
          #expect(subject.offset).to eq Rational(-7, 24)
        end
      end
    end
  end

  context 'with a bare logger that only has positional severity methods' do
    let(:logger_class) do
      Class.new do
        attr_reader :messages

        def initialize
          @messages = []
        end

        # Some logging libraries report the level as a Symbol rather than an Integer.
        def level
          :debug
        end

        %w[debug info warn error fatal].each do |severity|
          define_method(severity) { |message| @messages << message }
        end
      end
    end

    around do |example|
      original = Icalendar.logger
      Icalendar.logger = logger_class.new
      example.run
    ensure
      Icalendar.logger = original
    end

    it 'resolves a tzid without needing #debug? or a numeric #level, and still logs' do
      expect { described_class.new('20140209T160652', 'tzid' => 'America/Denver') }.not_to raise_error
      expect(Icalendar.logger.messages.grep(/parsing|Ignoring timezone/)).not_to be_empty
    end
  end

  context 'common tests' do
    it 'does not add any tzid parameter to output' do
      expect(subject.to_ical described_class).to eq ":#{value}"
    end

    context 'manually set UTC' do
      let(:value) { '20140209T194355' }
      let(:params) { {'TZID' => 'UTC'} }

      it 'does not add a tzid parameter, but does add a Z' do
        expect(subject.to_ical described_class).to eq ":#{value}Z"
      end
    end

    context 'local time' do
      let(:value) { '20140209T160652' }
      let(:params) { {'tzid' => 'America/Denver'} }

      it 'keeps value and tzid as localtime on output' do
        expect(subject.to_ical described_class).to eq ";TZID=America/Denver:#{value}"
      end
    end

    context 'floating local time' do
      let(:value) { '20140209T162845' }

      it 'keeps the value as a DateTime' do
        expect(subject.value).to be_a_kind_of ::DateTime
      end

      it 'does not append a Z on output' do
        expect(subject.to_ical described_class).to eq ":#{value}"
      end
    end

    context 'unparseable time' do
      let(:value) { 'unparseable_time' }

      it 'raises an error including the unparseable time' do
        expect { subject }.to raise_error(ArgumentError, %r{Failed to parse \"#{value}\"})
      end
    end

    context 'byte-parser boundaries and invalid inputs' do
      it 'parses valid leap day UTC datetimes' do
        dt = described_class.new '20240229T235959Z'
        expect(dt.value).to eq ::DateTime.new(2024, 2, 29, 23, 59, 59)
        expect(dt.tz_utc).to be true
      end

      it 'raises FormatError on invalid calendar or clock fields' do
        %w[20230229T120000 20240101T250000 20240101T126000 20240101T120061 2024010aT120000].each do |bad|
          expect { described_class.new(bad) }.to raise_error(Icalendar::Values::DateTime::FormatError)
        end
      end

      it 'accepts 24:00:00 and RFC 5545 leap seconds (:60) identically to strptime' do
        %w[20240101T240000 20240101T120060 20161231T235960Z].each do |valid|
          dt = described_class.new valid
          expect(dt.value).to eq ::DateTime.strptime(valid, '%Y%m%dT%H%M%S')
        end
      end

      it 'accepts frozen params like Value::EMPTY_HASH without raising FrozenError' do
        dt = described_class.new('20240101T120000Z', Icalendar::Value::EMPTY_HASH)
        expect(dt.tz_utc).to be true
      end
    end
  end
end
