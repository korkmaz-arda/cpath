/*
 * cpath - copy the absolute path of a file to the clipboard
 *
 * The clipboard is set through wl-copy, xclip or xsel. On both X11 and
 * Wayland the owner of the clipboard has to stay alive to answer paste
 * requests; those tools fork into the background to do that, so cpath
 * itself can exit immediately.
 */

#define _GNU_SOURCE /* pipe2, strchrnul */

#include <assert.h>
#include <errno.h>
#include <fcntl.h>
#include <signal.h>
#include <spawn.h>
#include <stdbool.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <unistd.h>

#ifndef VERSION
#define VERSION "unknown"
#endif

#define DEFAULT_PATH "/usr/local/bin:/usr/bin:/bin"

extern char **environ;

/* Clipboard tools in order of preference, each tied to its display. */
static const struct {
	const char *display;
	char *const argv[5];
} tools[] = {
	{"WAYLAND_DISPLAY", {"wl-copy", "--type", "text/plain", NULL}},
	{"DISPLAY", {"xclip", "-selection", "clipboard", "-in", NULL}},
	{"DISPLAY", {"xsel", "--clipboard", "--input", NULL}},
};

#define NTOOLS (sizeof tools / sizeof tools[0])

#define USAGE "usage: cpath [-o] [--allow-control-chars] [--] [path]\n"

static const char help[] = USAGE
	"\n"
	"Copy the absolute path of path, or of the current directory, to the\n"
	"clipboard.\n"
	"\n"
	"options:\n"
	"  -o, --osc52            with no display, copy via the terminal\n"
	"  --allow-control-chars  copy paths that contain control characters\n"
	"  -h, --help             print this help and exit\n"
	"  -V, --version          print the version and exit\n";

/*
 * Return the length of the UTF-8 character at s, or 1 if s does not start a
 * well-formed one: an overlong form, a surrogate, a code point above
 * U+10FFFF or a truncated sequence. Its bytes are then taken one at a time.
 */
static size_t char_len(const char *s)
{
	const unsigned char *u = (const unsigned char *)s;
	unsigned char lo = 0x80, hi = 0xbf;
	size_t n;

	if (u[0] < 0xc2 || u[0] > 0xf4)
		return 1;
	n = u[0] < 0xe0 ? 2 : u[0] < 0xf0 ? 3 : 4;
	if (u[0] == 0xe0)
		lo = 0xa0;
	else if (u[0] == 0xed)
		hi = 0x9f;
	else if (u[0] == 0xf0)
		lo = 0x90;
	else if (u[0] == 0xf4)
		hi = 0x8f;
	if (u[1] < lo || u[1] > hi)
		return 1;
	for (size_t i = 2; i < n; i++)
		if (u[i] < 0x80 || u[i] > 0xbf)
			return 1;
	return n;
}

/*
 * Return the length of the control character starting the character at s,
 * or 0 if it is not one. Covers C0, DEL and C1, the last both encoded as
 * UTF-8 and as a raw byte 0x80-0x9f outside a UTF-8 character, which a
 * terminal using an 8-bit encoding reads as C1.
 */
static size_t control_len(const char *s)
{
	unsigned char c = (unsigned char)s[0];

	if (c < 0x20 || c == 0x7f || (c >= 0x80 && c <= 0x9f))
		return 1;
	if (c == 0xc2 && (unsigned char)s[1] >= 0x80 &&
	    (unsigned char)s[1] <= 0x9f)
		return 2;
	return 0;
}

static bool has_control(const char *s)
{
	for (; *s; s += char_len(s))
		if (control_len(s))
			return true;
	return false;
}

/*
 * Print "cpath: subject: message" to stderr. The subject usually comes from
 * the command line or the filesystem, so control characters in it are
 * replaced to keep it from sending escape sequences to the terminal.
 */
static void report(const char *subject, const char *message)
{
	fputs("cpath: ", stderr);
	if (subject) {
		for (const char *s = subject; *s;) {
			size_t n = control_len(s);

			if (n) {
				fputc('?', stderr);
			} else {
				n = char_len(s);
				fwrite(s, 1, n, stderr);
			}
			s += n;
		}
		fputs(": ", stderr);
	}
	fprintf(stderr, "%s\n", message);
}

static int print(const char *s)
{
	if (fputs(s, stdout) == EOF || fflush(stdout) == EOF) {
		report("stdout", strerror(errno));
		return 1;
	}
	return 0;
}

static void *xmalloc(size_t size)
{
	void *p = malloc(size);

	if (!p) {
		report(NULL, strerror(ENOMEM));
		exit(1);
	}
	return p;
}

