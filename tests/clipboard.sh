#!/bin/sh
# Copy a path through the real clipboard and read it back with the paste
# tool matching the one cpath picks, or with PASTE (wl-paste, xclip or xsel)
# if given. Needs a running X11 or Wayland session.
#
# usage: tests/clipboard.sh ./cpath [PASTE]

set -eu

bin=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

dir="$tmp/dir with spaces/ünïcødé 文件"
mkdir -p "$dir"
touch "$dir/file name.txt"
expected="$(cd "$dir" && pwd -P)/file name.txt"

(cd "$dir" && "$bin" "file name.txt")

tool=${2:-}
if [ -z "$tool" ]; then
	if [ -n "${WAYLAND_DISPLAY:-}" ] && command -v wl-paste >/dev/null; then
		tool=wl-paste
	elif command -v xclip >/dev/null; then
		tool=xclip
	else
		tool=xsel
	fi
fi
case $tool in
wl-paste) wl-paste --no-newline >"$tmp/pasted" ;;
xclip) xclip -selection clipboard -out >"$tmp/pasted" ;;
xsel) xsel --clipboard --output >"$tmp/pasted" ;;
*)
	echo "unknown paste tool: $tool" >&2
	exit 2
	;;
esac

if printf '%s' "$expected" | cmp -s - "$tmp/pasted"; then
	echo "clipboard round trip via $tool: ok"
else
	echo "clipboard round trip via $tool: FAIL"
	echo "expected: $expected"
	echo "got:      $(cat "$tmp/pasted")"
	exit 1
fi
