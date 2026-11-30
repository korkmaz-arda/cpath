#!/bin/sh
# Tests for cpath. Stub clipboard tools record what they receive, so no
# display server is needed; tests/clipboard.sh covers the real tools.
#
# usage: tests/test.sh ./cpath

set -u

bin=$(cd "$(dirname "$1")" && pwd -P)/$(basename "$1")
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
tmp=$(cd "$tmp" && pwd -P)

clip=$tmp/clipboard
stubs=$tmp/stubs
work=$tmp/work
mkdir "$stubs" "$work" "$tmp/empty"

# The stub saves its name, arguments and input. STUB_EXIT, STUB_EARLY and
# STUB_KILL make it fail, and STUB_FAIL=<tool> makes only that tool fail; it also leaves a background process writing to
# its stdout, like the real tools do.
cat >"$stubs/stub" <<'EOF'
#!/bin/sh
PATH=/usr/bin:/bin
[ -n "${STUB_EARLY:-}" ] && exit 3
[ -n "${STUB_KILL:-}" ] && kill -9 $$
[ "${STUB_FAIL:-}" = "${0##*/}" ] && { cat >/dev/null; exit 1; }
printf '%s\n' "${0##*/} $*" >"$CLIP.argv"
cat >"$CLIP"
(sleep 1; echo leaked; echo leaked >&2) &
exit "${STUB_EXIT:-0}"
EOF
chmod +x "$stubs/stub"
for tool in wl-copy xclip xsel; do
	ln -s stub "$stubs/$tool"
done

failures=0
total=0

# run ARGS...: run cpath in $rundir with the environment set by $path,
# $display and $wayland; sets $status, $out and $err. setsid detaches it
# from any terminal, so no test can write to the developer's. setsid forks,
# losing the exit status, only when run by a process group leader, which the
# subshell in run() never is. So it needs no -w, which BusyBox's lacks.
detach=$(command -v setsid)
path=$stubs
display=:0
wayland=
rundir=$work
run() {
	rm -f "$clip" "$clip.argv"
	(
		cd "$rundir" || exit 99
		unset WAYLAND_DISPLAY DISPLAY
		[ -n "$display" ] && export DISPLAY="$display"
		[ -n "$wayland" ] && export WAYLAND_DISPLAY="$wayland"
		# shellcheck disable=SC2086 # $detach is a command and its option
		CLIP=$clip PATH=$path exec $detach "$bin" "$@"
	) >"$tmp/out" 2>"$tmp/err"
	status=$?
	out=$(cat "$tmp/out")
	err=$(cat "$tmp/err")
}

fail() {
	failures=$((failures + 1))
	printf 'FAIL: %s\n' "$1"
	shift
	printf '      %s\n' "$@"
}

# copies NAME EXPECTED ARGS...: cpath succeeds silently and the clipboard
# holds exactly EXPECTED.
copies() {
	name=$1 expected=$2
	shift 2
	total=$((total + 1))
	run "$@"
	if [ "$status" -ne 0 ] || [ -n "$out$err" ]; then
		fail "$name" "status $status" "stdout: $out" "stderr: $err"
	elif ! printf '%s' "$expected" | cmp -s - "$clip"; then
		fail "$name" "expected: $expected" "got: $(cat "$clip" 2>&1)"
	fi
}

# fails NAME STATUS MESSAGE ARGS...: cpath exits with STATUS, writes MESSAGE
# to stderr and nothing to stdout, and does not touch the clipboard.
fails() {
	name=$1 expected=$2 message=$3
	shift 3
	total=$((total + 1))
	run "$@"
	if [ "$status" -ne "$expected" ]; then
		fail "$name" "expected status $expected, got $status" "stderr: $err"
	elif [ -n "$out" ] || [ -e "$clip" ]; then
		fail "$name" "unexpected output or clipboard write"
	else
		case $err in
		*"$message"*) ;;
		*) fail "$name" "expected stderr to contain: $message" "got: $err" ;;
		esac
	fi
}

cd "$work" || exit 1
mkdir -p "sub/dir" "with space" "realdir" "ünïcødé 文件"
touch file "sub/dir/file" "with space/file name" "realdir/file" \
	"ünïcødé 文件/ß.txt" ./-dash "it's \"quoted\" \$HOME *"
