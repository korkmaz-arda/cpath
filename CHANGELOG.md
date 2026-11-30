# Changelog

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
