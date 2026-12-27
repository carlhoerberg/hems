"""Regression tests for BLE recovery, without a Bluetooth adapter or D-Bus."""
import pathlib
import runpy
import sys
import types
import unittest
from unittest.mock import Mock, patch


class DBusException(Exception):
    pass


glib = types.ModuleType("dbus.mainloop.glib")
glib.threads_init = Mock()
glib.DBusGMainLoop = Mock()
mainloop = types.ModuleType("dbus.mainloop")
mainloop.glib = glib
dbus = types.ModuleType("dbus")
dbus.mainloop = mainloop
dbus.DBusException = DBusException
dbus.SystemBus = Mock()
dbus.Interface = lambda obj, interface: obj
gi = types.ModuleType("gi")
repository = types.ModuleType("gi.repository")
repository.GLib = Mock()
with patch.dict(sys.modules, {"dbus": dbus, "dbus.mainloop": mainloop,
                             "dbus.mainloop.glib": glib, "gi": gi,
                             "gi.repository": repository}):
    agent = runpy.run_path(str(pathlib.Path(__file__).resolve().parents[1] / "bin/wallas_agent"))

Panel = agent["Panel"]


class PanelTest(unittest.TestCase):
    def setUp(self):
        self.panel = Panel("3C:E9:0E:96:69:3E", False)
        self.device = Mock()
        self.panel.device = Mock(return_value=self.device)
        self.panel.properties = Mock()
        self.panel.characteristics = Mock(return_value={uuid: "/char/" + uuid for uuid in agent["NOTIFY"]})

    def test_dropped_link_during_discovery_is_not_connected(self):
        self.panel.properties.side_effect = [{"Connected": False}, {"Connected": False}]
        with self.assertRaisesRegex(RuntimeError, "disconnected during service discovery"):
            self.panel.connect()
        self.assertFalse(self.panel.connected)
        self.assertFalse(self.panel.notifying)
        self.panel.characteristics.assert_not_called()

    def test_existing_link_must_resolve_services(self):
        self.panel.properties.return_value = {"Connected": True, "ServicesResolved": False}
        with patch("time.sleep"), self.assertRaisesRegex(RuntimeError, "discovery timed out"):
            self.panel.connect()
        self.panel.characteristics.assert_not_called()

    def test_partial_subscriptions_are_retried(self):
        self.panel.properties.return_value = {"Connected": True, "ServicesResolved": True}
        self.panel.characteristics.return_value = {agent["NOTIFY"][0]: "/char/one"}
        with patch.object(dbus, "Interface", return_value=Mock()):
            with self.assertRaisesRegex(RuntimeError, "only 1/5"):
                self.panel.connect()
        self.assertFalse(self.panel.notifying)

    def test_new_connection_gets_grace_period_with_old_data(self):
        self.panel.properties.return_value = {"Connected": True}
        self.panel.updated_at = 1
        self.panel.connected_at = 1000
        self.panel.notifying = True
        with patch("time.monotonic", return_value=1010):
            self.panel.check_connection(120)
        self.device.Disconnect.assert_not_called()

    def test_status_heartbeat_does_not_refresh_heater_data(self):
        self.panel.updated_at = 1
        self.panel.on_properties_changed("org.bluez.GattCharacteristic1", {"Value": b"00"}, [],
                                         path=self.panel.path + "/heartbeat")
        self.assertEqual(1, self.panel.updated_at)
        self.assertEqual("00", self.panel.status)

    def test_stalled_telemetry_reconnects_even_with_heartbeats(self):
        self.panel.properties.return_value = {"Connected": True}
        self.panel.updated_at = 1
        self.panel.connected_at = 2
        self.panel.notifying = True
        self.panel.connect = Mock()
        with patch("time.monotonic", return_value=200), patch("time.sleep"):
            self.panel.check_connection(120)
        self.device.Disconnect.assert_called_once()
        self.panel.connect.assert_called_once()
        self.assertFalse(self.panel.notifying)

    def test_snapshot_requires_fresh_data_from_current_connection(self):
        self.panel.connected = self.panel.notifying = True
        self.panel.connected_at = 100
        self.panel.updated_at = 90
        self.panel.fields = {4: "29465"}
        with patch("time.monotonic", return_value=110):
            self.assertFalse(self.panel.snapshot()["ready"])
            self.panel.updated_at = 105
            self.assertTrue(self.panel.snapshot()["ready"])
            self.assertEqual(21.5, self.panel.snapshot()["values"]["room_temperature"])
        with patch("time.monotonic", return_value=300):
            self.assertFalse(self.panel.snapshot()["ready"])


if __name__ == "__main__":
    unittest.main()
