# Updated by release-please: see Releasing in CONTRIBUTING.md.
# x-release-please-start-version
VERSION = 0.1.1
# x-release-please-end

PREFIX = /usr/local
BINDIR = $(PREFIX)/bin
MANDIR = $(PREFIX)/share/man

CFLAGS ?= -O2 -fstack-protector-strong -fPIE
CPPFLAGS ?= -D_FORTIFY_SOURCE=3
LDFLAGS ?= -pie -Wl,-z,relro,-z,now

WARNINGS = -Wall -Wextra -Wpedantic -Wshadow -Wconversion -Wstrict-prototypes

all: cpath

cpath: cpath.c Makefile
	$(CC) -std=c11 $(WARNINGS) $(CFLAGS) $(CPPFLAGS) -DVERSION='"$(VERSION)"' \
		$(LDFLAGS) -o $@ cpath.c

test: cpath
	sh tests/test.sh ./cpath

lint:
	clang-format --dry-run --Werror cpath.c
	shellcheck tests/*.sh
	mandoc -Tlint -Wwarning cpath.1

dist:
	git archive --format=tar --prefix=cpath-$(VERSION)/ HEAD | \
		gzip -n >cpath-$(VERSION).tar.gz

install: cpath
	install -Dm755 cpath $(DESTDIR)$(BINDIR)/cpath
	install -Dm644 cpath.1 $(DESTDIR)$(MANDIR)/man1/cpath.1

uninstall:
	rm -f $(DESTDIR)$(BINDIR)/cpath $(DESTDIR)$(MANDIR)/man1/cpath.1

clean:
	rm -f cpath cpath-*.tar.gz

.PHONY: all test lint dist install uninstall clean
