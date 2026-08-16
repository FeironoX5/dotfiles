#!/usr/bin/env python3
"""Expose Zotero as a persistent StatusNotifier item in Waybar."""

from __future__ import annotations

import logging
from pathlib import Path

import gi

gi.require_version("Gio", "2.0")
from gi.repository import Gio, GLib

BUS_NAME = "org.dj.ZoteroTray"
ITEM_PATH = "/StatusNotifierItem"
WATCHER_NAME = "org.kde.StatusNotifierWatcher"
WATCHER_PATH = "/StatusNotifierWatcher"
WINDOW_SCRIPT = Path.home() / ".config/dj/scripts/zotero-window.bash"

INTERFACE_XML = """
<node>
  <interface name="org.kde.StatusNotifierItem">
    <method name="ProvideXdgActivationToken">
      <arg name="token" type="s" direction="in"/>
    </method>
    <method name="ContextMenu">
      <arg name="x" type="i" direction="in"/>
      <arg name="y" type="i" direction="in"/>
    </method>
    <method name="Activate">
      <arg name="x" type="i" direction="in"/>
      <arg name="y" type="i" direction="in"/>
    </method>
    <method name="SecondaryActivate">
      <arg name="x" type="i" direction="in"/>
      <arg name="y" type="i" direction="in"/>
    </method>
    <method name="Scroll">
      <arg name="delta" type="i" direction="in"/>
      <arg name="orientation" type="s" direction="in"/>
    </method>
    <signal name="NewTitle"/>
    <signal name="NewIcon"/>
    <signal name="NewAttentionIcon"/>
    <signal name="NewOverlayIcon"/>
    <signal name="NewMenu"/>
    <signal name="NewToolTip"/>
    <signal name="NewStatus">
      <arg name="status" type="s"/>
    </signal>
    <property name="Category" type="s" access="read"/>
    <property name="Id" type="s" access="read"/>
    <property name="Title" type="s" access="read"/>
    <property name="Status" type="s" access="read"/>
    <property name="WindowId" type="i" access="read"/>
    <property name="IconThemePath" type="s" access="read"/>
    <property name="Menu" type="o" access="read"/>
    <property name="ItemIsMenu" type="b" access="read"/>
    <property name="IconName" type="s" access="read"/>
    <property name="IconPixmap" type="a(iiay)" access="read"/>
    <property name="OverlayIconName" type="s" access="read"/>
    <property name="OverlayIconPixmap" type="a(iiay)" access="read"/>
    <property name="AttentionIconName" type="s" access="read"/>
    <property name="AttentionIconPixmap" type="a(iiay)" access="read"/>
    <property name="AttentionMovieName" type="s" access="read"/>
    <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
  </interface>
</node>
"""

PROPERTY_VALUES = {
    "Category": GLib.Variant("s", "ApplicationStatus"),
    "Id": GLib.Variant("s", "Zotero"),
    "Title": GLib.Variant("s", "Zotero"),
    "Status": GLib.Variant("s", "Active"),
    "WindowId": GLib.Variant("i", 0),
    "IconThemePath": GLib.Variant("s", ""),
    "Menu": GLib.Variant("o", "/NO_DBUSMENU"),
    "ItemIsMenu": GLib.Variant("b", False),
    "IconName": GLib.Variant("s", "org.zotero.Zotero"),
    "IconPixmap": GLib.Variant("a(iiay)", []),
    "OverlayIconName": GLib.Variant("s", ""),
    "OverlayIconPixmap": GLib.Variant("a(iiay)", []),
    "AttentionIconName": GLib.Variant("s", "org.zotero.Zotero"),
    "AttentionIconPixmap": GLib.Variant("a(iiay)", []),
    "AttentionMovieName": GLib.Variant("s", ""),
    "ToolTip": GLib.Variant(
        "(sa(iiay)ss)",
        ("org.zotero.Zotero", [], "Zotero", "LLMforZotero MCP host"),
    ),
}


