# Changelog

## Unreleased

- Include the changelog in the release tarballs.
- Version the Debian package as `0.1.0-1` and ship the changelogs, file
  checksums and lintian overrides in it, so that lintian reports no errors or
  warnings.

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