/* Join the first dirlen bytes of dir and name with exactly one slash. */
static char *join(const char *dir, size_t dirlen, const char *name)
{
	bool slash = dirlen > 0 && dir[dirlen - 1] == '/';
	size_t namelen = strlen(name);
	char *s = xmalloc(dirlen + !slash + namelen + 1);

	memcpy(s, dir, dirlen);
	if (!slash)
		s[dirlen++] = '/';
	memcpy(s + dirlen, name, namelen + 1);
	return s;
}

/*
 * Return the canonical absolute path of the entry named by arg, or NULL with
 * errno set. A symbolic link in the final component is the entry the user
 * named, so it is kept as is and only the directory containing it is
 * resolved. Everything else, including "..", is resolved by realpath(3).
 */
static char *resolve(const char *arg)
{
	struct stat st;

	if (lstat(arg, &st) != 0)
		return NULL;
	if (!S_ISLNK(st.st_mode))
		return realpath(arg, NULL);

	const char *slash = strrchr(arg, '/');
	const char *name = slash ? slash + 1 : arg;
	char *dir = slash ? strndup(arg, (size_t)(name - arg)) : strdup(".");
	if (!dir)
		return NULL;

	char *realdir = realpath(dir, NULL);
	free(dir);
	if (!realdir)
		return NULL;

	char *path = join(realdir, strlen(realdir), name);
	free(realdir);
	return path;
}

/*
 * Find an executable regular file in PATH. Relative entries, including the
 * empty entry that traditionally means ".", are skipped so that a tool is
 * never picked up from the current directory.
 */
static char *find_program(const char *name)
{
	const char *path = getenv("PATH");

	if (!path || !*path)
		path = DEFAULT_PATH;

	for (const char *dir = path;; dir++) {
		const char *end = strchrnul(dir, ':');

		if (*dir == '/') {
			char *file = join(dir, (size_t)(end - dir), name);
			struct stat st;

			if (stat(file, &st) == 0 && S_ISREG(st.st_mode) &&
			    access(file, X_OK) == 0)
				return file;
			free(file);
		}
		if (!*end)
			return NULL;
		dir = end;
	}
}

/*
 * Start a tool reading from the pipe end input. Its output goes to
 * /dev/null: the background process it leaves behind would otherwise hold
 * the caller's stdout and stderr open, and a command such as $(cpath file)
 * would hang until the clipboard changes owner.
 */
static int spawn(pid_t *pid, const char *file, char *const argv[], int input)
{
	posix_spawn_file_actions_t fa;
	int err = posix_spawn_file_actions_init(&fa);

	if (err)
		return err;
	if (!(err = posix_spawn_file_actions_adddup2(&fa, input, 0)) &&
	    !(err = posix_spawn_file_actions_addopen(&fa, 1, "/dev/null",
						     O_WRONLY, 0)) &&
	    !(err = posix_spawn_file_actions_adddup2(&fa, 1, 2)))
		err = posix_spawn(pid, file, &fa, NULL, argv, environ);
	posix_spawn_file_actions_destroy(&fa);
	return err;
}

static int write_all(int fd, const char *buf, size_t len)
{
	while (len > 0) {
		ssize_t n = write(fd, buf, len);

		if (n < 0) {
			if (errno == EINTR)
				continue;
			return -1;
		}
		buf += n;
		len -= (size_t)n;
	}
	return 0;
}

/*
 * Run a clipboard tool with text as its standard input. If it fails, say why
 * in msg.
 */
static bool run_tool(const char *file, char *const argv[], const char *text,
		     char *msg, size_t size)
{
	int fds[2];

	if (pipe2(fds, O_CLOEXEC) != 0) {
		snprintf(msg, size, "%s", strerror(errno));
		return false;
	}

	pid_t pid;
	int err = spawn(&pid, file, argv, fds[0]);
	close(fds[0]);
	if (err) {
		close(fds[1]);
		snprintf(msg, size, "%s", strerror(err));
		return false;
	}

	/* A tool that exits early is diagnosed by its status, not SIGPIPE. */
	signal(SIGPIPE, SIG_IGN);
	int write_err = write_all(fds[1], text, strlen(text)) ? errno : 0;
	close(fds[1]);

	int status;
	while (waitpid(pid, &status, 0) < 0) {
		if (errno != EINTR) {
			snprintf(msg, size, "%s", strerror(errno));
			return false;
		}
	}

	if (WIFSIGNALED(status))
		snprintf(msg, size, "killed by signal %d", WTERMSIG(status));
	else if (WEXITSTATUS(status) != 0)
		snprintf(msg, size, "exited with status %d",
			 WEXITSTATUS(status));
	else if (write_err)
		snprintf(msg, size, "%s", strerror(write_err));
	else
		return true;
	return false;
}

/*
 * Copy text through the terminal with an OSC 52 escape sequence. Terminals
 * do not reply, so success only means that the sequence was written.
 */
