require "net/http"
require "json"
require "uri"

class Devices
  # MCZ pellet stove with a Maestro+ WiFi module (192.168.0.135).
  #
  # The module has no interface on the LAN: every TCP port is closed or
  # filtered, and its websocket on :81 only exists in its own setup access point
  # mode. So this goes through the same cloud API as the MyMCZ app, as reverse
  # engineered by https://github.com/Robbe-B/maestro_mcz
  class MCZ
    BASE_URL = URI("https://s.maestro.mcz.it")
    TENANT_ID = "7c201fd8-42bd-4333-914d-0f5822070757"
    CACHE_TTL = 30 # seconds, the cloud is minutes behind anyway

    # stato_stufa values that mean the stove is off, turning off or in alarm
    OFF_STATES = [-1, 0, 1, 40, 41, 51].freeze

    def initialize(username = ENV["MCZ_USER"], password = ENV["MCZ_PASSWORD"])
      @username = username
      @password = password
      @lock = Mutex.new
      @cache = {}
    end

    # Status and State merged, nil when the cloud is unreachable
    def measurements
      s = status || return
      (state || {}).merge(s)
    end

    def status
      cached(:status) { appliance("Status") }
    end

    def state
      cached(:state) { appliance("State") }
    end

    def connected?
      status&.dig("IsConnected") == true
    end

    def room_temperature
      state&.dig("temp_amb_install")
    end

    def on?
      stato = status&.dig("stato_stufa")
      stato.is_a?(Integer) && !OFF_STATES.include?(stato)
    end

    def power=(on)
      config_id, sensor = sensor_configuration("Spegnimento", %w[com_on_off m1_stato_stufa])
      if sensor["Type"] == "boolean"
        # A boolean command toggles the power, so only send it on a change
        return if on? == on
        activate(config_id, sensor, true)
      else
        activate(config_id, sensor, Integer(sensor["Mappings"].fetch(on ? "on" : "off")))
      end
    end

    def target_room_temperature=(celsius)
      config_id, sensor = sensor_configuration("Set_amb_temp", %w[set_amb1 m1_set_amb1])
      activate(config_id, sensor, clamp(sensor, celsius.to_f))
    end

    def power_level=(level)
      config_id, sensor = sensor_configuration("Set_pot", %w[set_pot_man m1_potenza_att])
      activate(config_id, sensor, clamp(sensor, level.to_i))
    end

    # Finds the configuration and the first matching sensor (M2 name before M1)
    # in the stove's model, as [ConfigurationId, sensor]
    def sensor_configuration(configuration_name, sensor_names, model = self.model)
      configuration = model.fetch("ModelConfigurations").find do |c|
        c["ConfigurationName"].to_s.strip.casecmp?(configuration_name)
      end
      raise "MCZ model has no #{configuration_name} configuration" unless configuration
      sensor_names.each do |name|
        sensor = configuration["Configurations"].find { |s| s["SensorName"].to_s.casecmp?(name) }
        return [configuration["ConfigurationId"], sensor] if sensor
      end
      raise "MCZ #{configuration_name} has none of #{sensor_names.join(", ")}"
    end

    def model
      @model ||= request(:get, "/hlapi/v1.0/Model/#{node.fetch("ModelId")}")
    end

    def node
      @node ||= begin
        stoves = request(:post, "/hlapi/v1.0/Nav/FirstVisibleObjectsPaginated", {})
        stoves.map { |s| s["Node"] }.find { |n| n && n["UniqueCode"] } ||
          raise("No stove linked to the MCZ account")
      end
    end

    private

    def appliance(kind)
      request(:post, "/mcz/v1.0/Program/Ping/#{node.fetch("Id")}")
      request(:get, "/mcz/v1.0/Appliance/#{node.fetch("Id")}/#{kind}")
    rescue StandardError => e
      puts "[WARN] MCZ #{kind}: #{e.message}"
      nil
    end

    def cached(key)
      @lock.synchronize do
        value, at = @cache[key]
        now = Process.clock_gettime(Process::CLOCK_MONOTONIC)
        return value if at && now - at < CACHE_TTL
        value = yield
        @cache[key] = [value, now] if value
        value
      end
    end

    def activate(configuration_id, sensor, value)
      request(:post, "/mcz/v1.0/Program/ActivateProgram/#{node.fetch("Id")}", {
        ModelId: node.fetch("ModelId"),
        ConfigurationId: configuration_id,
        SensorSetTypeId: node.fetch("SensorSetTypeId"),
        Commands: [{ SensorId: sensor.fetch("SensorId"), Value: value }],
      })
      @lock.synchronize { @cache.clear }
      true
    end

    def clamp(sensor, value)
      clamped = value.to_f
      clamped = [clamped, Float(sensor["Min"])].max if sensor["Min"]
      clamped = [clamped, Float(sensor["Max"])].min if sensor["Max"]
      value.is_a?(Integer) ? clamped.round : clamped
    end

    def request(method, path, body = nil, retried: false)
      http = Net::HTTP.new(BASE_URL.host, BASE_URL.port)
      http.use_ssl = true
      http.open_timeout = 5
      http.read_timeout = 10
      headers = { "content-type" => "application/json", "tenantid" => TENANT_ID, "auth-token" => token }
      res = method == :get ? http.get(path, headers) : http.post(path, JSON.generate(body), headers)
      case res
      when Net::HTTPSuccess
        res.body.to_s.empty? ? nil : JSON.parse(res.body)
      when Net::HTTPUnauthorized, Net::HTTPForbidden
        raise "MCZ #{path}: #{res.code}" if retried
        @token = nil
        request(method, path, body, retried: true)
      else
        raise "MCZ #{path}: #{res.code} #{res.body}"
      end
    end

    def token
      @token ||= begin
        raise "MCZ_USER and MCZ_PASSWORD not set" unless @username && @password
        http = Net::HTTP.new(BASE_URL.host, BASE_URL.port)
        http.use_ssl = true
        http.open_timeout = 5
        http.read_timeout = 10
        res = http.post("/hlapi/v1.0/Authorization/Login",
                        JSON.generate(username: @username, password: @password),
                        "content-type" => "application/json", "tenantid" => TENANT_ID)
        raise "MCZ login failed: #{res.code}" unless res.is_a?(Net::HTTPSuccess)
        JSON.parse(res.body).fetch("Token")
      end
    end
  end
end