: >-  # touch treats "-" as stdout
ln -s file link
ln -s realdir linkdir
ln -s nowhere dangling
nl=$(printf 'new\nline')
esc=$(printf 'esc\033[31m')
c1=$(printf 'csi\302\233')
raw=$(printf 'raw\233')         # C1 CSI as a raw byte
overlong=$(printf 'ol\340\202\233') # CSI in an overlong UTF-8 form
cut=$(printf 'cut\342\233')     # a truncated UTF-8 character
euro=$(printf 'euro\342\202\254') # U+20AC: 0x82 inside a UTF-8 character
latin1=$(printf 'caf\351')       # Latin-1: not UTF-8, not a control
touch "$nl" "$esc" "$c1" "$raw" "$overlong" "$cut" "$euro" "$latin1"
cd "$tmp" || exit 1

w=$work

# Path resolution
copies "relative file" "$w/file" file
copies "nested file" "$w/sub/dir/file" sub/dir/file
copies "parent references" "$w/file" sub/dir/../../file
copies "dot components" "$w/sub/dir/file" ./sub/./dir/file
copies "repeated slashes" "$w/sub/dir/file" sub//dir///file
copies "absolute path" "$w/sub/dir/file" "$w/sub/dir/file"
copies "directory" "$w/sub/dir" sub/dir
copies "trailing slash" "$w/sub/dir" sub/dir/
copies "current directory" "$w" .
copies "parent directory" "$tmp" ..
copies "root" "/" /
copies "spaces" "$w/with space/file name" "with space/file name"
copies "unicode" "$w/ünïcødé 文件/ß.txt" "ünïcødé 文件/ß.txt"
copies "shell metacharacters" "$w/it's \"quoted\" \$HOME *" \
	"it's \"quoted\" \$HOME *"
copies "leading dash after --" "$w/-dash" -- -dash
copies "lone dash is a path" "$w/-" -

# Symbolic links
copies "symlink is kept" "$w/link" link
copies "symlink in absolute path" "$w/link" "$w/link"
copies "dangling symlink" "$w/dangling" dangling
copies "symlinked directory is kept" "$w/linkdir" linkdir
copies "symlinked parent is resolved" "$w/realdir/file" linkdir/file
copies "symlink with trailing slash" "$w/realdir" linkdir/
copies "symlink then .." "$w" linkdir/..
copies "symlink after .." "$w/link" sub/../link

# No path
copies "no argument copies cwd" "$w"
copies "no argument after --" "$w" --
mkdir "$tmp/cw$nl"
rundir="$tmp/cw$nl"
fails "cwd with newline refused" 1 ".: path contains control characters"
copies "cwd with newline allowed" "$tmp/cw$nl" --allow-control-chars
rundir=$work

# Control characters
fails "newline refused" 1 "new?line: path contains control characters" "$nl"
fails "escape refused" 1 "esc?[31m: path contains control characters" "$esc"
fails "C1 refused" 1 "csi?: path contains control characters" "$c1"
copies "newline allowed" "$w/$nl" --allow-control-chars "$nl"
copies "option after path" "$w/$esc" "$esc" --allow-control-chars
fails "raw C1 byte refused" 1 "raw?: path contains control characters" "$raw"
fails "overlong C1 refused" 1 "path contains control characters" "$overlong"
fails "C1 byte after truncated UTF-8 refused" 1 \
	"path contains control characters" "$cut"
copies "raw C1 byte allowed" "$w/$raw" --allow-control-chars "$raw"
copies "UTF-8 continuation bytes accepted" "$w/$euro" "$euro"
copies "Latin-1 byte accepted" "$w/$latin1" "$latin1"
fails "UTF-8 kept in messages" 1 "ünïcødé 文件/missing: " "ünïcødé 文件/missing"

# Invalid paths
fails "missing file" 1 "missing: No such file or directory" missing
fails "not a directory" 1 "file/x: Not a directory" file/x
fails "empty path" 1 "empty path" ""
fails "missing name in output is masked" 1 "a?b: No such" "$(printf 'a\tb')"
long=$(printf '%05000d' 0 | tr 0 a)
fails "overlong name" 1 "name too long" "$long"

