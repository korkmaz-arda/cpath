# Changelog

## [0.1.1](https://github.com/korkmaz-arda/cpath/compare/v0.1.0...v0.1.1) (2026-11-30)


### Bug Fixes

* explain that --osc52 is unused when a display is set ([b0daaf7](https://github.com/korkmaz-arda/cpath/commit/b0daaf7654d158b734a78c20acc022c9e4cdef8a))
* refuse C1 control characters sent as raw bytes ([2dd937c](https://github.com/korkmaz-arda/cpath/commit/2dd937cc55389198b07bceea0406ccffd64c062d))

## 0.1.0

Initial release.

- Copy the canonical absolute path of a file or directory to the clipboard,
  or of the current directory when no path is given.
- Use wl-copy on Wayland, and xclip or xsel on X11. If a tool fails, try
  the next one.
- Keep a symbolic link named as the final component instead of following it.
- With `-o`/`--osc52` and no display, copy through the terminal with OSC 52,
  for use over SSH.
- Refuse paths containing control characters unless `--allow-control-chars`
  is given.
- Release static x86_64 and aarch64 binaries as tarballs and Debian
  packages, with a source tarball and `SHA256SUMS`.
