#!/bin/sh
# Start a headless desktop session, run a command inside it, then stop it.
#
# usage: tests/session.sh SESSION COMMAND [ARG...]
#
# SESSION is one of:
#   sway         wlroots compositor
#   kde          KWin
#   gnome        mutter with XWayland and a virtual keyboard, so that both
#                WAYLAND_DISPLAY and DISPLAY are set, as in a GNOME session
#   gnome-nokbd  the same without a keyboard: mutter has no protocol for
#                setting the clipboard without focus, so wl-copy fails and
#                clipboard tools have to fall back to X11 through XWayland

set -eu

if [ -z "${DBUS_SESSION_BUS_ADDRESS:-}" ]; then
	exec dbus-run-session -- sh "$0" "$@"
fi

session=$1
shift
XDG_RUNTIME_DIR=$(mktemp -d)
export XDG_RUNTIME_DIR
unset WAYLAND_DISPLAY DISPLAY
pids=
trap 'kill $pids 2>/dev/null; rm -rf "$XDG_RUNTIME_DIR"' EXIT
log="$XDG_RUNTIME_DIR/log"

case $session in
sway)
	WLR_BACKENDS=headless WLR_LIBINPUT_NO_DEVICES=1 WLR_RENDERER=pixman \
		sway -c /dev/null >"$log" 2>&1 &
	;;
kde)
	QT_QPA_PLATFORM=offscreen kwin_wayland --virtual --no-lockscreen \
		--socket wayland-test --width 1024 --height 768 >"$log" 2>&1 &
	;;
gnome | gnome-nokbd)
	mutter --headless --wayland --virtual-monitor 1024x768 \
		--wayland-display=wayland-test >"$log" 2>&1 &
	;;
*)
	echo "unknown session: $session" >&2
	exit 2
	;;
esac
pids=$!

# The runtime directory is new, so the only socket in it is the session's.
for _ in $(seq 100); do
	for socket in "$XDG_RUNTIME_DIR"/wayland-*; do
		[ -S "$socket" ] && WAYLAND_DISPLAY=${socket##*/}
	done
	[ -n "${WAYLAND_DISPLAY:-}" ] && break
	sleep 0.1
done
if [ -z "${WAYLAND_DISPLAY:-}" ]; then
	echo "$session did not start:" >&2
	cat "$log" >&2
	exit 1
fi
export WAYLAND_DISPLAY

case $session in
gnome*)
	DISPLAY=$(sed -n 's/.*Using public X11 display \(:[0-9]*\).*/\1/p' "$log")
	XAUTHORITY=$(echo "$XDG_RUNTIME_DIR"/.mutter-Xwaylandauth.*)
	export DISPLAY XAUTHORITY
	;;
esac

if [ "$session" = gnome ]; then
	python3 "$(dirname "$0")/mutter-keyboard.py" >"$XDG_RUNTIME_DIR/keyboard" 2>&1 &
	pids="$pids $!"
	# The keyboard reaches the Wayland seat asynchronously: wait until the
	# seat announces it, as capability bit 2.
	keyboard=
	for _ in $(seq 100); do
		caps=$(WAYLAND_DEBUG=1 timeout 5 wl-paste --list-types 2>&1 |
			sed -n 's/.*wl_seat@[0-9]*\.capabilities(\([0-9]*\)).*/\1/p' |
			tail -n 1)
		if [ $((${caps:-0} & 2)) -ne 0 ]; then
			keyboard=yes
			break
		fi
		sleep 0.1
	done
	if [ -z "$keyboard" ]; then
		echo "the GNOME session has no keyboard:" >&2
		cat "$XDG_RUNTIME_DIR/keyboard" "$log" >&2
		exit 1
	fi
fi

status=0
"$@" || status=$?
if [ "$status" -ne 0 ]; then
	echo "--- $session log:" >&2
	cat "$log" >&2
fi
exit "$status"
