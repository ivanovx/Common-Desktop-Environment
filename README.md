```
sudo apt update
sudo apt install -y \
  autoconf automake libtool git build-essential g++ \
  ksh m4 ncompress patch bison flex opensp \
  rpcbind x11-xserver-utils xbitmaps x11proto-fonts-dev \
  xfonts-100dpi xfonts-75dpi xfonts-100dpi-transcoded xfonts-75dpi-transcoded \
  libxt-dev libxmu-dev libxft-dev libxinerama-dev libxpm-dev libxrender-dev \
  libcairo2-dev librsvg2-dev \
  libmotif-dev libxaw7-dev libx11-dev libxss-dev libtirpc-dev \
  libjpeg62-turbo-dev libfreetype6-dev libssl-dev tcl-dev liblmdb-dev libcrypt-dev
sudo systemctl enable --now rpcbind
systemctl status rpcbind
```
