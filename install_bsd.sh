pkg update
pkg install bdftopcf
pkg install libtool
pkg install opensp
pkg install autoconf automake libtool pkgconf gmake
pkg install -y \
  autoconf automake libtool git gmake gcc \
  ksh93 m4 ncompress patch bison flex opensp \
  xset xsetroot xauth xbitmaps font-util \
  xorg-fonts-100dpi xorg-fonts-75dpi \
  libXt libXmu libXft libXinerama libXpm libXrender \
  cairo librsvg2 \
  open-motif libXaw libX11 libXScrnSaver libtirpc \
  jpeg-turbo freetype2 \
  gmake autoconf automake libtool m4 pkgconf \
  git bison flex ncurses \
  libX11 libXt libXext libXmu libXp libXpm libXft libXinerama libXrandr libXrender libXcursor libXfixes \
  libICE libSM fontconfig freetype cairo pango \
  rpcgen

sysrc rpcbind_enable="YES"
service rpcbind start
service rpcbind status
