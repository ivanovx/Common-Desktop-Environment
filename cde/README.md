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

The desktop is written in Swift. The programs and libraries are the one
Swift package in `../cde-swift/`, and so is the build; this directory holds
the data they install (icons, palettes, types, session files, translations,
help sources). There is no configure step:

```
$ cd ../cde-swift
$ ./make.sh                   # build into cde-swift/build/root
$ ./make.sh check             # run the tests
$ sudo ./make.sh install      # copy cde-swift/build/root onto the system
```

`./make.sh` builds `cdeinstall` (`Sources/Tools/dtbuild`) and runs it.
`./make.sh --help` lists the options. The ones configure had:

| Option | Default |
|---|---|
| `--prefix=DIR` | `/usr/dt` |
| `--data-dir=DIR` | the prefix |
| `--config-dir=DIR` | `/etc/dt` |
| `--state-dir=DIR` | `/var/dt` |
| `--pam-dir=DIR`, `--without-pam` | `/etc/pam.d` for `/usr` and `/usr/local`, else `PREFIX/etc/pam.d` |
| `--languages=de_DE.UTF-8,...` or `all` | only `C` |
| `--misc-fixed`, `--utmp-file=FILE`, `--wtmp-file=FILE` | |
| `--wallpapers=all` | a selection of 20 (all of them are about 700 MB) |
| `--destdir=DIR` (or `DESTDIR`) | `/` |

Run `install` with the same options as the build: then it copies the tree
as it is and needs no Swift. `./make.sh uninstall` removes what was
installed, and `./make.sh clean` removes `cde-swift/build`.

Needed for the build:
- Swift 5.9 or newer. On Linux the programs are linked with Swift's static
  runtime, so they do not depend on the toolchain.
- The X11, Xt, Motif, Xpm, Xext, SM/ICE, Cairo, Pango, librsvg and PAM
  development files.
- `gencat`, for the message catalogs.

At run time the session scripts use `ksh` and `xrdb`, and `tic`
installs the dtterm terminal description. Add flags for headers and
libraries in other places with
`CDE_SWIFT_FLAGS="-Xcc -I/opt/include -Xlinker -L/opt/lib"`.

The templates (`*.src`) are run through `dtcpp`, the Swift port of tradcpp,
and the translations are merged in by `dtmerge`. Both are in
`../cde-swift/Sources/Tools/dtbuild`. `../cde-swift/build/contrib/` gets the service files
(`dtlogin` rc scripts, systemd unit, `cde.desktop`) for
packagers. The SGML help volumes and guides of the C release (`doc/`) were
removed with the tools that built them (dthelptag, dtdocbook, dtinfogen); they
are in the git history.

What the installed programs are, and how each one differs from the C
program it replaced, is in the README of each package. Two examples are
`../programs/dtsession-swift/README.md` and `../programs/dtcm-swift/README.md`.

# Support

## Mailing list

https://lists.sourceforge.net/lists/listinfo/cdesktopenv-devel

## IRC

There is a CDE IRC channel on irc.libera.chat, channel #cde

## Patches welcome

Please see

https://sourceforge.net/p/cdesktopenv/wiki/Contributing%20to%20CDE/

for information on how to contribute.









