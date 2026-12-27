let usage = """
usage: cdeinstall build|install|uninstall|check|clean [options]
  --prefix=DIR            programs and libraries (default /usr/dt)
  --data-dir=DIR          types, app-defaults, icons, ... (default PREFIX)
  --config-dir=DIR        system configuration (default /etc/dt)
  --state-dir=DIR         logs and state (default /var/dt)
  --pam-dir=DIR           PAM services (default /etc/pam.d or PREFIX/etc/pam.d)
  --without-pam           do not install PAM services
  --languages=LIST        de_DE.UTF-8,fr_FR.UTF-8,... or all (C is always built)
  --misc-fixed            use the misc-fixed font aliases
  --utmp-file=FILE        utmp file for sessreg
  --wtmp-file=FILE        wtmp file for sessreg
  --wallpapers=all        install every wallpaper, not a selection
  --destdir=DIR           install under DIR (packaging)
  --build-dir=DIR         where to build (default SOURCE/cde-swift/build)
  --source=DIR            the repository (default: found from here)
  --static-swift          Linux: the Swift runtime inside every program, not
                          shared from PREFIX/lib (more disk and memory)
  --debug                 build the Swift programs without optimization
  --version               the version of the desktop

Environment: DESTDIR (as --destdir), CDE_SWIFT_FLAGS (more swift build flags)

"""
