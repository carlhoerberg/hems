# Hållfjället energy managment system

Hållfjället is an offgrid mountain lodge. This application automates the energy system, connecting the solar panels, batteries, diesel generator, ventilation, pellets boiler etc. Some devices are controller over Modbus, others by relays.

Main application at: [lib/energy_management.rb](lib/energy_management.rb)

## Devices

* [Studer Next3](lib/devices/next3.rb) — inverter/power management, Modbus TCP
* [Victron MultiPlus II](lib/devices/victron.rb) — inverter/charger/battery, Modbus TCP
* [Atlas Copco generator](lib/devices/gencomm.rb) — Deep Sea Electronics genset controller, Modbus TCP
* [SDMO Generator](lib/devices/sdmo.rb) — generator with Nexys controller, Modbus RTU
* [Shelly](lib/devices/shelly.rb) — smart switches/relays, HTTP/JSON
* [go-e Charger](lib/devices/goe.rb) — EV charging station, Modbus TCP
* [ETA wood pellets boiler](lib/devices/eta.rb) — wood pellets boiler, HTTP/XML
* [Weco battery BMS](lib/devices/weco.rb) — battery management system, UART/Serial
* [Grundfos Magna3](lib/devices/grundfos.rb) — circulation pump, Modbus TCP
* [Topas](lib/devices/topas.rb) — sewage treatment plant, Modbus TCP
* [LK](lib/devices/lk.rb) — heating/zone control system, Modbus TCP
* [Casa ventilation](lib/devices/casa.rb) — heating/ventilation system, Modbus TCP
* [Envistar ventilation](lib/devices/envistar.rb) — ventilation/HVAC system, Modbus TCP
* [Starlink](lib/devices/starlink.rb) — satellite internet, gRPC/HTTP
* [UniFi network](lib/devices/unifi.rb) — networking/WiFi, HTTPS/JSON
* [Ecowitt weather station](lib/devices/ecowitt.rb) — weather station, Modbus RTU
* [Östberg HERU](lib/devices/heru.rb) — FTX ventilation, Modbus TCP (9600 baud through a Waveshare RS485 gateway)
* [Wallas 40 EA](lib/devices/wallas.rb) — cabin diesel heater, monitored through the Wallas cloud, HTTPS/JSON (see below)
* [MCZ Ego Hydromatic 8](lib/devices/mcz.rb) — pellet stove in Sportstugan, monitored through the MCZ Maestro+ cloud, HTTPS/JSON (see below)

## MCZ pellet stove

The Ego Hydromatic 8 in Sportstugan (board M2X.HYD) is read through the cloud
behind the Maestro+ app, for `/metrics/mcz` and the status page at `/mcz`. It is
monitoring only, nothing is sent to the stove. All stoves on the account are
included, labelled with their name in the app.

Set the login of the app in the environment of the hems service
(`sudo systemctl edit hems`), and double any `%` since systemd expands those:

    [Service]
    Environment="MCZ_USER=..." "MCZ_PASSWORD=..."

The API is undocumented and the fields differ between models. Every number the
stove reports is exported as `mcz_status{field="..."}` and `mcz_state{field="..."}`
with the API's own names, and `/mcz` shows the text fields too. The water side
has no names of its own until its fields have been identified there.

## Wallas 40 EA cabin heater

The heater is controlled by a 3008 Advanced Control Panel at 192.168.0.90, which
uploads to iotwallas.net every few minutes over WiFi.
[lib/devices/wallas.rb](lib/devices/wallas.rb) reads the measurements back from
the API behind the "Wallas Remote" link, for `/metrics/wallas` and the status
page at `/wallas`. It is monitoring only, nothing is sent to the heater.

Set `WALLAS_LINK` to that link in the environment of the hems service
(`sudo systemctl edit hems`). It carries the client token, so keep it out of the
repo, and double any `%` in it since systemd expands those:

    [Service]
    Environment="WALLAS_LINK=https://iotwallas.net/api2/r.php?..."

The panel has to be on the WiFi and reach the real iotwallas.net, so a DNAT rule
from the experiments below must be gone. `wallas_data_age_seconds` tells how old
the last upload is, and is -1 when there is none in the last 24 hours.

## Wallas over Bluetooth

Not in use for now: hems does not read the agent described here, but it is kept
together with what is known about the protocol.

There is no local way in over IP. Every one of the top 1000 TCP ports on the panel is
filtered, its WiFi is only an uplink, and impersonating that uplink does not
work either: redirected to a local server (DNAT on the gateway for
185.87.110.36:443) the panel connects with SNI iotwallas.net and then rejects a
self signed certificate with a TLS access_denied alert. It validates the server
certificate and we cannot get a real certificate for a domain we do not own.