static bool copy_osc52(const char *text)
{
	static const char prefix[] = "\033]52;c;";
	static const char base64[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZ"
				     "abcdefghijklmnopqrstuvwxyz0123456789+/";
	size_t len = strlen(text);
	/* The prefix, 4 base64 characters per 3 bytes rounded up, and BEL. */
	size_t size = sizeof prefix - 1 + 4 * ((len + 2) / 3) + 1;
	char *buf = xmalloc(size);
	char *p = buf;

	memcpy(p, prefix, sizeof prefix - 1);
	p += sizeof prefix - 1;
	for (size_t i = 0; i < len; i += 3) {
		size_t n = len - i;
		unsigned long v = (unsigned long)(unsigned char)text[i] << 16;

		if (n > 1)
			v |= (unsigned long)(unsigned char)text[i + 1] << 8;
		if (n > 2)
			v |= (unsigned char)text[i + 2];
		*p++ = base64[v >> 18 & 63];
		*p++ = base64[v >> 12 & 63];
		*p++ = n > 1 ? base64[v >> 6 & 63] : '=';
		*p++ = n > 2 ? base64[v & 63] : '=';
	}
	*p++ = '\a';
	assert(p == buf + size);

	int fd = open("/dev/tty", O_WRONLY | O_NOCTTY | O_CLOEXEC);
	bool ok = fd >= 0 && write_all(fd, buf, size) == 0;
	if (!ok)
		report("/dev/tty", strerror(errno));
	if (fd >= 0)
		close(fd);
	free(buf);
	return ok;
}

/*
 * Copy text with the first tool that works. Only tools whose display is set
 * are tried, in order; a failure is reported only if none of them works.
 */
static bool copy(const char *text, bool osc52)
{
	char errors[NTOOLS][64];
	bool failed[NTOOLS] = {false};
	bool display = false, found = false;

	for (size_t i = 0; i < NTOOLS; i++) {
		const char *value = getenv(tools[i].display);

		if (!value || !*value)
			continue;
		display = true;

		char *file = find_program(tools[i].argv[0]);
		if (!file)
			continue;
		found = true;

		bool ok = run_tool(file, tools[i].argv, text, errors[i],
				   sizeof errors[i]);
		free(file);
		if (ok)
			return true;
		failed[i] = true;
	}

	if (found) {
		for (size_t i = 0; i < NTOOLS; i++)
			if (failed[i])
				report(tools[i].argv[0], errors[i]);
		return false;
	}
	if (display) {
		report(NULL, osc52 ? "no clipboard tool found (install "
				     "wl-clipboard, xclip or xsel; --osc52 "
				     "applies only when no display is set)"
				   : "no clipboard tool found "
				     "(install wl-clipboard, xclip or xsel)");
		return false;
	}
	if (osc52)
		return copy_osc52(text);
	report(NULL, "no display found (WAYLAND_DISPLAY and DISPLAY are unset; "
		     "use --osc52 to copy through the terminal)");
	return false;
}

/*
 * Make sure descriptors 0, 1 and 2 are open, so that nothing opened later,
 * such as the pipe to a clipboard tool, can take one of their numbers and
 * then receive diagnostics or be duplicated onto itself.
 */
static void open_standard_fds(void)
{
	int fd;

	do
		fd = open("/dev/null", O_RDWR | O_CLOEXEC);
	while (fd >= 0 && fd <= 2);
	if (fd > 2)
		close(fd);
}

int main(int argc, char *argv[])
{
	bool allow_control = false;
	bool osc52 = false;
	bool options = true;
	const char *arg = NULL;

	open_standard_fds();

	for (int i = 1; i < argc; i++) {
		const char *a = argv[i];

		if (options && a[0] == '-' && a[1] != '\0') {
			if (strcmp(a, "--") == 0) {
				options = false;
			} else if (strcmp(a, "-o") == 0 ||
				   strcmp(a, "--osc52") == 0) {
				osc52 = true;
			} else if (strcmp(a, "--allow-control-chars") == 0) {
				allow_control = true;
			} else if (strcmp(a, "-h") == 0 ||
				   strcmp(a, "--help") == 0) {
				return print(help);
			} else if (strcmp(a, "-V") == 0 ||
				   strcmp(a, "--version") == 0) {
				return print("cpath " VERSION "\n");
			} else {
				report(a, "unknown option");
				fputs(USAGE, stderr);
				return 2;
			}
		} else if (arg) {
			report(NULL, "too many arguments");
			fputs(USAGE, stderr);
			return 2;
		} else {
			arg = a;
		}
	}

	if (!arg)
		arg = ".";
	if (!*arg) {
		report(NULL, "empty path");
		return 1;
	}

	char *path = resolve(arg);
	if (!path) {
		report(arg, strerror(errno));
		return 1;
	}
	if (!allow_control && has_control(path)) {
		report(arg, "path contains control characters "
			    "(use --allow-control-chars to copy it)");
		free(path);
		return 1;
	}

	bool ok = copy(path, osc52);
	free(path);
	return ok ? 0 : 1;
}
