```bash
sudo apt update
sudo apt install -y \
  git build-essential \
  ksh m4 ncompress patch bison flex opensp \
  rpcbind x11-xserver-utils xbitmaps x11proto-fonts-dev \
  xfonts-100dpi xfonts-75dpi xfonts-100dpi-transcoded xfonts-75dpi-transcoded \
  libxt-dev libxmu-dev libxft-dev libxinerama-dev libxpm-dev libxrender-dev \
  libcairo2-dev librsvg2-dev \
  libmotif-dev libxaw7-dev libx11-dev libxss-dev libtirpc-dev \
  libjpeg62-turbo-dev libfreetype6-dev libssl-dev libcrypt-dev \
  libpango1.0-dev libpam0g-dev libsm-dev libice-dev libxext-dev x11-session-utils
sudo systemctl enable --now rpcbind
systemctl status rpcbind
```
Swift 5.9 or newer is also needed (`./swift.sh` installs it with swiftly). Then:

```bash
cd cde
./make.sh                 # build into build/root
sudo ./make.sh install    # install (prefix /usr/dt; ./make.sh --help for options)
```
