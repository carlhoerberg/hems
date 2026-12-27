class HTTPServer
  # Status page with everything the stoves report, monitoring only
  class MCZStatus
    def initialize(mcz)
      @mcz = mcz
    end

    @@view = ERB.new(File.read(File.join(__dir__, "..", "..", "views", "mcz_status.erb")))

    def do_GET(_req, res)
      if @mcz
        res.content_type = "text/html"
        res.body = @@view.result_with_hash({ stoves: @mcz.stoves })
      else
        res.status = 503
        res.content_type = "text/plain"
        res.body = "MCZ_USER and MCZ_PASSWORD are not set\n"
      end
    end

    def do_POST(_req, res)
      res.status = 405
      res.content_type = "text/plain"
      res.body = "Method Not Allowed\n"
    end
  end
end
