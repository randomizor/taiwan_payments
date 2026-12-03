# frozen_string_literal: true

module TaiwanPayments
  # Vendors send and expect wall-clock times in Taiwan time with no zone
  # marker. Taiwan has no daylight saving, so a fixed offset is exact and
  # avoids depending on the host's TZ database or ActiveSupport.
  module TaipeiTime
    OFFSET = "+08:00"
    # The separator before the time is optional because NewebPay's manual
    # documents its query PayTime with none ("2014-06-2516:43:49"); read
    # strictly, that would come out as midnight.
    PATTERN = %r{\A(\d{4})[/-](\d{1,2})[/-](\d{1,2})(?:[ T]?(\d{1,2}):(\d{2}):(\d{2}))?}

    module_function

    def format(time, pattern)
      time.getlocal(OFFSET).strftime(pattern)
    end

    # @param end_of_day [Boolean] date-only deadlines (e.g. ATM ExpireDate) run
    #   until 23:59:59 that day, so midnight would be a day early.
    # @return [Time, nil] nil for blank or unrecognised input; vendor callbacks
    #   legitimately leave dates empty and must not blow up while parsing.
    def parse(string, end_of_day: false)
      match = PATTERN.match(string.to_s.strip)
      return nil unless match

      year, month, day, hour, minute, second = match.captures.map { |part| part&.to_i }
      hour, minute, second = end_of_day ? [23, 59, 59] : [0, 0, 0] if hour.nil?
      Time.new(year, month, day, hour, minute, second, OFFSET)
    rescue ArgumentError
      nil
    end

    # @param value [Time, Date, String] anything identifying a calendar day
    # @return [String] "yyyy-MM-dd" in Taiwan time
    def date(value)
      case value
      when Time then format(value, "%Y-%m-%d")
      when String then (parsed = parse(value)) ? format(parsed, "%Y-%m-%d") : value
      else value.strftime("%Y-%m-%d")
      end
    end
  end
end
