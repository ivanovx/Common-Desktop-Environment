# CDE под FreeBSD: какво трябва да се направи

Състояние към 27.12.2026: списъкът е направен чрез преглед на кода на `cde-swift`. Последните промени не са компилирани и пускани на FreeBSD.

**[x] тук значи: кодът е написан и на Debian се компилира и минава тестовете. На FreeBSD още не е пробвано нищо от списъка.** Частите само за FreeBSD (`#if os(FreeBSD)`, `__FreeBSD__`) не са компилирани никъде.

 Предположенията са отбелязани като „да се провери“. Пътищата са спрямо `cde-swift/`, освен ако не пише друго.

Ред на работа: 0 → 1 → 2, после пробен вход на FreeBSD, накрая 3 и 4.

## 0. Първо: да се компилира

- [ ] `sudo ./install_freebsd.sh`, после `cd cde-swift && ./make.sh`
- [ ] `./make.sh check` (на Debian минават всички 631 теста)
- [ ] Да се запишат версиите на FreeBSD и Swift, с които е пробвано

Кодът в `#if !os(Linux)` не се компилира на Debian, затова грешка в него се вижда едва тук.

## 1. Вход в системата

- [x] **Проверка на паролата.** Кодът отваря `libcrypt.so.1`, `libcrypt.so.2` и `libcrypt.so`, а библиотеката на FreeBSD е `libcrypt.so.5`. Ако общото име `libcrypt.so` липсва, верните пароли се отказват. Да се добави `libcrypt.so.5` и на двете места:
  - `Sources/Platform/CDEAuth/PAMCore/PAMUnixModule.swift` (`PasswordHash.symbol`)
  - `Sources/Apps/dtlogin/DtLoginCore/SystemAuth.swift` (`SystemLibc.crypt`)
  **Направено.**
- [x] **Аварийна сесия.** `failsafeClient` е `/usr/bin/xterm`, а на FreeBSD е `/usr/local/bin/xterm`: `Sources/Apps/dtlogin/DtLoginCore/ResourceDefaults.swift`. `xterm` да се добави и в `install_freebsd.sh`.
  **Направено; `Xconfig` пуска `Xfailsafe`, който вече ползва `/usr/local/bin`.**
- [x] **Име на сесията.** Никъде не се извиква `setlogin()`, затова `getlogin()` може да върне друг потребител. Името важи за цялата сесия на процеса, а сега детето прави само `setpgid`. Значи първо `setsid()`, после `setlogin()`, докато процесът още е root: `SessionController+Session.swift`, `startClient`.
  **Направено: `Sources/CShim/CLogin/shim.h`.**
- [x] **Ограничения от `login.conf`.** Да се прилагат с `setusercontext()` (ресурси, umask, приоритет) преди смяната на потребителя. Групите вече са зададени от `LoginSession.open()` и не бива да се губят.
  **Направено на същото място.**
- [x] **Смяна на парола.** Вграденият PAM модул записва в `/etc/shadow`, а FreeBSD пази паролите в `master.passwd`. Да се записва чрез `pw(8)` или `pam_unix` на системата, а дотогава да се отказва с ясно съобщение: `PAMUnixModule.swift`, `changePassword`.
  **Направено чрез `pw usermod -H 0`; спазва и `passwordtime` от `login.conf`.**
- [x] **Изтекла парола.** `pw_change` не се проверява (`Sources/CShim/CPAM/include/CPAM.h`), така че изтекла парола още пуска потребителя.
  **Направено. Показва и предупреждение 14 дни по-рано.**
- [x] **PAM модули.** Да се провери дали `/etc/pam.d/dtlogin` и `dtsession` работят с вградените модули. Модулите на OpenPAM не бива да се зареждат в `PAMCore`: вътрешните им структури са различни.
  **Направено: на FreeBSD `PAMCore` ползва само вградените модули, а `pam_pwauth_suid.so` вече не се вписва.**
- [x] **Скрипт за стартиране** (`cde/contrib/rc/freebsd/dtlogin.in`). Изисква `hald`, който вече не се поддържа, както и `moused` и `rpcbind`. Да остане само нужното и да се провери `service dtlogin start/stop/status`.
  **Пренаписан с `daemon(8)`; изисква само `LOGIN` и `dbus`.**

## 2. Файлове в `/usr/local`

На FreeBSD пакетите се инсталират в `/usr/local`, а тези места търсят само в `/usr` и `/etc`. Най-добре е пътищата да се съберат в един модул в `Core` и всички да ги вземат оттам, вместо да се добавя `#if` във всеки файл.

| Какво | Къде да се търси | Файл | Последица сега |
|---|---|---|---|
| [x] XDG настройки и автоматично пускане | `/usr/local/etc/xdg` | `Core/CDEFreedesktop/BaseDirectories.swift` | Програмите за автоматично пускане от пакетите не тръгват |
| [x] Икони | `/usr/local/share/pixmaps` | `Kits/MotifDesktop/DesktopIconCache.swift` | Липсват икони на приложения |
| [x] Имена на цветове | `/usr/local/share/X11/rgb.txt` | `Kits/DtPanelCore/Icons.swift`, `Apps/dticon/DTIcon/IconDocument.swift` | XPM икони с имена на цветове излизат с грешни цветове |
| [x] `app-defaults` | `/usr/local/lib/X11/app-defaults`, `/usr/local/share/X11/app-defaults` | `Core/DtwmCore/Mwm/MwmResourceSourceLoader.swift` (2 места) | Настройките на `mwm`/`dtwm` оттам не се четат |
| [x] X bitmap файлове | `/usr/local/include/X11/bitmaps` | `Apps/dtwm/Dtwm/Icons/IconBitmapCache.swift` | Не се намират bitmap файлове без пълен път |
| [x] Qt тема | `/usr/local/lib/qt5/plugins`, `/usr/local/lib/qt6/plugins` | `Apps/dtsession/DtSessionSwift/ToolkitEnvironment.swift` | Qt програмите не следват темата |

