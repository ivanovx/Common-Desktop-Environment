# dtlogin → Swift: състояние на проекта

Портът е на CDE `dtlogin` (около 31 000 реда C) към Swift, само за Linux и BSD.
Solaris, AIX и HP-UX са изхвърлени. Проектът е в `dtlogin-swift.zip`.

## Накратко

| | Приблизително |
|---|---|
| Портнато (код и тестове написани) | около 38% от C кода (около 11 900 реда) |
| Чернова, без тестове | `dm.c` (около 1 700 реда) |
| Остава | около 45% (около 13 900 реда) |
| Умишлено изхвърлено | около 7% (около 2 000 реда) |
| Заглавни файлове | стават типове в Swift, не се портват 1:1 |

**Най-важното: нищо не е компилирано и никой тест не е пускан.** Кодът е писан в среда
без Swift компилатор. Очаквай грешки при първия `swift build`. Тестовете са
написани, но са проверени само „на хартия“ (мислено, срещу C кода).

В пакета има около 5 600 реда Swift (31 файла) и около 3 000 реда тестове (20 файла).

---

## 1. Направено

Всеки ред: C файл → Swift файл (в `Sources/DtLoginCore/`).

### Основа

| C | Swift | Бележки |
|---|---|---|
| `daemon.c` | `Daemon.swift` | `setsid()` вместо `setpgrp()`+`TIOCNOTTY`; `/dev/null` вместо `/` |
| `qualify.c` | `Qualify.swift` | |
| `util.c` | `ProcessEnvironment.swift`, `ChildProcess.swift`, `Language.swift`, `Messages.swift` | `SetHourGlassCursor` (Motif) и `SetDefaultLanguage` (AIX) не са портнати |
| `error.c` | `Logger.swift` | без файл за грешки пише в stderr (в C се губеше) |
| `resource.c` | `ResourceDatabase.swift`, `Resources.swift` | собствен Xrm на чист Swift, без libX11; стойности по подразбиране от твоя Makefile |
| `file.c` (само разбор на реда) | `XserversParser.swift` | управлението на списъка (`ParseDisplay`) е в чернова в `wip/` |
| `dpylist.c` | `Display.swift` | езикът на дисплея е в споделена памет (`mmap`), както в C |
| `protodpy.c` | `ProtoDisplay.swift` | |
| `fontpath.c` | `FontPath.swift` | частта с Xlib е зад протокол `FontPathServer` |

### Мрежа и XDMCP

| C | Swift | Бележки |
|---|---|---|
| `netaddr.c` | `NetAddress.swift` | добавен IPv6; без DECnet/Chaos |
| `socket.c` | `XdmcpSockets.swift` | само IPv4, както в C; `poll()` вместо `select()` |
| `xdmcp.c` (без `WaitForSomething`) | `XdmcpService.swift`, `XdmcpWire.swift` | протоколът е на чист Swift, без libXdmcp |
| `policy.c` | `Policy.swift` | |
| `access.c` | `AccessControl.swift` | |
| `choose.c` | `Chooser.swift` | командата за chooser се сглобява; `execve` чака `session.c` |

### X сървър

| C | Swift | Бележки |
|---|---|---|
| `reset.c`, `server.c` | `XServer.swift`, `Timeout.swift`, `XConnection.swift` | `sigsetjmp`/`alarm` са заменени с нишка и семафор; Xlib е зад протоколи `XConnection`/`XConnector` |

### Автентикация и потребител

| C | Swift | Бележки |
|---|---|---|
| `genauth.c` | `AuthData.swift` | **не е 1:1**: чете `/dev/urandom` вместо слабия генератор |
| `mitauth.c` | `MitAuth.swift` | |
| `auth.c` | `XauthFile.swift`, `Authorization.swift`, `UserAuthorization.swift` | формат на Xauthority и заключване на чист Swift |
| `sysauth.c` (общият вариант за Linux) | `SystemAuth.swift` | **1:1**: shadow + `crypt()` през `dlsym` |
| `pam_svc.c` + PAM клонът на `sysauth.c` | `PamService.swift` | **1:1**, но зад протоколи; няма връзка към libpam. Твоята сборка не ползва PAM |
| `verify.c` | `Verify.swift` | **1:1**; не проверява паролата, само събира uid, групи, команда и среда |