# Usage
fails "two arguments" 2 "too many arguments" file file
fails "unknown option" 2 "--bogus: unknown option" --bogus
fails "unknown short option" 2 "-x: unknown option" -x
fails "leading dash without --" 2 "-dash: unknown option" -dash

total=$((total + 1))
run --help
case $status:$out in
0:usage:*) ;;
*) fail "--help" "status $status" "stdout: $out" ;;
esac

total=$((total + 1))
run -V
case $status:$out in
0:"cpath "[0-9]*) ;;
*) fail "-V" "status $status" "stdout: $out" ;;
esac

# Clipboard tools
expect_tool() {
	total=$((total + 1))
	if [ "$(cat "$clip.argv" 2>/dev/null)" != "$2" ]; then
		fail "$1" "expected: $2" "got: $(cat "$clip.argv" 2>&1)"
	fi
}

copies "X11 uses xclip" "$w/file" file
expect_tool "xclip arguments" "xclip -selection clipboard -in"

wayland="wayland-0"
copies "Wayland uses wl-copy" "$w/file" file
expect_tool "wl-copy arguments" "wl-copy --type text/plain"

mkdir "$tmp/xsel-only"
ln -s ../stubs/stub "$tmp/xsel-only/xsel"
path=$tmp/xsel-only
copies "Wayland falls back to X11" "$w/file" file
wayland=
copies "xsel without xclip" "$w/file" file
expect_tool "xsel arguments" "xsel --clipboard --input"

path=$tmp/empty:$stubs
copies "later PATH entries are searched" "$w/file" file
path=$stubs

display=
fails "no display" 1 "no display found" file
display=:0

path=$tmp/empty
fails "no tool installed" 1 "no clipboard tool found" file
fails "--osc52 with a display explains it is not used" 1 \
	"--osc52 applies only when no display is set" -o file
path=.:
cp "$stubs/stub" "$work/xclip"
fails "relative PATH entries are skipped" 1 "no clipboard tool found" file
rm "$work/xclip"
mkdir "$tmp/bad" "$tmp/bad/xclip"
cp "$stubs/stub" "$tmp/bad/xsel"
chmod -x "$tmp/bad/xsel"
path=$tmp/bad
fails "non-executables are skipped" 1 "no clipboard tool found" file
path=$stubs

# reports NAME STATUS STDERR ARGS...: cpath exits with STATUS and writes
# exactly STDERR, and nothing to stdout.
reports() {
	name=$1 expected=$2 message=$3
	shift 3
	total=$((total + 1))
	run "$@"
	if [ "$status" -ne "$expected" ] || [ "$err" != "$message" ] ||
		[ -n "$out" ]; then
		fail "$name" "status $status" "stderr: $err"
	fi
}

# With the stub failing for every tool, both X11 tools are tried and each
# failure is reported.
x11_failure() {
	printf 'cpath: xclip: %s\ncpath: xsel: %s' "$1" "$1"
}
export STUB_EXIT=1
reports "tool failure" 1 "$(x11_failure "exited with status 1")" file
unset STUB_EXIT
export STUB_EARLY=1
reports "tool exits before reading" 1 "$(x11_failure "exited with status 3")" file
unset STUB_EARLY
export STUB_KILL=1
reports "tool killed" 1 "$(x11_failure "killed by signal 9")" file
unset STUB_KILL

# Falling back to the next tool
export STUB_FAIL=wl-copy
wayland="wayland-0"
copies "failing wl-copy falls back to xclip" "$w/file" file
expect_tool "fallback tool" "xclip -selection clipboard -in"
display=
reports "no fallback without DISPLAY" 1 \
	"cpath: wl-copy: exited with status 1" file
display=:0
unset STUB_FAIL

export STUB_EXIT=1
reports "every tool fails" 1 \
	"$(printf 'cpath: %s: exited with status 1\n' wl-copy xclip xsel)" file
unset STUB_EXIT
wayland=

# OSC 52
copies "--osc52 with a display uses the tool" "$w/file" -o file
display=
fails "no display hints at --osc52" 1 "use --osc52 to copy through the terminal" file
display=:0

