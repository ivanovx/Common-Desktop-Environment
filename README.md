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

Предлагам първо да пробваш написаното, а аз междувременно да направя етап 6. После етап 4.

Най-просто е с копие, което пази правата и датите на файловете:


cp -a ~/.dt/sessions ~/.dt/sessions.backup-$(date +%Y%m%d)
Ако искаш един архивен файл:


tar -czf ~/dt-sessions-$(date +%Y%m%d).tar.gz -C ~/.dt sessions
Връщане, ако нещо се обърка:

от копието: mv ~/.dt/sessions ~/.dt/sessions.broken && cp -a ~/.dt/sessions.backup-ДАТА ~/.dt/sessions
от архива: mv ~/.dt/sessions ~/.dt/sessions.broken && tar -xzf ~/dt-sessions-ДАТА.tar.gz -C ~/.dt

1. Проба на етапи 1–3 (ти, преди всичко останало)

Написахме около 3 000 реда, които още не са пускани с истински X сървър. Понеже dtsession-swift се инсталира и като dtsession, грешка там би развалила входа в десктопа. По-безопасно е първо да се пробва във вложен X сървър:

Архивирай ~/.dt/sessions.
Инсталирай Xephyr: sudo apt install xserver-xephyr.
Пусни Xephyr :2 -screen 1280x800 &, после DISPLAY=:2 dtsession-swift.
Провери:
дали тръгват палитрата, dtwm и панелът;
дали изходът записва ~/.dt/sessions/current;
дали при следващо пускане сесията се възстановява.
Мога да напиша кратък списък какво точно да се гледа и кои грешки да ми пратиш от лога.

2. Етап 6: защита при пробата (аз, докато ти пробваш)

Това са малки неща, без UI, които пазят от лоши случаи още при първите проби:

Заключване dtsession_running: втори dtsession на същия дисплей да не тръгва.
X грешки и загуба на дисплея: при грешка в X заявка да се пише в лога, а не да пада процесът. При загуба на дисплея — чист изход.
Резервен WM: ако dtwm-swift падне при старт, да тръгне C dtwm.
3. Етап 4: диалози и заключване на екрана (след пробата)

Това е най-голямата оставаща част:

Заключването на екрана с PAM през libs/pam-swift, със скрийнсейвъра и заключването при изтичане на времето.
Диалозите:
потвърждение при изход;
съобщения за грешки;
избор на сесия.
Тук имам нужда от теб за вида на диалозите и на заключения екран. Ще ги направя в стила на панела и на Launch менюто, освен ако не искаш да дадеш дизайн, както за екрана за вход.

4. Етапи 5, 7 и 8 (накрая)

Етап 5: XSMP мостът от C към Swift.
Етап 7: тестове в Xephyr.
Етап 8: махане на C пътя от Xsession и на C dtsession от SUBDIRS, след като потвърдиш, че всичко работи.
Ако си съгласен, започвам етап 6 сега. Искаш ли и списъка за пробата?




## MIGRATION 
Ето моята оценка. Броят е на редовете C/C++ код.

Вече имат Swift версия (C папката ще отпадне, щом Swift е готов)
dtwm (105k) → libs/motif
dtfile (87k) → dtfile-swift
dtpad (14k) → dtpad-swift
dtterm (11k) → dtterm-swift
dticon-for-remove → dticon-swift
dtsession (28k) → dtsession-swift
dtlogin (31k) → dtlogin-swift (готов; C програмите вече не се компилират)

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