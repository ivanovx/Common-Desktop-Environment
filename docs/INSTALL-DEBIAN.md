# Инсталиране на CDE върху минимален Debian

Това ръководство описва изграждане от сорс код и добавяне на CDE като графична сесия в минимална инсталация на Debian. То е съобразено с текущия build на хранилището: `make` компилира CDE компонентите и мигрираните Swift пакети, а `make install` ги инсталира.

> **Състояние на миграцията:** това е хибридна среда. Swift версиите на `dtfile`, `dtpad`, `dtterm`, `dticon`, `dtpanel`, `dtsession`, `dtwm` и `mwm` се включват в интегрирания build. Някои други CDE инструменти и услуги, включително части от login/session инфраструктурата и ToolTalk, все още са на C. Swift `dtsession` също няма пълния набор от legacy функции. Запазете работеща TTY сесия и не премахвайте другия си login manager, докато CDE не е проверена на машината.

Командите по-долу са за Debian 12/13, x86_64 или aarch64. Ако използвате друга версия или архитектура, сверете имената на пакетите и Swift toolchain-а с официалните инструкции.

## 1. Инсталиране на системните зависимости

Влезте в Debian с обикновения си потребител. `sudo` се използва само за системни пакети и инсталация.

```sh
sudo apt update
sudo apt install -y \
  build-essential g++ git autoconf automake libtool pkg-config \
  ksh m4 ncompress patch bison flex opensp perl \
  locales-all x11proto-fonts-dev \
  binutils-gold libcurl4-openssl-dev libedit-dev libicu-dev \
  libncurses-dev libpython3-dev libsqlite3-dev libxml2-dev uuid-dev tzdata \
  libx11-dev libxt-dev libxmu-dev libxft-dev libxinerama-dev \
  libxpm-dev libxrender-dev libxaw7-dev libxss-dev libtirpc-dev \
  libmotif-dev libjpeg62-turbo-dev libfreetype6-dev libssl-dev \
  libcrypt-dev libpam0g-dev libice-dev libsm-dev \
  libcairo2-dev librsvg2-dev libpango1.0-dev \
  xserver-xorg xinit x11-xserver-utils xbitmaps \
  xfonts-base xfonts-100dpi xfonts-75dpi \
  xfonts-100dpi-transcoded xfonts-75dpi-transcoded \
  fonts-dejavu-core dbus-x11 rpcbind
```

При Debian 13 инсталирайте и `libstdc++-14-dev`, ако Swift install страницата за избраната версия го посочва:

```sh
sudo apt install libstdc++-14-dev
```

