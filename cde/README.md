CDE - The Common Destop Environment
===

In 2012, CDE was opensourced under the terms of the LGPL V2 license by
the Open Group.

You may reuse and redistribute this code under the terms of this
license. See the COPYING file for details.

# Downloading

Downloading this release:

CDE may be downloaded in source form from the Common Desktop
Environment website:

http://sourceforge.net/projects/cdesktopenv/

Or via git:

git clone git://git.code.sf.net/p/cdesktopenv/code CDE

The git repository will always be more up to date than the
downloadable tarballs we make available, so if you have problems,
please try the latest version from git master.

Note also that the master branch may be unstable, so your milage may
vary.

# Compiling

Complete build and installation instructions can be found on the CDE
wiki:

http://sourceforge.net/p/cdesktopenv/wiki/Home/

Please go there and read the appropriate section(s) for your OS (Linux
or FreeBSD/OpenBSD/NetBSD currently) prior to attmpting to build it.

There are a variety of dependencies that must be met, as well as
specific set up steps required to build, especially relating to
localization and locales.

Do not expect to just type 'make' and have it actually work without
meeting the prerequisites and following the correct steps as spelled
out on the wiki.

There are also a lot of other documents and information there that you
might find useful.

By default (`--enable-dtterm-setuid=auto`), installation attempts to make
`dtterm` setuid root when libutempter is unavailable. This attempt is best
effort. The setuid bit is applied only after changing ownership to root
succeeds. With libutempter, the default mode is `0755`.

Configure with `--disable-dtterm-setuid` to always install `dtterm` with mode
`0755`. On systems that need privileges for PTY setup or terminal login
accounting, this can limit functionality.

Configure with `--enable-dtterm-setuid` to require root ownership and mode
`4755` at installation, including in a `DESTDIR` staging tree. The install
fails if either operation fails. This explicitly grants `dtterm` elevated
privileges even when libutempter handles login accounting, increasing the
privileged code that must be trusted.

By default (`--enable-dtmail-setgid=auto`), installation attempts to assign
`dtmail` to the `mail` group and set mode `2755`. The mode is applied only
if changing the group succeeds. Failure of either operation is nonfatal,
including on systems without a `mail` group.

Configure with `--enable-dtmail-setgid` (or `--enable-dtmail-setgid=yes`)
to require both group ownership by `mail` and mode `2755`, including in
a `DESTDIR` staging tree. Installation fails if either operation fails.
This sets the group identity on execution, not the user identity.

Configure with `--disable-dtmail-setgid` (or `--enable-dtmail-setgid=no`)
to install `dtmail` with mode `0755` without changing its group. This
allows unprivileged package staging, with final ownership and permissions
assigned by the package metadata if required. Without setgid privileges,
functionality requiring access to protected mail resources may be limited.

Assuming you've met all of the requirements regarding packages needed
for the build, you can follow the standard autoconf method:

```
$ ./autogen.sh
$ ./configure
$ make
$ sudo make install
```

NOTE: BSD users must currently install and use gmake to compile, as
well as specify the location of the TCL libraries and headers.  So
the instructions for them would looke like:

```
$ ./autogen.sh
$ ./configure --with-tcl=/usr/local/lib/tcl8.6 MAKE="gmake"
$ gmake
$ sudo gmake install
```

Of course change to location of your TCL directory as needed for your
system.

### Selecting the X11 program directory

Pass `XBINDIR` to make when building and installing from a clean tree.
For example, NetBSD pkgsrc with modular X11 can use
`gmake XBINDIR=/usr/pkg/bin` and `gmake XBINDIR=/usr/pkg/bin install`.
Give the absolute runtime directory as it will appear in Xservers and in
unquoted shell commands. A staged install takes a separate `DESTDIR`.

This selects the server, xrdb, terminals and other X11 commands used by
dtlogin and its generated scripts. It also selects xrdb in dtimsstart
and dtsession, and the X11 directory used when DtSvc inserts CDE into
PATH. Without XBINDIR, these clients use the xrdb detected by configure
and DtSvc uses its containing directory. For dtlogin, omitting XBINDIR
preserves the platform defaults, including the separate Xorg and
OpenWindows locations on Solaris. Xconfig resources can override individual
programs. AIX keeps its xserverrc launcher and querykbd utility in their
platform locations.
Configure discovers X11 headers and libraries separately.

## Installing the dtterm terminfo entry

Ordinary installation copies `dtterm.ti` to CDE's configuration directory
(`/usr/dt/config` by default) without running `tic`. If your system already
provides `dtterm`, you can use that entry. For an explicit installation, run
`make install-terminfo` from the top-level build directory. This uses the
compiler's normal destination and may replace an existing entry there.
Installing to a system database requires write access to it. With ncurses,
the compiler may fall back to a personal database if the default is
unwritable.

Set `TIC=/path/to/tic` on the make command line to select the compiler.
For ncurses or the native Solaris or AIX compiler, set `TERMINFO` to
select an alternate database. Use a compiler compatible with the system
that will read the database.

For package staging with ncurses, set both `DESTDIR` and `TERMINFO`. Use
the database path as it will appear on the target system and create its
parent directory below `DESTDIR`. The staged database path must be unused.

```sh
mkdir -p "$pkgdir/usr/share"
make DESTDIR="$pkgdir" TERMINFO=/usr/share/terminfo install-terminfo
```

For other compilers and when updating a staged database that already
exists, use the platform's packaging tools with the installed
`dtterm.ti`. FreeBSD ports can use `USES=terminfo`. For native NetBSD,
compile to a separate file with `tic -o /path/to/dtterm.cdb dtterm.ti`
and consult `terminfo(5)` for how to make that database visible to
applications. NetBSD's `-o` takes a database filename.

### FreeBSD PAM authentication

FreeBSD builds with native PAM use the installed `dtlogin` and `dtsession`
policies (by default in `/usr/local/etc/pam.d`; override with
`--with-pam-dir`). Install `security/unix-selfauth-helper` before using
the default screen-lock policy. Its `unix-selfauth` PAM service enables
local password authentication for the calling account without making
`dtsession` setuid-root. The helper does not authenticate other local
accounts on behalf of an unprivileged session. Sites using a different
authentication backend can configure the native PAM service instead.

# Support

## Mailing list

https://lists.sourceforge.net/lists/listinfo/cdesktopenv-devel

## IRC

There is a CDE IRC channel on irc.libera.chat, channel #cde

## Patches welcome

Please see

https://sourceforge.net/p/cdesktopenv/wiki/Contributing%20to%20CDE/

for information on how to contribute.
