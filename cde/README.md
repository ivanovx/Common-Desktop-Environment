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

Assuming you've met all of the requirements regarding packages needed
for the build, you can follow the standard autoconf method:

```
$ ./autogen.sh
$ ./configure
$ make
$ sudo make install
```

The build requires Swift 5.9 or newer and the Swift packages in the sibling
`../programs/` and `../libs/` directories (including `../libs/motif`). The normal top-level `make` builds these
Swift products along with the CDE programs: `dtfile`, `dtfile_copy`, `dtpad`,
`dtpanel`, `dticon-swift`, `dtwm-swift`, `mwm-swift`, `dtsession-swift`,
`dtlogin-swift`, `dtgreet-swift`, `dtchooser-swift`,
`ttsession-swift`, and `libpam-swift.so`. `make install` installs them too.
The `ttsession-swift` and `libpam-swift.so` products use separate names and
paths; the original ToolTalk and PAM implementations remain installed for
side-by-side testing. Run `./autogen.sh` after changing Autotools inputs, then
`./configure` and `make`; `make install` can also build missing Swift products
before installing. Staged installs with `DESTDIR` are supported. On Linux,
Swift's static runtime libraries are required
at build time so the installed executables do not depend on the builder's
private Swift toolchain. The Swift window managers are installed as the default `dtwm` and `mwm`
commands, with `dtwm-swift` and `mwm-swift` aliases. Legacy C `dtwm`/`mwm`
sources remain for reference but are excluded from the default `make` and
`make install` path. The default `dtsession-swift`
prefers `dtwm-swift`; to use C
`dtsession` with it, set `Dtsession*wmStartupCommand` to the installed
`dtwm-swift` path. Both session managers disable the duplicate built-in panel
and start `dtpanel` after Swift `dtwm` sends its CDE-ready notification.
Swift `dtwm` also implements `.mwmrc` `f.exit_session` and `f.lock_display`
requests through `_DT_SM_WM_PROTOCOL`; C `dtsession` handles both. Swift
`dtsession` handles exit requests, while its display-lock UI is still pending.
The Swift session manager is installed as both `dtsession-swift` and the default
`dtsession` command. CDE login starts `dtsession-swift` by default; set
`DTSESSION_IMPLEMENTATION=c` in `~/.dtprofile` to select the C implementation.
If the Swift executable is missing, login falls back to C `dtsession`. Named
session requests (`-session`) are passed to whichever one starts. The login also
starts `ttsession-swift`; `TTSESSION_IMPLEMENTATION=c` in `~/.dtprofile` selects
the C ToolTalk server.

The login manager (`dtlogin`), its login screen (`dtgreet`) and the XDMCP chooser
(`dtchooser`) are the Swift programs of `../programs/dtlogin-swift`. They check
users through `../libs/pam-swift`, with the service file `dtlogin` that
`make install` puts in the PAM configuration directory. The C programs are built
only on request: `make -C programs/dtlogin dtlogin dtgreet dtchooser`.

The Swift session manager does not yet include the CDE lock/logout
UI or all legacy startup behavior; see `../programs/dtsession-swift/README.md`.
`make install` also installs `config/dtsession-swift.resources` with the Swift
window-manager, panel, and ready-timeout defaults. User values in X resources
override these factory defaults. `Xsession` exports `DT_CONFIG_PATH`; Swift
`dtwm`/`mwm` loads the installed locale-specific `sys.dtwmrc`/`sys.mwmrc` and
then the administrator configuration, followed by the user `~/.mwmrc`.

The installed `dtfile` command is the Swift file manager: CDE's `OpenFolder`,
`DtfileHome`, and Trash actions resolve to it, and the panel launches it for
directory-open requests. Its windows carry `WM_CLASS=Dtfile`, so the selected
C or Swift window manager manages them as ordinary application windows. A
desktop entry is installed for `inode/directory`; outside CDE you can select it
as the preferred handler with `xdg-mime default dtfile.desktop inode/directory`.

For example, add this resource to `~/.Xdefaults`, using your CDE prefix:

```text
Dtsession*wmStartupCommand: /usr/dt/bin/dtwm-swift
```

Run `make check` to execute the unit tests for all three Swift replacements.
The tests can also be run directly with `swift test` in the package directories
under `../programs/dtfile-swift`, `../programs/dtpad-swift`, and
`../programs/dtpanel-swift`.

These are simplified ports, not feature-complete replacements. In particular,
ToolTalk, session restoration, drag and drop, and international text input have
limitations; see the READMEs in `../ude/dtfile-swift`, `../ude/dtpad-swift`,
and `../ude/dtpanel-swift` before deployment.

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

# Support

## Mailing list

https://lists.sourceforge.net/lists/listinfo/cdesktopenv-devel

## IRC

There is a CDE IRC channel on irc.libera.chat, channel #cde

## Patches welcome

Please see

https://sourceforge.net/p/cdesktopenv/wiki/Contributing%20to%20CDE/

for information on how to contribute.









