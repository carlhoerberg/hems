class HTTPServer
  class GrundfosControl
    def initialize(grundfos)
      @grundfos = grundfos
    end

    @@view = ERB.new(File.read(File.join(__dir__, "..", "..", "views", "grundfos_control.erb")))

    def do_GET(req, res)
      res.content_type = "text/html"
      measurements = @grundfos.measurements
      res.body = @@view.result_with_hash({
        controlmode: @grundfos.controlmode,
        operationmode: @grundfos.operationmode,
        setpoint: measurements[:user_setpoint],
        head_setpoint: @grundfos.head_setpoint,
        head_range: @grundfos.head_range,
        feedback_max: @grundfos.feedback_max,
        feedback_unit: @grundfos.feedback_unit,
        feedback_sensor: @grundfos.feedback_sensor,
        process_feedback: @grundfos.process_feedback,
        max_flow_limit: @grundfos.max_flow_limit,
        max_flow_limit_requested: @grundfos.max_flow_limit_requested?,
        requested_max_flow_limit: @grundfos.requested_max_flow_limit,
        status: @grundfos.status,
        measurements:,
        counters: @grundfos.counters,
        alarm: @grundfos.alarm,
        alarm_name: @grundfos.alarm_name,
        warning: @grundfos.warning,
        warning_name: @grundfos.warning_name,
        device_info: @grundfos.device_info,
        pi_controller: @grundfos.pi_controller,
      })
    end

    def do_POST(req, res)
      form = URI.decode_www_form(req.body).to_h
      case form["action"]
      when "Set control mode"
        @grundfos.controlmode = form["controlmode"].to_i
      when "Set operation mode"
        @grundfos.operationmode = form["operationmode"].to_i
      when "Set setpoint"
        @grundfos.setpoint = form["setpoint"].to_f
      when "Set head setpoint"
        @grundfos.head_setpoint = form["head_setpoint"].to_f
      when "Turn On"
        @grundfos.pump_on = true
      when "Turn Off"
        @grundfos.pump_on = false
      when "Set Remote"
        @grundfos.remote_control = true
      when "Set Local"
        @grundfos.remote_control = false
      when "Reset Alarm"
        @grundfos.reset_alarm
      when "Enable Flow Limit"
        @grundfos.max_flow_limit_enabled = true
      when "Disable Flow Limit"
        @grundfos.max_flow_limit_enabled = false
      when "Set flow limit"
        @grundfos.max_flow_limit = form["max_flow_limit"].to_f
      when "Enable Direct Control"
        @grundfos.direct_control = true
      when "Disable Direct Control"
        @grundfos.direct_control = false
      when "Set Kp"
        @grundfos.kp = form["kp"].to_f
      when "Set Ti"
        @grundfos.ti = form["ti"].to_f
      when "Set sensor feedback"
        @grundfos.sensor_feedback = form["sensor_feedback"].to_f
      end
      res.status = 303
      res["location"] = req.path
    end
  end
end
