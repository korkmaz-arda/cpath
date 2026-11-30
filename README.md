# cpath

[![ci](https://github.com/korkmaz-arda/cpath/actions/workflows/ci.yml/badge.svg)](https://github.com/korkmaz-arda/cpath/actions/workflows/ci.yml)
[![release](https://img.shields.io/github/v/release/korkmaz-arda/cpath)](https://github.com/korkmaz-arda/cpath/releases)
[![license](https://img.shields.io/badge/license-MIT-blue)](LICENSE)

Copy the absolute path of a file to the clipboard.

```
$ cpath notes.txt
$ cpath ../src
$ cpath "dir with spaces/file.txt"
$ cpath
```

Without a path, cpath copies the current directory.

cpath prints nothing on success. The clipboard holds only the path, with no
quotes and no trailing newline.

## Install

Each [release](https://github.com/korkmaz-arda/cpath/releases) has static
binaries for x86_64 and aarch64 that run on any Linux distribution, packaged
as a `.deb` and as a tarball, with their checksums in `SHA256SUMS`.

On Debian and Ubuntu, download the `.deb` for your architecture (`amd64` or
`arm64`) and install it. apt also installs wl-clipboard, unless xclip or xsel
is already there; on an X11 session, `sudo apt install xclip` as well.
`sudo apt remove cpath` removes cpath again.

```
sudo apt install ./cpath_*_amd64.deb
```

On other distributions, unpack the tarball, install the binary and man page,
and install a clipboard tool (see [Requirements](#requirements)):

```
tar -xzf cpath-*-x86_64-linux.tar.gz
cd cpath-*-x86_64-linux
sudo install -Dm755 cpath /usr/local/bin/cpath
sudo install -Dm644 cpath.1 /usr/local/share/man/man1/cpath.1
```

To check the downloads, run `sha256sum -c --ignore-missing SHA256SUMS` in the
directory holding them.

### From source

Building needs a C compiler and make.

```
git clone https://github.com/korkmaz-arda/cpath
cd cpath
make
sudo make install
```

This installs `cpath` and its man page under `/usr/local`. `PREFIX` and
`DESTDIR` work as usual, for example `make install PREFIX="$HOME/.local"`.
`make uninstall` with the same variables removes them.

## Behavior

- The path must exist. Any type of file is accepted, including directories.
- `.`, `..` and symbolic links are resolved to give a canonical path. A
  symbolic link in the final component is kept: `cpath /usr/bin/python3`
  copies `/usr/bin/python3`, not its target. Its directory is still resolved.
- Relative paths are resolved from the physical working directory. If the
  shell's `$PWD` goes through a symlinked directory, the copied path shows
  where it really is.
- Paths containing control characters, such as a newline or an escape
  sequence, are refused, because pasting them into a terminal can run
  commands. `--allow-control-chars` copies them anyway.
- A path starting with `-` needs `--` first: `cpath -- -file`.

The exit status is 0 on success, 1 if the path can't be resolved or copied,
and 2 for usage errors. Errors go to stderr. See `man cpath` for details.

## Requirements

A clipboard tool for your session:

- Wayland: [wl-clipboard](https://github.com/bugaevc/wl-clipboard)
- X11: xclip or xsel

cpath uses `wl-copy` when `WAYLAND_DISPLAY` is set, and `xclip` or `xsel`
when `DISPLAY` is set, in that order. If a tool fails, the next available one
is tried, so on a Wayland session with XWayland a failing `wl-copy` falls back
to `xclip`. An error is reported only if every tool fails.

These tools keep running in the background to serve the clipboard, since on
both X11 and Wayland whoever owns the clipboard has to stay alive to answer
pastes.

Without a display, as over SSH, `cpath -o` needs no tool: see below.

### Over SSH

With no display, `cpath -o` (`--osc52`) copies through the terminal instead,
using the OSC 52 escape sequence. The path then reaches the clipboard of the
machine the terminal runs on, which is what you want over SSH. Terminals such
as kitty, WezTerm, foot and Alacritty support it. xterm supports it once
`SetSelection` is removed from its `disallowedWindowOps` resource. VTE-based
terminals such as GNOME Terminal ignore it. Inside tmux, enable
`set -g set-clipboard on`. Terminals do not reply to OSC 52, so cpath cannot
tell whether the copy worked. That is why it is off unless asked for.

## Limitations

- Linux only.
- Tested by hand on a GNOME X11 desktop. Wayland desktops and OSC 52 are
  tested in CI with headless compositors and terminals, not full desktop
  sessions.
- Only the clipboard is set, not the primary selection.
- One path per invocation.

## Contributing

See [CONTRIBUTING.md](CONTRIBUTING.md) for building, testing and how releases
are made.

## License

[MIT](LICENSE)
