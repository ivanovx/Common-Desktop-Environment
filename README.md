# Common Desktop Environment

Version 0.0.209  
Author: Ivan Ivanov <me@ivanov.pro>  
Copyright (c) 2026 Ivan Ivanov

With special thanks to the creators of CDE, from the companies that made it in
the 1990s to The Open Group and the CDE project, who opened it in 2012 and keep
it alive: see [CONTRIBUTORS](CONTRIBUTORS).

CDE builds on Linux and FreeBSD; macOS is not supported. Install the
dependencies and libraries with the script for your system:

| System | Script | Package manager |
|---|---|---|
| Debian, Ubuntu | `sudo ./install_apt.sh` | apt |
| openSUSE/SUSE, Fedora, AlmaLinux, Rocky, RHEL | `sudo ./install_rpm.sh` | zypper, dnf (yum) |
| FreeBSD | `sudo ./install_freebsd.sh` | pkg |

`sudo ./install.sh` picks the right one by itself.

Swift 6.0 or newer is also needed. On Linux install it with
[swiftly](https://www.swift.org/install/linux/); on FreeBSD `install_freebsd.sh` installs the `swift6` package. Then:

```bash
cd cde-swift
./make.sh                 # build into build/root
sudo ./make.sh install    # install (prefix /usr/dt; ./make.sh --help for options)
```

| | apt | dnf / yum | zypper (SUSE) | FreeBSD pkg |
|---|---|---|---|---|
| X11 | libx11-dev libxext-dev libxpm-dev libsm-dev libice-dev | libX11-devel libXext-devel libXpm-devel libSM-devel libICE-devel | same as dnf | libX11 libXext libXpm libSM libICE |
| Graphics | libcairo2-dev librsvg2-dev libpango1.0-dev | cairo-devel librsvg2-devel pango-devel | cairo-devel librsvg-devel pango-devel | cairo librsvg2 pango |
| PAM, gencat, tic | libpam0g-dev libc-dev-bin ncurses-bin | pam-devel glibc-common ncurses | pam-devel glibc-devel ncurses-utils | base system |
| Session tools | ksh x11-xserver-utils x11-session-utils xauth rpcbind | ksh xrdb xset xsetroot sessreg xorg-x11-xauth rpcbind | ksh xrdb xset xsetroot sessreg xauth rpcbind | ksh xrdb xset xsetroot sessreg xauth |
| Fonts | xfonts-base xfonts-100dpi xfonts-75dpi | xorg-x11-fonts-misc/-75dpi/-100dpi | xorg-x11-fonts | xorg-fonts-100dpi xorg-fonts-75dpi |
