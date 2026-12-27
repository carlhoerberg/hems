require "net/http"
require "json"

class Devices
  # MCZ pellet stoves, through the cloud behind the Maestro+ app.
  #
  # Monitoring only. The API is not documented by MCZ, the endpoints are the ones
  # the MIT licensed iobroker.mcz-maestro uses.
  class MCZ
    HOST = "s.maestro.mcz.it"
    # Identifies the MCZ brand to the platform, the same for every account
    TENANT_ID = "7c201fd8-42bd-4333-914d-0f5822070757"

    Stove = Data.define(:name, :status, :state) do
      # The value of the first of the fields that the stove reports
      def field(*names)
        [status, state].each do |fields|
          names.each { |n| return fields[n] unless fields[n].nil? }
        end
        nil
      end

      def phase
        field("fase_op", "state")
      end

      # Only as good as the last upload when false
      def connected?
        status["IsConnected"] != false && state["IsConnected"] != false
      end
    end

    def initialize(user, password, http: nil)
      @user = user
      @password = password
      @http = http || Net::HTTP.new(HOST, 443).tap { |h| h.use_ssl = true }
      @http.open_timeout = 5
      @http.read_timeout = 10
      @lock = Mutex.new
    end

    # Every stove on the account, with all the fields it reports
    def stoves
      @lock.synchronize do
        @http.start do
          nodes.map do |node|
            path = "/mcz/v1.0/Appliance/#{node.fetch("Id")}"
            Stove.new(name: node["Name"], status: call(:get, "#{path}/Status"), state: call(:get, "#{path}/State"))
          end
        end
      end
    end

    private

    # The stoves of the account rarely change, so only listed once
    def nodes
      @nodes ||= call(:post, "/hlapi/v1.0/Nav/FirstVisibleObjectsPaginated", {})
        .filter_map { _1["Node"] }
        .select { _1["UniqueCode"] }
    end

    # Logs in again when the token has expired
    def call(method, path, body = nil)
      fresh = @token.nil?
      @token ||= login
      res = request(method, path, body, "auth-token" => @token)
      if !fresh && (res.code == "401" || res.code == "403")
        @token = login
        res = request(method, path, body, "auth-token" => @token)
      end
      parse(path, res)
    end

    def login
      @token = nil
      path = "/hlapi/v1.0/Authorization/Login"
      res = request(:post, path, { username: @user, password: @password })
      parse(path, res)["Token"] || raise("MCZ login: no token in the response")
    end

    def request(method, path, body, headers = {})
      headers = { "Content-Type" => "application/json", "tenantid" => TENANT_ID }.merge(headers)
      case method
      when :get then @http.get(path, headers)
      when :post then @http.post(path, JSON.generate(body), headers)
      end
    end

    def parse(path, res)
      raise "MCZ #{path}: #{res.code} #{res.body.to_s[0, 100]}" unless res.is_a?(Net::HTTPSuccess)
      JSON.parse(res.body)
    end
  end
end
