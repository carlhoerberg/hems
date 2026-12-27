require_relative "./devices/next3"
require_relative "./devices/sdmo"
require_relative "./devices/eta"
require_relative "./devices/starlink"
require_relative "./devices/shelly"
require_relative "./devices/unifi"
require_relative "./devices/topas"
require_relative "./devices/weco"
require_relative "./devices/ecowitt"
require_relative "./devices/envistar"
require_relative "./devices/casa"
require_relative "./devices/heru"
require_relative "./devices/grundfos"
require_relative "./devices/lk"
require_relative "./devices/gencomm"
require_relative "./devices/victron"
require_relative "./devices/goe"
require_relative "./devices/wallas"
require_relative "./devices/mcz"

class Devices
  attr_reader :next3, :sdmo, :eta, :starlink, :shelly, :unifi, :topas, :weco, :ecowitt, :envistar, :casa, :heru, :grundfos, :lk, :gencomm, :victron, :goe, :wallas, :mcz

  def initialize
    @next3 = Next3.new("192.168.0.201")
    @sdmo = SDMO.new
    @eta = ETA.new
    @starlink = Starlink.new
    @shelly = Shelly.new
    @unifi = Unifi.new
    @topas = Topas.new
    @weco = {
      "1" => Weco.new("/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_A10NRNHW-if00-port0"),
      "2" => Weco.new("/dev/serial/by-id/usb-FTDI_FT232R_USB_UART_B003C43Z-if00-port0"),
    }
    @ecowitt = Ecowitt.new
    @envistar = Envistar.new
    @casa = Casa.new
    @heru = Heru.new("192.168.0.5")
    @grundfos = Grundfos.new
    @lk = {
      "hallen" => LK.new("lksystemsgw-2E3511D75D54D1D4",
        zone_names: {
          1 => "Entréhall",
          2 => "WC",
          3 => "Köket",
          4 => "Altan ingång",
        },
        actuator_names: {
          1 => "WC",
          2 => "Kök",
          3 => "Kök",
          4 => "Entré hall",
          5 => "Altan ingång",
        }),
      "kontoret" => LK.new("lksystemsgw-2218C1D75D54CC7E",
        zone_names: {
          1 => "Disken",
          2 => "Personalrum",
          3 => "Personalentré",
          4 => "Kontoret",
          5 => "Personalbadrum",
          6 => "Bastun",
        },
        actuator_names: {
          1 => "Kontoret",
          2 => "Personalentré",
          3 => "Personalrum",
          4 => "Personalbadrum",
          5 => "Bastu",
          6 => "Bastu",
          7 => "Disken",
        }),
    }
    @gencomm = GenComm.new("192.168.0.10", unit: 1)
    @victron = Victron.new("192.168.0.202")
    @goe = GoE.new("go-echarger_274452")
    # The link carries the client token to the Wallas cloud, see the README
    @wallas = Wallas.new(ENV["WALLAS_LINK"]) unless ENV["WALLAS_LINK"].to_s.empty?
    # The account of the Maestro+ app
    @mcz = MCZ.new(ENV["MCZ_USER"], ENV["MCZ_PASSWORD"]) unless ENV["MCZ_USER"].to_s.empty?
  end
end