# osc52 NAME EXPECTED ARGS...: run cpath with no display inside a pseudo-
# terminal; it must exit 0 and write nothing but an OSC 52 sequence holding
# exactly EXPECTED, encoded as base64(1) does. script(1) takes a shell
# command: the path of cpath goes through the environment, and ARGS, which
# are literals here, into the command.
script=$(command -v script)
osc52() {
	name=$1 expected=$2
	shift 2
	total=$((total + 1))
	(cd "$work" && exec env -u WAYLAND_DISPLAY -u DISPLAY CLIP="$clip" \
		PATH="$stubs" BIN="$bin" "$script" -qec "exec \"\$BIN\" $*" /dev/null) \
		</dev/null >"$tmp/tty"
	status=$?
	payload=$(sed -n 's/^\x1b]52;c;\([A-Za-z0-9+/=]*\)\x07$/\1/p' "$tmp/tty")
	if [ "$status" -ne 0 ]; then
		fail "$name" "status $status" "output: $(cat -v "$tmp/tty")"
	elif [ -z "$payload" ] ||
		[ "$(printf '\033]52;c;%s\a' "$payload" | od -An -c)" != \
			"$(od -An -c "$tmp/tty")" ]; then
		fail "$name" "unexpected output: $(cat -v "$tmp/tty")"
	elif [ "$payload" != "$(printf '%s' "$expected" | base64 -w0)" ]; then
		fail "$name" "expected: $expected" \
			"got: $(printf '%s' "$payload" | base64 -d 2>&1)"
	fi
}

if [ -n "$script" ] && [ -n "$detach" ]; then
	touch "$work/x" "$work/xx" "$work/xxx"
	for name in x xx xxx; do
		osc52 "osc52 $name" "$w/$name" -o "$name"
	done
	osc52 "--osc52" "$w/x" --osc52 x

	display=
	fails "osc52 without a terminal" 1 "/dev/tty: " -o file
	display=:0

	total=$((total + 1))
	# shellcheck disable=SC2016 # $BIN is for the shell script(1) runs
	(cd "$work" && exec env -u WAYLAND_DISPLAY -u DISPLAY BIN="$bin" \
		"$script" -qec 'exec "$BIN" -o new*line' /dev/null) </dev/null >"$tmp/tty"
	status=$?
	if [ "$status" -ne 1 ] || grep -q ']52;' "$tmp/tty"; then
		fail "osc52 refuses control characters" "status $status" \
			"output: $(cat -v "$tmp/tty")"
	fi
else
	echo "SKIP: OSC 52 tests need script(1) and setsid(1)"
fi

# Closed standard descriptors. Output to them is lost, so only the status
# and the clipboard are checked.
run_closed() {
	(cd "$work" && exec env -u WAYLAND_DISPLAY CLIP="$clip" PATH="$stubs" \
		DISPLAY=:0 "$bin" "$@")
}
closed() {
	total=$((total + 1))
	if [ "$status" -ne "$2" ]; then
		fail "$1" "expected status $2, got $status"
	elif [ "$2" -eq 0 ] && ! printf '%s' "$w/file" | cmp -s - "$clip"; then
		fail "$1" "got: $(cat "$clip" 2>&1)"
	fi
	rm -f "$clip"
}
run_closed file <&-; status=$?
closed "stdin closed" 0
run_closed file >&-; status=$?
closed "stdout closed" 0
run_closed file 2>&-; status=$?
closed "stderr closed" 0
run_closed file <&- >&- 2>&-; status=$?
closed "all standard descriptors closed" 0
run_closed missing 2>&-; status=$?
closed "error with stderr closed" 1

# The stub leaves a background process holding whatever stdout and stderr
# it was given; a capture must not wait for it.
total=$((total + 1))
captured=$(cd "$work" &&
	env -u WAYLAND_DISPLAY CLIP="$clip" PATH="$stubs" DISPLAY=:0 "$bin" file 2>&1)
[ -z "$captured" ] || fail "command substitution" "captured: $captured"

if [ "$failures" -ne 0 ]; then
	printf '%d of %d tests failed\n' "$failures" "$total"
	exit 1
fi
printf 'all %d tests passed\n' "$total"