class ZoteroTray:
    """Register a Zotero StatusNotifier item and handle activation."""

    def __init__(self) -> None:
        self.connection = Gio.bus_get_sync(Gio.BusType.SESSION, None)
        node_info = Gio.DBusNodeInfo.new_for_xml(INTERFACE_XML)
        interface_info = node_info.interfaces[0]
        self.object_registration_id = self.connection.register_object(
            ITEM_PATH,
            interface_info,
            self._on_method_call,
            self._on_get_property,
            None,
        )
        if not self.object_registration_id:
            raise RuntimeError("could not register the StatusNotifier object")

        self.registration_retry_id = 0
        self.watcher_subscription_id = self.connection.signal_subscribe(
            "org.freedesktop.DBus",
            "org.freedesktop.DBus",
            "NameOwnerChanged",
            "/org/freedesktop/DBus",
            WATCHER_NAME,
            Gio.DBusSignalFlags.NONE,
            self._on_watcher_owner_changed,
        )
        self.bus_owner_id = Gio.bus_own_name_on_connection(
            self.connection,
            BUS_NAME,
            Gio.BusNameOwnerFlags.NONE,
            self._on_name_acquired,
            self._on_name_lost,
        )

    def _on_name_acquired(self, _connection: Gio.DBusConnection, _name: str) -> None:
        logging.info("acquired %s", BUS_NAME)
        self._register_with_watcher()

    def _on_name_lost(self, _connection: Gio.DBusConnection, name: str) -> None:
        logging.error("lost D-Bus name %s", name)

    def _on_watcher_owner_changed(
        self,
        _connection: Gio.DBusConnection,
        _sender_name: str,
        _object_path: str,
        _interface_name: str,
        _signal_name: str,
        parameters: GLib.Variant,
    ) -> None:
        _name, _old_owner, new_owner = parameters.unpack()
        if new_owner:
            self._register_with_watcher()

    def _register_with_watcher(self) -> None:
        try:
            self.connection.call_sync(
                WATCHER_NAME,
                WATCHER_PATH,
                WATCHER_NAME,
                "RegisterStatusNotifierItem",
                GLib.Variant("(s)", (BUS_NAME,)),
                None,
                Gio.DBusCallFlags.NONE,
                1_000,
                None,
            )
        except GLib.Error as error:
            logging.debug("Waybar tray watcher is not ready: %s", error.message)
            self._schedule_registration_retry()
            return

        logging.info("registered Zotero with the Waybar tray")

    def _schedule_registration_retry(self) -> None:
        if self.registration_retry_id:
            return
        self.registration_retry_id = GLib.timeout_add_seconds(
            2, self._retry_registration
        )

    def _retry_registration(self) -> bool:
        self.registration_retry_id = 0
        self._register_with_watcher()
        return GLib.SOURCE_REMOVE

    def _on_method_call(
        self,
        _connection: Gio.DBusConnection,
        _sender: str,
        _object_path: str,
        _interface_name: str,
        method_name: str,
        _parameters: GLib.Variant,
        invocation: Gio.DBusMethodInvocation,
    ) -> None:
        if method_name in {"Activate", "SecondaryActivate", "ContextMenu"}:
            self._show_zotero()
        elif method_name not in {"ProvideXdgActivationToken", "Scroll"}:
            invocation.return_dbus_error(
                "org.freedesktop.DBus.Error.UnknownMethod",
                f"Unknown method: {method_name}",
            )
            return

        invocation.return_value(GLib.Variant("()", ()))

    def _on_get_property(
        self,
        _connection: Gio.DBusConnection,
        _sender: str,
        _object_path: str,
        _interface_name: str,
        property_name: str,
    ) -> GLib.Variant | None:
        return PROPERTY_VALUES.get(property_name)

    @staticmethod
    def _show_zotero() -> None:
        try:
            Gio.Subprocess.new(
                ["/usr/bin/bash", str(WINDOW_SCRIPT), "show"],
                Gio.SubprocessFlags.NONE,
            )
        except GLib.Error as error:
            logging.error("could not show Zotero: %s", error.message)


def main() -> None:
    """Run the tray item until the graphical session stops."""
    logging.basicConfig(level=logging.INFO, format="%(levelname)s %(message)s")
    ZoteroTray()
    GLib.MainLoop().run()


if __name__ == "__main__":
    main()