Проверете актуалните зависимости за конкретния Debian release в [официалната страница за Swift на Debian](https://www.swift.org/install/linux/debian/).

За ползване на legacy ToolTalk RPC услугите включете `rpcbind`:

```sh
sudo systemctl enable --now rpcbind
systemctl status rpcbind --no-pager
```

## 2. Инсталиране на Swift

Инсталирайте официален Swift toolchain, съвместим с Debian версията и архитектурата ви. Използвайте Swift.org — чрез Swiftly или официалния tarball — и следвайте инструкциите там за проверка на изтегления архив и настройка на `PATH`.

```sh
swift --version
```

Уверете се, че тази команда работи и в терминала, от който ще пускате `./configure`. Конфигурацията запомня намерения Swift изпълним файл за последващия build.

## 3. Изтегляне и компилиране

Ако още нямате checkout на проекта, изтеглете го:

```sh
git clone https://github.com/ivanovx/Common-Desktop-Environment.git
```

Отворете директорията на checkout-а и преминете в `cde`:

```sh
cd ~/Common-Desktop-Environment/cde
./autogen.sh
./configure \
  --prefix=/usr/dt \
  --with-cde-data-dir=/usr/dt \
  --with-cde-config-dir=/etc/dt \
  --with-cde-state-dir=/var/dt
bash -o pipefail -c 'make -j"$(nproc)" 2>&1 | tee "$HOME/cde-build.log"'
```

`make` изгражда CDE и Swift компонентите, включени в `cde/programs/Makefile.am`, включително Swift window manager от `../cde-swift/Sources/Platform/CDEMotifBridge` и Swift библиотеките от `../libs`. Изходът се записва в `~/cde-build.log`, а `pipefail` запазва кода за грешка от `make`.

След успешен build инсталирайте:

```sh
sudo make install
```

При тази конфигурация изпълнимите файлове се поставят под `/usr/dt/bin`, CDE данните под `/usr/dt`, системните настройки под `/etc/dt`, а runtime данните под `/var/dt`. Swift версиите се инсталират и под стандартните им CDE имена, така че CDE командите да могат да ги стартират.

Проверете ключовите файлове:

```sh
test -x /usr/dt/bin/Xsession
test -x /usr/dt/bin/dtsession-swift
test -x /usr/dt/bin/dtwm-swift
test -x /usr/dt/bin/mwm-swift
test -x /usr/dt/bin/dtpanel
test -x /usr/dt/bin/dtfile
test -x /usr/dt/bin/dtpad
test -x /usr/dt/bin/dtterm
```

## 4. Първо стартиране от текстова конзола

Първо тествайте сесията от TTY, без да сменяте системния login manager. Излезте от графичната сесия или отворете TTY с `Ctrl+Alt+F3`, влезте със своя потребител и подгответе `~/.xinitrc`:

```sh
cat > ~/.xinitrc <<'EOF'
#!/bin/sh
exec /usr/dt/bin/Xsession
EOF
chmod 700 ~/.xinitrc
startx
```

При нормално стартиране CDE `Xsession` избира `dtsession-swift`, който по подразбиране предпочита `dtwm-swift`; сесията стартира и `dtpanel`. Ако дисплеят стане черен или заседне, върнете се към TTY с `Ctrl+Alt+F3`, запишете логовете и спрете X сесията от там. Полезни логове:

```sh
tail -n 200 ~/.dt/startlog ~/.dt/errorlog
ps -eo pid,ppid,stat,etime,args | grep -E 'dtsession|dtwm|dtpanel|dtfile|dtterm|ttsession' | grep -v grep
```

За да отмените `startx` настройката:

```sh
mv ~/.xinitrc ~/.xinitrc.cde-test
```

## 5. Добавяне към login manager

След като `startx` работи, може да добавите CDE като избираема сесия за display manager. Ако минималната Debian инсталация няма графичен login manager, инсталирайте LightDM:

```sh
sudo apt install lightdm lightdm-gtk-greeter
```

Ако инсталаторът попита кой display manager да бъде default, изберете LightDM. После създайте session entry:

```sh
sudo install -d /usr/share/xsessions
sudo tee /usr/share/xsessions/cde.desktop >/dev/null <<'EOF'
[Desktop Entry]
Name=Common Desktop Environment
Comment=CDE session from source
Exec=/usr/dt/bin/Xsession
TryExec=/usr/dt/bin/Xsession
Type=Application
DesktopNames=CDE
EOF
```

Излезте от текущата сесия и изберете **Common Desktop Environment** от списъка със сесии на екрана за вход. При други display manager-и мястото за session `.desktop` файлове или начинът за избиране може да се различава. Debian поддържа старт както през `startx`, така и през display manager; LightDM показва сесиите от `/usr/share/xsessions`.

Запазете съществуващата сесия като алтернатива. Не я премахвайте, докато CDE не е стартирала и не сте проверили изход, повторен вход, отваряне/затваряне на прозорци, панела и терминала.

## 6. Избор на Swift или legacy компоненти

Swift `dtsession` е стандартният избор в CDE `Xsession`. За тестов fallback към C версията може да добавите в `~/.dtprofile`:

```sh
DTSESSION_IMPLEMENTATION=c; export DTSESSION_IMPLEMENTATION
```

Изтрийте този ред или задайте `DTSESSION_IMPLEMENTATION=swift`, за да се върнете към Swift сесията. Отделни CDE ресурси могат да зададат `Dtsession*wmStartupCommand`, например:

```text
Dtsession*wmStartupCommand: /usr/dt/bin/dtwm-swift
```

За първоначална диагностика оставете съществуващите legacy инструменти и services инсталирани. Не всички програми и протоколи на CDE са пренесени на Swift.

## 7. Често срещани проблеми

- **`swift: command not found`:** настройте `PATH` преди `./configure` и проверете `swift --version`. След това повторете `./configure`.
- **`librsvg/rsvg.h` липсва:** инсталирайте `librsvg2-dev`, после повторете `make`.
- **X не се стартира:** проверете `/var/log/Xorg.0.log` (ако е наличен), `~/.local/share/xorg/` и дали Xorg, `xinit` и видео драйверът са инсталирани.
- **Черно/замръзнало CDE:** върнете се към TTY, запазете `~/.dt/startlog` и `~/.dt/errorlog`, както и изхода от `ps`; не стартирайте втори X сървър със същия display номер.
- **Липсва панел или икони:** проверете дали `/usr/dt/bin/dtpanel` съществува и дали CDE data path е `/usr/dt`; проверете и `.desktop` файловете в `/usr/share/applications`.
- **`make install` се проваля при Swift build:** първо изпълнете `make` като обикновения потребител и се уверете, че `.built` е актуален; след това повторете `sudo make install`.

## Източници и допълнителна информация

- Официални инструкции за [Swift върху Debian](https://www.swift.org/install/linux/debian/) и [Swift Linux toolchain](https://www.swift.org/install/linux/tarball/).
- Debian Wiki: [Xinitrc](https://wiki.debian.org/Xinitrc), [Xorg](https://wiki.debian.org/Xorg) и [Xsession](https://wiki.debian.org/Xsession/).
- LightDM: [избор на default session](https://wiki.freedesktop.org/Software/LightDM/CommonConfiguration/#changing-the-default-session).
- [CDE README](README.md), [Swift dtsession бележки](../cde-swift/Sources/Apps/dtsession/README.md) и [списъкът с оставаща миграция](MIGRATION_ROADMAP.md).
