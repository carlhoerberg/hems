require "minitest/autorun"
require "erb"
require_relative "../lib/devices/wallas"

class WallasTest < Minitest::Test
  def render(view, state)
    ERB.new(File.read(File.join(__dir__, "..", "views", view))).result_with_hash(
      state: state, t: Process.clock_gettime(Process::CLOCK_MONOTONIC)
    )
  end

  def test_offline_panel_has_valid_metrics_and_no_fabricated_readings
    state = { "connected" => false, "ready" => false, "age" => nil, "values" => {}, "fields" => {} }
    metrics = render("wallas.erb", state)
    assert_includes metrics, "wallas_ble_connected 0"
    assert_includes metrics, "wallas_data_ready 0"
    refute_includes metrics, "wallas_temperature"
    refute_includes metrics, "wallas_runtime_hours"
    page = render("wallas_control.erb", state)
    assert_includes page, "Panel not connected over Bluetooth."
    refute_includes page, "<strong>Off</strong>"
    refute_includes page, "<form"
  end

  def test_partial_burst_omits_missing_metrics
    state = { "connected" => true, "ready" => true, "values" => { "room_temperature" => 21.5 } }
    metrics = render("wallas.erb", state)
    assert_includes metrics, 'wallas_temperature{name="Room"} 21.5'
    refute_includes metrics, 'wallas_temperature{name="Coolant"}'
    refute_match(/^wallas_runtime_hours /, metrics)
  end

  def test_stale_readings_are_not_returned_or_exported
    state = { "connected" => true, "ready" => false, "age" => 130,
              "values" => { "room_temperature" => 21.5 } }
    wallas = Devices::Wallas.new
    wallas.define_singleton_method(:state) { state }
    assert_nil wallas.room_temperature
    metrics = render("wallas.erb", state)
    assert_includes metrics, "wallas_data_age_seconds 130"
    refute_includes metrics, "wallas_temperature"
  end

  def test_fresh_readings_are_returned
    state = { "connected" => true, "ready" => true, "values" => { "room_temperature" => 21.5 } }
    wallas = Devices::Wallas.new
    wallas.define_singleton_method(:state) { state }
    assert_equal 21.5, wallas.room_temperature
  end
end
