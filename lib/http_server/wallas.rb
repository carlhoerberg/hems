class HTTPServer
  class WallasControl
    def initialize(wallas)
      @wallas = wallas
    end

    @@view = ERB.new(File.read(File.join(__dir__, "..", "..", "views", "wallas_control.erb")))

    def do_GET(req, res)
      if @wallas.nil?
        res.status = 503
        res.content_type = "text/plain"
        res.body = "WALLAS_LINK is not set\n"
        return
      end
      case req.path
      when "/wallas/room_temperature"
        res.content_type = "text/plain"
        res.body = @wallas.room_temperature.to_s
      when "/wallas/coolant_temperature"
        res.content_type = "text/plain"
        res.body = @wallas.coolant_temperature.to_s
      else
        res.content_type = "text/html"
        res.body = @@view.result_with_hash({ m: @wallas.measurements })
      end
    end

    # The cloud is only used for monitoring
    def do_POST(_req, res)
      res.status = 405
      res.content_type = "text/plain"
      res.body = "Method Not Allowed\n"
    end
  end
end
