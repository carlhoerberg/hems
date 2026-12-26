require "net/http"
require "json"
require "uri"
require "time"

class Devices
  # Wallas 40 EA cabin diesel heater, through its 3008 control panel.
  #
  # The panel uploads to iotwallas.net every few minutes, and this reads the same
  # API the "Wallas Remote" link opens. The link carries the client token, so it
  # comes from WALLAS_LINK:
  #   https://iotwallas.net/api2/r.php?<base64 of client=...&params=...>
  #
  # Monitoring only. The panel can also be read and controlled over Bluetooth
  # with bin/wallas_agent, which is not in use for now, see the README.
  class Wallas
    # Measurements the panel uploads, each fetched separately
    TYPES = {
      heaterstate: :string,
      roomtemp: :float,
      watertemp: :float,
      burnertemp: :float,
      burnerfanrpm: :integer,
      power: :integer,
      supplyvolt: :float,
      targetroomtemp: :integer,
      targetwatertemp: :integer,
      runtime: :float,
      starts: :integer,
      errorcode: :integer,
    }.freeze

    def initialize(link)
      @uri = URI(link)
      @base = @uri.path.sub(%r{/[^/]*\z}, "")
      @http = Net::HTTP.new(@uri.host, @uri.port)
      @http.use_ssl = @uri.scheme == "https"
      @http.open_timeout = 5
      @http.read_timeout = 10
      @lock = Mutex.new
    end

    # Latest value of everything in TYPES, nil for those without recent data, and
    # updated_at, when the panel last uploaded. It goes quiet for minutes at a time.
    def measurements
      connect do
        updated_at = nil
        values = TYPES.to_h do |type, cast|
          value, date = latest(type)
          updated_at = Time.parse(date) if type == :roomtemp && date
          [type, convert(value, cast)]
        end
        values.merge(updated_at:)
      end
    end

    def room_temperature
      measurement(:roomtemp)
    end

    def coolant_temperature
      measurement(:watertemp)
    end

    private

    def measurement(type)
      connect { convert(latest(type).first, TYPES.fetch(type)) }
    end

    # One connection for all the requests in the block
    def connect
      @lock.synchronize { @http.start { yield } }
    end

    # Latest value and timestamp of one measurement, [value, date] or [nil, nil].
    # The panel can be quiet for a long time, so widen the window when the short
    # one comes back empty.
    def latest(type, ranges = ["1h", "24h"])
      ranges.each do |range|
        body = request(Net::HTTP::Post.new("#{@base}/ajax/ajax_dots_influxdb.php?type=#{type}&range=#{range}"))
        points = JSON.parse(body)
        point = points.reverse.find { _1["value"] }
        return [point["value"], point["date"]] if point
      end
      [nil, nil]
    rescue JSON::ParserError
      [nil, nil]
    end

    # The session comes from opening the remote link, renew it when it expires
    def request(req, retried = false)
      req["Cookie"] = session
      res = @http.request(req)
      if res.is_a?(Net::HTTPSuccess) && !res.body.to_s.empty?
        res.body
      elsif retried
        raise "Unexpected response from #{req.path}: #{res.code} #{res.body.to_s[0, 100]}"
      else
        @session = nil
        request(req, true)
      end
    end

    def session
      @session ||= begin
        res = @http.request(Net::HTTP::Get.new(@uri.request_uri))
        cookie = res.get_fields("set-cookie")&.find { _1.start_with?("PHPSESSID") }
        raise "No session cookie from #{@uri.path}: #{res.code}" unless cookie
        cookie.split(";").first
      end
    end

    def convert(value, cast)
      return nil if value.nil?
      case cast
      when :float then Float(value)
      when :integer then Integer(value, exception: false) || Float(value).round
      else value
      end
    end
  end
end
