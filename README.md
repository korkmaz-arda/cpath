# cpath

[![ci](https://github.com/korkmaz-arda/cpath/actions/workflows/ci.yml/badge.svg)](https://github.com/korkmaz-arda/cpath/actions/workflows/ci.yml)
[![version](https://img.shields.io/github/v/tag/korkmaz-arda/cpath?label=version)](https://github.com/korkmaz-arda/cpath/releases)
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

Linux with a Wayland or X11 session and a clipboard tool:

- Wayland: [wl-clipboard](https://github.com/bugaevc/wl-clipboard)
- X11: xclip or xsel

cpath uses `wl-copy` when `WAYLAND_DISPLAY` is set, and `xclip` or `xsel`
when `DISPLAY` is set, in that order. If a tool fails, the next available one
is tried, so on a Wayland session with XWayland a failing `wl-copy` falls back
to `xclip`. An error is reported only if every tool fails.

These tools keep running in the background to serve the clipboard, since on
both X11 and Wayland whoever owns the clipboard has to stay alive to answer
pastes. On Debian and Ubuntu, install them with `apt install wl-clipboard` or
`apt install xclip`.

### Over SSH

With no display, `cpath -o` (`--osc52`) copies through the terminal instead,
using the OSC 52 escape sequence. The path then reaches the clipboard of the
machine the terminal runs on, which is what you want over SSH. Terminals such
as kitty, WezTerm, foot and Alacritty support it. xterm supports it once
`SetSelection` is removed from its `disallowedWindowOps` resource. VTE-based
terminals such as GNOME Terminal ignore it. Inside tmux, enable
`set -g set-clipboard on`. Terminals do not reply to OSC 52, so cpath cannot
tell whether the copy worked. That is why it is off unless asked for.

## Install

Each [release](https://github.com/korkmaz-arda/cpath/releases) has static
binaries for x86_64 and aarch64 that run on any Linux distribution, packaged
as a `.deb` and as a tarball, with their checksums in `SHA256SUMS`.

On Debian and Ubuntu, download the `.deb` for your architecture (`amd64` or
`arm64`) and install it. `sudo apt remove cpath` removes it again.

```
sudo apt install ./cpath_*_amd64.deb
```

On other distributions, unpack the tarball and install the binary and man
page:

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

## Development

```
make test                      # tests with a stub clipboard tool
make lint                      # clang-format, shellcheck, mandoc
sh tests/clipboard.sh ./cpath  # round trip through the real clipboard
```

CI builds with gcc and clang and runs the tests, including under ASan and
UBSan. It also copies through the real clipboard and reads the path back in
headless sessions:

- X11 (Xvfb), with xclip and with xsel.
- sway, KDE (KWin) and GNOME (mutter), with wl-clipboard.
- GNOME with wl-copy failing, falling back to xclip through XWayland.
- `cpath -o` in xterm, tmux and foot: the terminal sets the clipboard.

`tests/session.sh` starts these sessions, and `tests/osc52.sh` runs cpath in a
terminal.

## Releasing

Releases are automated with
[release-please](https://github.com/googleapis/release-please) and need
[Conventional Commits](https://www.conventionalcommits.org/):

- `fix: ...` and `perf: ...` release a patch version, and `feat: ...` a
  minor one.
- `feat!: ...`, or a `BREAKING CHANGE:` footer, marks a breaking change. Before
  1.0.0 that releases a minor version too.
- `docs:`, `test:`, `ci:`, `build:`, `refactor:` and `chore:` commits are not
  released on their own.

After each push to main, release-please keeps a release pull request open.
It bumps `VERSION` in the Makefile and adds the new commits to
`CHANGELOG.md`. Neither file is edited by hand. Merging that pull request
releases the version:

1. release-please creates the tag and a draft release with the changelog
   entry.
2. The workflow checks that the tag points at the commit it built and
   matches `VERSION`.
3. It uploads the artifacts, a source tarball (the same one `make dist`
   produces) and `SHA256SUMS`.
4. It downloads them again, checks them against `SHA256SUMS`, and publishes
   the release.

Every push and pull request builds the release artifacts and checks them,
and a release goes ahead only once those checks pass on the merge commit:

- The binaries are static, for x86_64 and aarch64, packaged as tarballs and
  `.deb`s.
- lintian checks the `.deb`s.
- The test suite runs against the unpacked tarball, against the installed
  package on Debian, and against the tarball on Alpine and Fedora.
- Everything is built a second time on a separate runner and must give the
  same checksums.

The release pull request is opened with the workflow's own token, so GitHub
does not run CI on it. Its changes are checked after the merge, before
anything is published. For release-please to open it, the repository needs
**Settings → Actions → General → Allow GitHub Actions to create and approve
pull requests**.

## Limitations

- Linux only.
- Tested by hand on a GNOME X11 desktop. Wayland desktops and OSC 52 are
  tested in CI with headless compositors and terminals, not full desktop
  sessions.
- Only the clipboard is set, not the primary selection.
- One path per invocation.

## License

MIT
