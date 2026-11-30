# Give a headless mutter session a keyboard, through the remote desktop
# D-Bus API that gnome-remote-desktop uses. Without one, wl-copy cannot get
# the focus that mutter requires for setting the clipboard. The keyboard
# lasts as long as this process: it prints "ready" and keeps running.

from gi.repository import Gio, GLib

bus = Gio.bus_get_sync(Gio.BusType.SESSION)


def call(path, interface, method, args=None, reply=None):
    return bus.call_sync(
        "org.gnome.Mutter.RemoteDesktop",
        path,
        interface,
        method,
        args,
        reply and GLib.VariantType(reply),
        Gio.DBusCallFlags.NONE,
        -1,
        None,
    )


session = call(
    "/org/gnome/Mutter/RemoteDesktop",
    "org.gnome.Mutter.RemoteDesktop",
    "CreateSession",
    reply="(o)",
).unpack()[0]
interface = "org.gnome.Mutter.RemoteDesktop.Session"
call(session, interface, "Start")
# The keyboard is added to the seat on its first key event: tap Shift.
for pressed in (True, False):
    call(session, interface, "NotifyKeyboardKeysym", GLib.Variant("(ub)", (0xFFE1, pressed)))
print("ready", flush=True)
GLib.MainLoop().run()