What does work is the Bluetooth link the phone app uses.
[bin/wallas_agent](bin/wallas_agent) runs on a Pi at 192.168.0.15, in radio
range of the panel (BLE reaches maybe 5 m, so it has to be the same room), holds
the bonded connection and serves the panel's own fields as JSON.

Pair once by hand, the panel shows a six digit code that has to be typed within
about half a minute:

    bluetoothctl
    agent KeyboardOnly
    default-agent
    scan on
    pair 3C:E9:0E:96:69:3E     # code appears on the panel display
    trust 3C:E9:0E:96:69:3E

The keys land in /var/lib/bluetooth, after which the agent reconnects on its own.
Reads and notifications need that bond, service discovery does not.

Then install it as a service on that Pi with
[wallas-agent.service](wallas-agent.service), which needs `python3-dbus` and
`python3-gi`:

    sudo install -m 755 bin/wallas_agent /usr/local/bin/wallas_agent
    sudo install -m 644 wallas-agent.service /etc/systemd/system/
    sudo systemctl enable --now wallas-agent

It runs as a normal user (org.bluez lets the desktop user in) and reconnects
after a restart or a lost link on its own.

### The panel's GATT services

| Service | What it is |
| --- | --- |
| `000018b0-f642-42dd-b048-aeb8e76e93de` | WiFi provisioning: `18b1` reads the SSID, `18b2` takes the password, `18b3` notifies status |
| `00005b60-2745-479b-b006-56f3b4043c2c` | Firmware update: `5b63` reads the version, `5b64` heartbeats `00` every second |
| `c6fbdd3c-7123-4c9e-86ab-005f1a7eda01` | Live data: notify on `d769facf` and `8d4bcc34`, write on `b88e098b` and `96eb28c0` |

Telemetry is ASCII on `d769facf`, one `<field>:<value>` string per notification.
Subscribe to all five notify characteristics, the way the app does, and the panel
bursts its whole field set every 20 seconds or so; subscribe to fewer and it goes
quiet after the first burst, which cost some head scratching. Temperatures are
hundredths of a Kelvin: subtract 27315 and divide by 100.

| Field | Meaning | How it was established |
| --- | --- | --- |
| 0 | on or off: 0 off, 3 on | 3 holds through burning, cooldown and pause alike, so it is not the phase |
| 1 | the phase, served as `phase` too | 0 off, 17/18/22/23 through the ignition ramp, 33 at full burn, 129 for the five minute cooldown after the burner stops, 64 once settled into pause |
| 2 | probably the circulation pump | came on three minutes into a warm start, with the coolant reading dropping as cooler loop water reached the sensor |
| 3 | extra water pump | flipped to 1 the instant the app wrote `SET EWP=1` |
| 4 | room temperature | tracks the panel display |
| 5 | target room temperature | followed a 35 to 32 change made on the panel |
| 6 | coolant temperature | matches the panel display |
| 7 | target coolant temperature | 34115 = 68.00 degrees |
| 8 | supply voltage, hundredths of a volt | 1259 = 12.59 V |
| 9 | starts | incremented three seconds after a START |
| 10 | runtime seconds, only while the burner fires | /3600 matches the Usage Hours page; it ticks from ignition and freezes the moment field 1 goes to 129 |
| 15, 19 | 78.00 and 200.00, likely limits | round values that never move |
| 16 | serial number | matches Device Info, 444 |
| 17 | model, `40EA` | self evident |
| 21 | heater software version | matches Device Info; the panel's own version is the `5b63` read instead |
| 11, 12, 13, 14, 18, 20 | unidentified, and static through a full stop and start, so probably settings rather than state | 12 sits at 74031 and is not the Pump counter the panel shows |

`8d4bcc34` carries a separate `S0.A:0` string.

### Control

Commands are ASCII on `b88e098b`, and the verb matters: the notification form
`<field>:<value>` is not accepted, writes in that form are taken by the ATT layer
and ignored by the panel. The vocabulary, read off the phone app with HCI snoop
logs (Android developer options, "Enable Bluetooth HCI snoop log", operate the
app, take a bug report, then read the ATT writes with tshark):

| Command | Meaning |
| --- | --- |
| `SET RTT=30415` | room target, hundredths of a Kelvin, here 31.00 degrees |
| `SET EWP=1` | extra water pump on, `0` off |
| `STOP` | stop the heater |
| `START` | start it, glow plug and a five minute ignition |

There is no handshake or authorization step: the only other writes in those
captures are `0100` to the notification descriptors. Replaying them works, both
the setpoint (verified against the panel display) and `STOP`:

    curl -X POST -d '{"target_room_temperature": 24}' http://192.168.0.15:8080/set
    curl -X POST http://192.168.0.15:8080/stop

The agent needs `--allow-write` for those, and takes raw commands on `/write` for
verbs that are not mapped yet.

`START` is not in either capture, it was a guess that turned out right: it starts
the heater, which runs a glow plug and a five minute ignition.