Направено: всички пътища са в `Sources/Core/CDESystemPaths/SystemPaths.swift`. Точните папки да се потвърдят на машината с `pkg which` или `find /usr/local`.

## 3. Памет и сигурност

- [x] **Връщане на паметта.** `ProcessMemory.limitArenas()` и `trim()` работят само с glibc (`Platform/CDEMotifBridge/MotifGraphics/ProcessMemory.swift`). FreeBSD ползва jemalloc: `trim()` може да стане с `mallctl("arena.<всички>.purge")`. Броят на арените се задава само при старт (`MALLOC_CONF`), затова първо да се измери дали има нужда. **`trim()` е направен. Арените да се измерят.**
- [x] **`dtterm`** задава `mallopt` отделно в своя `main.swift`; да мине през същия код. **Направено.**
- [x] **Екран за вход.** Core файловете са забранени, но `prctl` няма на FreeBSD и друг процес на същия потребител може да чете паметта му. Да се ползва `procctl` с `PROC_TRACE_CTL`: `Apps/dtlogin/DtGreetUI/GreeterApp.swift`. **Направено.**
- [ ] **Нишки.** `BackgroundWork` избягва общите опашки, защото на Linux libdispatch оставя нишка, която се буди всяка секунда. Да се провери с `dtperf` дали програмите и на FreeBSD не се будят в покой.

## 4. По-дребно

- [x] **`dtfile`:** `kqueue` съобщава за нови, изтрити и преименувани файлове, но не и за промяна в съдържанието на съществуващ файл, затова размерът и датата остават стари до следващото обновяване. **Направено: папката се препрочита и периодично (настройката за обновяване).**
- [ ] **`dtfile`:** всяка наблюдавана папка държи отворен файл и дисковете може да не се откачат (`umount`), докато е отворена. Да се провери.
- [x] **Wi-Fi в панела и в контролния панел:** състояние, име и сила на сигнала, включване, списък с мрежи и свързване. Картата без интерфейс се настройва оттам (`wlan0`). Промените искат парола в терминал (`sudo`, `doas` или `su`); мрежите се записват в `/etc/wpa_supplicant.conf`. WEP, скрити мрежи и мрежи с потребителско име (802.1X) не се поддържат оттук.
- [ ] **Bluetooth** не се показва.
- [x] **Главният `README.md`** споменава пакет `swift`, а `install_freebsd.sh` инсталира `swift6`; за Swift пише 5.9, а `Package.swift` иска 6.0. **Направено.**

- [ ] **`dttaskman`:** процесите идват от `ps`, паметта от `sysctl`, swap от `swapinfo`; разборът има тестове, но не е пускан на FreeBSD. Swap на отделен процес не се показва. Кешът на ZFS не се брои за заета памет. GPU: NVIDIA чрез драйвера; за AMD и Intel имената в `sysctl` са предположение и трябва да се потвърдят (командата е по-долу). Ако няма `sudo`, паролата на root се иска от `su` в терминал.

## Вече има код за FreeBSD

- наблюдение на папки (`kqueue`) и разпознаване на мрежови дискове (`statfs`)
- процесор, памет, време на работа, батерия (`sysctl`) и Wi-Fi връзка
- звук чрез `mixer`, ако няма `pactl` или `amixer`
- пускане на програми (`posix_spawn`), терминал (`openpty`), хешове от `master.passwd`
- пътища до X сървъра и X програмите в скриптовете за вход (`utils/dtlogin`)
- `/usr/local/include` и `/usr/local/lib` при компилиране

## Как да се пробва

```sh
sudo ./install_freebsd.sh
cd cde-swift && ./make.sh 2>&1 | tee ~/cde-build.log
./make.sh check 2>&1 | tee ~/cde-test.log
sudo ./make.sh install
```

За Wi-Fi и GPU (само четат):

```sh
sysctl net.wlan.devices; ifconfig wlan0; ifconfig wlan0 list sta; ifconfig -v wlan0 list scan
wpa_cli -i wlan0 list_networks
sysctl -a | grep -E 'rc6_residency|gpu_busy|vram_(used|total)'
```

## Пробен списък на FreeBSD

- [ ] Wi-Fi: показва „Not connected“ без мрежа; сила и име с мрежа; свързване към нова и към позната мрежа
- [ ] `dttaskman`: списък, проценти, памет, край на собствен процес и на процес на root (грешна и вярна парола)
- [ ] `service dtlogin start`, `status`, `stop`

- [ ] Вход с вярна и с грешна парола, изход и повторен вход
- [ ] Аварийна сесия
- [ ] В `dtterm`: `logname`, `id`, `limits` и `umask` са на влезлия потребител
- [ ] `dtwm`: `ewmhcheck` и `wmstress 60 5` без грешки
- [ ] Панел: часовник, звук, батерия, клавиатурна подредба, меню с приложения и икони
- [ ] `dtfile`: създаване и изтриване на файл отвън се вижда веднага
- [ ] Заключване на екрана и отключване с парола
- [ ] Програма от `/usr/local/etc/xdg/autostart` тръгва със сесията
- [ ] `dtperf`: памет и процесорно време в покой, сравнени с Debian
