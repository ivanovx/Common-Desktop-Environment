CDE builds on Linux and FreeBSD; macOS is not supported. `install.sh`
installs the dependencies with the system's package manager: apt (Debian,
Ubuntu), dnf or yum (Fedora, RHEL and its rebuilds) or pkg (FreeBSD).

```bash
sudo ./install.sh
```

Swift 5.9 or newer is also needed. On Linux `./swift.sh` installs it with
swiftly; on FreeBSD `install.sh` installs the `swift` package. Then:

```bash
cd cde
./make.sh                 # build into build/root
sudo ./make.sh install    # install (prefix /usr/dt; ./make.sh --help for options)
```

| | apt | dnf / yum | FreeBSD pkg |
|---|---|---|---|
| X11 | libx11-dev libxt-dev libxext-dev libxpm-dev libsm-dev libice-dev | libX11-devel libXt-devel libXext-devel libXpm-devel libSM-devel libICE-devel | libX11 libXt libXext libXpm libSM libICE |
| Motif | libmotif-dev | motif-devel | open-motif |
| Graphics | libcairo2-dev librsvg2-dev libpango1.0-dev | cairo-devel librsvg2-devel pango-devel | cairo librsvg2 pango |
| PAM, gencat, tic | libpam0g-dev libc-dev-bin ncurses-bin | pam-devel glibc-common ncurses | base system |
| Session tools | ksh x11-xserver-utils x11-session-utils xauth rpcbind | ksh xrdb xset xsetroot sessreg xorg-x11-xauth rpcbind | ksh xrdb xset xsetroot sessreg xauth |
