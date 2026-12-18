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

## MIGRATION 
Ето моята оценка. Броят е на редовете C/C++ код.

Вече имат Swift версия (C папката ще отпадне, щом Swift е готов)
dtwm (105k) → libs/motif
dtfile (87k) → dtfile-swift
dtpad (14k) → dtpad-swift
dtterm (11k) → dtterm-swift
dticon-for-remove → dticon-swift
dtsession (28k) → dtsession-swift
dtlogin (31k) → dtlogin-swift

### Заслужават пренаписване (по приоритет)
dtstyle (25k)- Style Manager: цветове, шрифтове, фон, мишка, клавиатура, звук, скрийнсейвър, поведение на прозорците. Той е най-важният. Пряко е свързан с цветовия сървър, който пиша сега, и с етапа „цветове на панела, прозорци, бутони, десктоп“. Без него потребителят няма как да настрои десктопа.

dtexe, dtaction (около 3k общо): изпълняват действията (actions), които ползват панелът, dtfile и менюто. Малки са, а без тях стоят C зависимости.

dtsearchpath (4,5k): подготвя пътищата за търсене (DTDATABASESEARCHPATH и другите), които Xsession задава при всеки 
вход. Малък е и е нужен на всяка сесия.

dtscreen (3,9k): скрийнсейвърите. Трябва за етап 4 на dtsession (заключване на екрана).

dtcalc (16k): калкулатор. Простичка и самостоятелна програма, лесна за пренаписване.

dtcm (88k): календар. Полезен е, но е голям, защото има собствен сървър (rpc.cmsd) и формат на данните. По-добре да е по-късно и опростен, например с iCalendar файлове.

dtcreate (17k): редактор за създаване на действия. Средна полза, по-късно.

dthello (1,4k): екранът след вход. Или кратко пренаписване в стила на новия вход, или да отпадне.


### Не си заслужават (по-добре да се махнат или заменят)
dtappbuilder (219k): GUI конструктор, който генерира Motif C код. Безсмислен е за Swift проект.

dtksh (216k): ksh93 с Motif. Остарял е, а нищо от новите програми не го ползва.

dtinfo, dthelp, dtdocbook, dtsr (около 185k): помощната система върху SGML/DocBook. По-добре малък нов преглед на помощта (HTML или Markdown), отколкото пренаписване.

dtprintinfo, dtpdm, dtpdmd (около 36k): стоят върху Xprint, който вече не съществува. Печатът днес е през CUPS.

dtudcfonted, dtudcexch (около 53k): редактор на собствени растерни символи (за азиатски шрифтове). Остарели са.

dtimsstart (8,7k): пуска методите за въвеждане. Днес това го правят ibus и fcitx, стига кратък скрипт.

dtmail-for-remove, dsdm-for-remove: вече си ги отбелязал за махане.
ttsnoop (1,6k): графичен дебъгер за ToolTalk. Може да остане или да отпадне. Ако потрябва, е лесно да се направи по-късно върху tt-swift.
Данни и скриптове, не се пренаписват

icons, palettes, types, tttypes, fontaliases, localized, util, dtconfig, dtopen, dtappintegrate, dtprintegrate, dtdbcache, dtdspmsg (последните два са мънички помощни програми).

```
Моята препоръка: първо довършваме dtsession, като започнем от цветовия сървър, после dtstyle, после dtexec/dtaction и dtsearchpath. С тях сесията, настройките и стартирането на програми стават изцяло на Swift. От „не си заслужават“ можем да махнем около 550k реда.
```