---

## 2. В процес

- **`dm.c`** (главният цикъл) е чернова в `wip/DisplayManager.swift.txt`. Извън пакета е,
  за да не чупи `swift build`. Няма нито един тест. Известните дефекти са в
  `wip/README.md`: хак при `XdmcpHost.startDisplay`, заместители на номерата на
  каталожните съобщения, непробван код след `fork()` и сигнали.
- `WaitForSomething` (от `xdmcp.c`) и управлението на списъка с дисплеи (`ParseDisplay`
  от `file.c`) са в същата чернова.

---

## 3. Не е направено

### Остава за портване (около 13 900 реда)

| C | Реда | Какво е |
|---|---|---|
| `session.c` | 3171 | сесията на потребителя: `setuid`, `initgroups`, `Xstartup`/`Xsetup`/`Xreset`, `xrdb`, utmp. Работи като root; най-рисковата част |
| `dm.c` | 1677 | главният цикъл (чернова в `wip/`) |
| `vgmain.c`, `vgcallback.c`, `vgutil.c`, `vgauth.c`, `vglang.c`, `vglogo.c` | 6875 | екранът за вход (`dtgreet`), Motif/Xt |
| `chooser.c`, `dtchooser.c` | 2123 | chooser за XDMCP, Motif/Xt |
| `dtlogin_main.c`, `dtgreet_main.c` | 70 | входни точки |

### Освен C файловете

1. **Истинска `XConnection`** над libxcb или libX11. Сега Xlib е само зад протоколи;
   тестовете ползват фалшиви връзки.
2. **Изпълними цели** в `Package.swift` (`dtlogin`, `dtgreet`, `dtchooser`): още няма нито една.
3. **utmp/wtmp** за `session.c`. Старият код е за Solaris; на Linux е нужен `utmpx`.
4. **Връзка към libpam**: само ако някога искаш PAM.
5. **Първа компилация**, оправяне на грешките и тест във виртуална машина (демонът
   работи като root и пуска X сървър).

### Умишлено не се портва

| Какво | Защо |
|---|---|
| `solaris.c`, `solaris.h`, `vgsiaform.c`, `bootxutil/` | Solaris/SIA/HP-UX/AIX са махнати по уговорка |
| `xdmauth.c` (XDM-AUTHORIZATION-1) | иска DES с 56-битов ключ, който е счупен; без референтния код на `XdmcpWrap` не може и да се реализира вярно. Остава MIT-MAGIC-COOKIE-1 |
| SUN-DES-1, MIT-KERBEROS-5, `BYPASSLOGIN`, AFS, AUDIT, DECnet | не са включени в твоята сборка |
| Конфигурационните файлове `config/` (`Xsession`, `Xservers`, `Xconfig`) | shell скриптове; остават непроменени |

---

## 4. Отклонения от C кода

Целта е поведение 1:1. Ето къде **съзнателно не е** 1:1.

**Поправени грешки, които иначе са опасни или чупят функция:**

| Къде | В C | В Swift |
|---|---|---|
| `KillDisplay` (в черновата на `dm.c`) | `kill(-1, SIGHUP)` за дисплей без процес: сигнал към всички процеси | само при `pid > 0` |
| `xdmcp.c` | при само loopback адреси чете извън масива | отхвърля заявката с „No valid address“ |
| `RegisterIndirectChoice` | никога не записва избор, така че chooser не работи | записва (както в XDM) |
| `access.c` | неразрешимо име на дисплей прекъсва четенето на целия файл | редът се пропуска |
| `mktemp()` в `auth.c` | състезание за името | `mkstemp()`; файловете с `O_EXCL`+`O_NOFOLLOW` |
| `genauth.c` | слаб генератор, при грешка пада към `time()` | `/dev/urandom`, грешката не се скрива |
| `auth.c` | отключва чуждо заключване на `~/.Xauthority` | не го пипа |
| `crypt()` върху невалидна сол | `strcmp(NULL, …)`: срив | „грешна парола“ |
| Размери на буфери (`ReadWord`, `bkup[50]` и др.) | препълване или срязване | без ограничение |

