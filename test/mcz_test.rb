require "minitest/autorun"
require "erb"
require_relative "../lib/devices/mcz"

class MCZTest < Minitest::Test
  MODEL = {
    "ModelConfigurations" => [
      { "ConfigurationName" => "Spegnimento", "ConfigurationId" => "cfg-power", "Configurations" => [
        { "SensorName" => "com_on_off", "SensorId" => "s-power", "Type" => "boolean", "Mappings" => {} },
      ] },
      { "ConfigurationName" => "Set_amb_temp ", "ConfigurationId" => "cfg-temp", "Configurations" => [
        { "SensorName" => "m1_set_amb1", "SensorId" => "s-temp", "Type" => "double", "Min" => "12", "Max" => "40" },
      ] },
      { "ConfigurationName" => "Set_pot", "ConfigurationId" => "cfg-pot", "Configurations" => [
        { "SensorName" => "set_pot_man", "SensorId" => "s-pot", "Type" => "int", "Min" => "1", "Max" => "5" },
      ] },
    ],
  }.freeze

  # Records commands instead of talking to the cloud
  class FakeMCZ < Devices::MCZ
    attr_reader :sent
    attr_accessor :fake_status

    def model = MODEL
    def node = { "Id" => "stove", "ModelId" => "model", "SensorSetTypeId" => "set" }
    def status = fake_status

    private

    def request(_method, path, body = nil)
      (@sent ||= []) << [path, body]
      nil
    end
  end

  def render(view, locals)
    ERB.new(File.read(File.join(__dir__, "..", "views", view))).result_with_hash(
      t: Process.clock_gettime(Process::CLOCK_MONOTONIC), **locals
    )
  end

  def test_sensor_lookup_falls_back_to_m1_names
    mcz = Devices::MCZ.new("u", "p")
    config_id, sensor = mcz.sensor_configuration("Set_amb_temp", %w[set_amb1 m1_set_amb1], MODEL)
    assert_equal "cfg-temp", config_id
    assert_equal "s-temp", sensor["SensorId"]
    assert_raises(RuntimeError) { mcz.sensor_configuration("Set_amb_temp", %w[set_amb1], MODEL) }
  end

  def test_boolean_power_command_only_sent_on_change
    mcz = FakeMCZ.new("u", "p")
    mcz.fake_status = { "stato_stufa" => 3 }
    mcz.power = true
    assert_nil mcz.sent
    mcz.power = false
    path, body = mcz.sent.last
    assert_equal "/mcz/v1.0/Program/ActivateProgram/stove", path
    assert_equal "cfg-power", body[:ConfigurationId]
    assert_equal [{ SensorId: "s-power", Value: true }], body[:Commands]
  end

  def test_setpoints_are_clamped
    mcz = FakeMCZ.new("u", "p")
    mcz.target_room_temperature = 8
    assert_equal 12.0, mcz.sent.last[1][:Commands].first[:Value]
    mcz.power_level = 9
    assert_equal 5, mcz.sent.last[1][:Commands].first[:Value]
  end

  def test_metrics_and_page_for_a_burning_stove
    m = { "IsConnected" => true, "IsInError" => false, "stato_stufa" => 3, "fase_op" => "on",
          "temp_amb_install" => 21.5, "temp_fumi" => 140, "set_amb1" => 22.0, "set_pot_man" => 3,
          "potenza_att" => 3, "vel_real_ventola_fumi" => 1800, "last_alarm" => nil }
    metrics = render("mcz.erb", m:)
    assert_includes metrics, "mcz_cloud_connected 1"
    assert_includes metrics, 'mcz_temperature{name="Room"} 21.5'
    assert_includes metrics, 'mcz_temperature{name="Flue gas"} 140'
    refute_includes metrics, 'name="Board"'
    assert_includes metrics, 'mcz_power_level{name="Set"} 3'
    assert_includes metrics, "mcz_in_error 0"
    page = render("mcz_control.erb", m:, on: true)
    assert_includes page, "<strong>On</strong>"
    assert_includes page, "<form"
  end

  def test_disconnected_stove_has_no_readings
    m = { "IsConnected" => false, "temp_amb_install" => 21.5 }
    metrics = render("mcz.erb", m:)
    assert_includes metrics, "mcz_cloud_connected 0"
    refute_includes metrics, "mcz_temperature"
    assert_includes render("mcz_control.erb", m:, on: false), "not connected"
    assert_includes render("mcz_control.erb", m: nil, on: false), "unreachable"
  end
end
