#!/bin/sh
# Run cpath -o inside a real terminal emulator, then read back the clipboard
# that the terminal set in response to the OSC 52 sequence. Needs a running
# X11 or Wayland session for the terminal and the paste tool.
#
# usage: tests/osc52.sh ./cpath TERMINAL [ARG...]
# e.g.   tests/osc52.sh ./cpath xterm -e
#        tests/osc52.sh ./cpath xterm -e tmux -f tests/tmux.conf -L cpath-test new-session
#
# The terminal command is followed by "sh SCRIPT ARGS...", which it must run.

set -eu

bin=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
shift
tmp=$(mktemp -d)
term=
trap '[ -z "$term" ] || kill "$term" 2>/dev/null; rm -rf "$tmp"' EXIT

dir="$tmp/dir with spaces/ünïcødé 文件"
mkdir -p "$dir"
touch "$dir/file name.txt"
expected="$(cd "$dir" && pwd -P)/file name.txt"

# Inside the terminal: no display, so cpath has to use OSC 52. The script
# then waits, because the terminal owns the clipboard only while it runs.
# The first sleep lets a multiplexer such as tmux attach to the terminal:
# until then it has no terminal to forward the sequence to.
cat >"$tmp/inner" <<'EOF'
sleep 1
cd "$2" || exit 1
status=0
env -u DISPLAY -u WAYLAND_DISPLAY "$1" -o "file name.txt" || status=$?
echo "$status" >"$3/status"
sleep 60
EOF

"$@" sh "$tmp/inner" "$bin" "$dir" "$tmp" &
term=$!

for _ in $(seq 100); do
	[ -s "$tmp/status" ] && break
	sleep 0.1
done
if [ "$(cat "$tmp/status" 2>/dev/null)" != 0 ]; then
	echo "OSC 52 via $*: FAIL (cpath status: $(cat "$tmp/status" 2>/dev/null || echo none))"
	exit 1
fi

# The terminal handles the sequence asynchronously: poll for the result.
for _ in $(seq 50); do
	if [ -n "${WAYLAND_DISPLAY:-}" ]; then
		wl-paste --no-newline >"$tmp/pasted" 2>/dev/null || :
	else
		xclip -selection clipboard -out >"$tmp/pasted" 2>/dev/null || :
	fi
	if printf '%s' "$expected" | cmp -s - "$tmp/pasted"; then
		echo "OSC 52 via $*: ok"
		exit 0
	fi
	sleep 0.1
done

echo "OSC 52 via $*: FAIL"
echo "expected: $expected"
echo "got:      $(cat "$tmp/pasted")"
exit 1
