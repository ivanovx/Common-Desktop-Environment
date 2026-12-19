# dtlogin-swift

Входът в CDE, пренаписан от C на Swift: демонът `dtlogin`, екранът за вход
`dtgreet` и списъкът с машини за XDMCP `dtchooser`. Само Linux и BSD; пробван е
само на Linux.

| Програма | Какво прави | Права |
|---|---|---|
| `dtlogin-swift` | пуска X сървърите, проверява потребителя през PAM, пуска и спира сесията | root |
| `dtgreet-swift` | екранът за вход | потребител без права |
| `dtchooser-swift` | избор на машина по XDMCP | потребител без права |

`make` в `cde/` ги компилира, а `make install` ги слага като `dtlogin`, `dtgreet`
и `dtchooser` (и със завършек `-swift`). C програмите вече не се компилират;
кодът им стои в `cde/programs/dtlogin`.

## Как върви един вход

1. Демонът пуска X сървъра и екрана за вход.
2. Екранът праща името и паролата по стария протокол `vgproto` (stdin/stdout).
3. Демонът ги дава на PAM: услугата е `/etc/pam.d/dtlogin`, а библиотеката е
   [`libs/pam-swift`](../../libs/pam-swift/README.md), а не системната libpam.
   Изтекла парола се сменя на самия екран.
4. `Xstartup` (root), после `Xsession` от името на потребителя. Той пуска
   `ttsession-swift` и `dtsession-swift`.
5. След изхода: `Xreset`, затваряне на PAM сесията и нов екран за вход.

Фонът е тапетът, който последният влязъл потребител е избрал за работния си плот
(`~/.dt/dtfile/desktop.json`). Чете се с неговите права и се пази в
`/var/dt/greeter`. Преди първия вход е тапетът по подразбиране.

## Настройки

Старите ресурси в `Xconfig` важат. Новите са:

| Ресурс | По подразбиране | |
|---|---|---|
| `Dtlogin.pamService` | `dtlogin` | празно = направо по `/etc/shadow`, без PAM |
| `Dtlogin.greeterUser` | `dtgreet`, `_dtgreet` или `nobody` | потребителят на екрана за вход; първият, който съществува |
| `Dtlogin.shutdownCommand` | `/sbin/shutdown -h now` | бутонът „Turn Off“ |
| `Dtlogin.rebootCommand` | `/sbin/shutdown -r now` | бутонът „Restart“ |
| `Dtlogin*greeter` | `dtgreet` | друга програма за екрана |
| `Dtlogin*allowShutdown` | `True` | само за локалния екран |
| `Dtlogin*showUsers` | `True` | списъкът с потребители |
| `Dtlogin*showLanguage` | `False` | списъкът с езици |

В `~/.dtprofile` може да се върнат C програмите на сесията:
`TTSESSION_IMPLEMENTATION=c` и `DTSESSION_IMPLEMENTATION=c`.

## Компилация и проверка

```sh
swift build
unshare -Urpf --mount-proc swift test   # тестовете правят fork() и пращат сигнали
.build/debug/dtgreet-swift -render login.png -size 1024x768   # картинка без X сървър
```

За проба без да се пипа системата демонът приема `-config файл -nodaemon`; в
`Xservers` вместо `X` може да се сложи Xephyr.

Състоянието и разликите от C са в [`STATUS.md`](STATUS.md), а кой C файл къде е
отишъл е в [`PORTING.md`](PORTING.md).

## Лиценз

Оригиналният dtlogin е LGPL-2.0-or-later (MIT X Consortium / The Open Group / CDE).
Този порт е производно произведение и остава под LGPL-2.0-or-later. Запазете
авторските бележки от оригиналните файлове.
