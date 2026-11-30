# Changelog

## 0.1.0

Initial release.

- Copy the canonical absolute path of a file or directory to the clipboard.
- Use wl-copy on Wayland, and xclip or xsel on X11. If a tool fails, try
  the next one.
- Keep a symbolic link named as the final component instead of following it.
- Refuse paths containing control characters unless `--allow-control-chars`
  is given.
