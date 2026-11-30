# Contributing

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
[release-please](https://github.com/googleapis/release-please), so commit
messages follow [Conventional Commits](https://www.conventionalcommits.org/):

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