**Платформени промени:** `getifaddrs()` вместо `SIOCGIFCONF`, `getaddrinfo` вместо
`gethostbyname`, `poll()` вместо `select()`, нишка+семафор вместо `sigsetjmp`/`alarm`.

---

## 5. Особености, запазени от C (1:1)

Тези неща изглеждат като дефекти, но са запазени по твое желание:

- `lastsession` се чете с `fgets()`, т.е. със завършващия нов ред: записът с нов ред на
  края никога не се използва и се пада към `altDtStart`
- `waitVal()` е само `WEXITSTATUS`: сесия, убита със сигнал, има код 0
- на първите 5 локални сървъра се чака по 1 секунда за „getty“, който никога не съществува
- след всяка група починали деца `WaitForChild` спи 1 секунда
- непознат тип дисплей в `Xservers` само се логва, записът пак се прилага
- `LANGLIST`, `setLang` и `userEnv` променят езика и `sessionType` на дисплея
- `patternMatch` в `access.c` не успява в края на низа (`"ab"` не съвпада с `"ab**"`)

### Слабости на автентикацията, запазени в `SystemAuth.swift`

Оригиналният общ код за Linux (твоята сборка) има тези слабости, а портът ги пази:

- паролата се сравнява с обикновено `==`, не в постоянно време
- няма забавяне при грешна парола, така че са възможни неограничени опити
- не се проверяват изтичане на акаунта, възраст на паролата и `/etc/nologin`
- `Audit()` се вика само на всеки 3-ти неуспех и само връща `seteuid(0)`

Ако искаш, може да се добави опционален режим със стегнати проверки.

---

## 6. Предположения, които трябва да се проверят

- **Приоритетът в Xrm** (`ResourceDatabase.swift`) е написан по документацията на
  Xlib. Сравни го с истинския `XrmGetResource` върху твоя `Xconfig`.
- **`_ExpandLang`** е от libDtSvc и я няма в dtlogin; реализирани са стандартните
  `%L`, `%l`, `%t`, `%c`.
- Опциите на командния ред се сравняват точно, без съкращения.
- `getspnam()` и `crypt()` се зареждат с `dlsym`; структурата `spwd` е предположена
  по началото ѝ (`sp_namp`, `sp_pwdp`).
- Имена на полета на структури (`st_mtim`, `st_ctim`, `sigaction.__sigaction_handler`)
  са за glibc; за musl и BSD може да се нуждаят от поправка.
- `sigtimedwait` липсва на OpenBSD (там `serverPause` иска друга реализация).
- Нишките в `Timeout.swift` не могат да се прекратят: блокирана операция остава
  блокирана. Правилното решение е libxcb с `poll()`.

---

## 7. Следващи стъпки

1. `swift build && swift test` на Linux, за предпочитане в контейнер или виртуална
   машина (тестовете за сървъра правят `fork()` и пращат SIGUSR1). Оправи грешките.
2. Довърши `dm.c`: тестове, оправяне на дефектите от `wip/README.md`.
3. Портни `session.c` с тестове и ревю (работи като root).
4. Екранът за вход на Swift, по дизайна, който ще даде потребителят.
5. Истинска `XConnection` (libxcb или libX11).
6. Изпълними цели, utmp, тест във виртуална машина.

### Решено (2026-12-18): екранът за вход се пренаписва

`dtgreet` и `dtchooser` се пренаписват на Swift. Не остават на C. Как ще изглежда
екранът ще го даде потребителят; дотогава не се пише UI код. Протоколът с демона
(`vgproto.h`) остава същият, така че демонът и екранът могат да се правят поотделно.
