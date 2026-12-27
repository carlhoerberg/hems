class HTTPServer
  class MCZControl
    def initialize(mcz)
      @mcz = mcz
    end

    @@view = ERB.new(File.read(File.join(__dir__, "..", "..", "views", "mcz_control.erb")))

    def do_GET(req, res)
      case req.path
      when "/mcz/room_temperature"
        res.content_type = "text/plain"
        res.body = @mcz.room_temperature.to_s
      else
        res.content_type = "text/html"
        res.body = @@view.result_with_hash({ m: @mcz.measurements, on: @mcz.on? })
      end
    end

    def do_POST(req, res)
      form = URI.decode_www_form(req.body).to_h
      case form["action"]
      when "on"
        # Turning on starts the ignition, so only with the confirmation ticked
        @mcz.power = true if form["confirm"]
      when "off" then @mcz.power = false
      end
      if (temperature = form["target_room_temperature"])
        @mcz.target_room_temperature = temperature.to_f
      end
      if (level = form["power_level"])
        @mcz.power_level = level.to_i
      end
      res.status = 303
      res["location"] = req.path
    end
  end
end
