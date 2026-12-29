# Файлове и настройки

## Къде се търси

| Ниво | Папка | Променлива | Кой я променя |
|---|---|---|---|
| Потребител | `~/.dt` | | потребителят и програмите |
| Администратор | `/etc/dt` | `CDE_CONFIGURATION_TOP` | администраторът |
| Инсталация | `/usr/dt` | `CDE_INSTALLATION_TOP`, `CDE_DATA_TOP` | само инсталаторът |

По-горното ниво има предимство. Не променяй файловете в `/usr/dt`: следващата инсталация ще ги замени. Копирай файла в `/etc/dt` или `~/.dt`.

```mermaid
flowchart LR
    q["Търси се действие"] --> u["~/.dt/types"]
    u -->|"няма"| e["/etc/dt/appconfig/types/&lt;език&gt;"]
    e -->|"няма"| i["/usr/dt/appconfig/types/&lt;език&gt;"]
```

Ако за езика няма папка, се ползва `C`. Панелът търси своите `.fp` файлове само в папките за `C`. Променливата `DTDATABASESEARCHPATH` заменя целия списък.

## Файлове на потребителя

| Файл | Съдържание | Пише го |
|---|---|---|
| `~/.dtprofile` | Променливи и команди при вход | потребителят |
| `~/.mwmrc` | Менюта, клавиши и бутони на dtwm | потребителят |
| `~/.Xdefaults` | X ресурси | потребителят |
| `~/.dt/types/*.dt` | Лични действия и типове | `dtcreate`, `dtprintinfo` |
| `~/.dt/types/*.fp` | Лични промени в панела | потребителят |
| `~/.dt/icons/` | Лични икони | `dtcreate`, потребителят |
| `~/.dt/palettes/*.dp` | Лични палитри | `dtstyle` |
| `~/.dt/wallpapers/` | Лични тапети | потребителят |
| `~/.dt/panel-applets` | Настройки на аплетите | `dtwm`, `dtcontrol` |
| `~/.dt/locale` | Формати и валута на сесията | `dtcontrol` |
| `~/.dt/welcome` | Дали поздравителният прозорец се показва при всяко влизане | `dtwelcome` |
| `~/.dt/dtfile/desktop.json` | Тапет, цвят, подредба на иконите | `dtfile`, `dtstyle` |
| `~/.dt/sessions/current`, `home` | Запазени сесии | `dtsession` |
| `~/.dt/sessions/sessionetc`, `sessionexit` | Скриптове при начало и край на сесията | потребителят |
| `~/.dt/calendars/<име>.ics` | Календар | `dtcm` |
| `~/.dt/Trash` | Кошче | `dtfile` |
| `~/.dtcalcrc` | Константи и функции на калкулатора | `dtcalc`, потребителят |
| `~/.dtwm-swift/session.json` | Места на прозорците | `dtwm` |
| `~/.cache/cde/` | Готови икони и тапети; може да се изтрие | `dtwm`, `dtfile` и други |

## Дневници

| Файл | Съдържание |
|---|---|
| `~/.dt/startlog` | Последното влизане: `Xsession` и `dtsession`. Предишните са `.old` и `.older`. |
| `~/.dt/errorlog` | Грешки на действията |
| `/var/dt/Xerrors` | `dtlogin` |

При проблем със сесията започни от `~/.dt/startlog`.

## Инсталация

| Папка в `/usr/dt` | Съдържание |
|---|---|
| `bin/` | Програмите и скриптовете `Xsession`, `dtopen`, `dtlp` |
| `lib/` | Swift runtime (Linux) и `libpam-swift.so` |
| `config/` | Настройки на входа и сесията; `config/<език>/` за преведените |
| `app-defaults/<език>/` | X ресурси на програмите |
| `appconfig/types/<език>/` | Действия, типове, панел |
| `appconfig/icons/C/` | Икони |
| `appconfig/appmanager/<език>/` | Групи с програми |
| `palettes/`, `wallpapers/` | Палитри и тапети |
| `lib/nls/msg/<език>/` | Преведени съобщения |
| `share/applications/` | `.desktop` файлове |
| `share/dbus-1/services/` | Програми, които D-Bus пуска сам |

## Аплети: `~/.dt/panel-applets`

```ini
applets.order = keyboard,wifi,volume,clock
applets.hidden = battery
clock.seconds = false
```

| Ключ | Значение |
|---|---|
| `applets.order`, `applets.hidden` | Ред и скрити аплети: `keyboard`, `wifi`, `bluetooth`, `volume`, `battery`, `clock` |
| `clock.seconds`, `clock.date`, `clock.dateStyle` | Секунди, дата и видът ѝ |
| `keyboard.layouts`, `keyboard.switch` | Подредби и клавиш за смяна |
| `launch.face` | Какво показва бутонът Launch |

По-лесно е тези настройки да се променят от контролния панел.

## Формати и валута: `~/.dt/locale`

```ini
formats = bg_BG.UTF-8
currency = de_DE.UTF-8
```

| Ключ | Променлива |
|---|---|
| `formats` | `LC_TIME`, `LC_NUMERIC` и другите формати |
| `currency` | `LC_MONETARY` |

Липсващ ключ оставя избраното при входа. Регион, който не е инсталиран, се пропуска. `dtsession` чете файла в началото на сесията.

## Текст и курсори: X ресурси

| Ресурс | Значение |
|---|---|
| `Cde.textScale` | Размер на текста в проценти, от 90 до 125 |
| `Xft.dpi` | Същото за GTK, Qt и браузърите; пише се заедно с `Cde.textScale` |
| `Xcursor.theme` | Тема на курсора; по подразбиране `elementary` от `assets/icons/cursors` |
| `Xcursor.size` | Размер в пиксели; 0 значи според екрана |

Контролният панел ги записва в ресурсите на сесията, а `dtsession` ги пази.

## Работен плот: `~/.dt/dtfile/desktop.json`

| Ключ | По подразбиране | Значение |
|---|---|---|
| `wallpaper` | няма | Пълен път; празен низ значи само цвят |
| `wallpaperMode` | `fill` | Как снимката покрива екрана |
| `color` | `0x3A6EA5` | Цветът без снимка или около нея, записан като десетично число |
| `sortOrder` | `alphabetical` | Подредба |
| `icons` | празно | Място на всяка икона в мрежата |

## Пример за действие

Запиши го като `~/.dt/types/Notes.dt`:

```text
ACTION Notes
{
    LABEL        Notes
    TYPE         COMMAND
    EXEC_STRING  /usr/dt/bin/dtpad %(File)Arg_1"File to edit:"%
    WINDOW_TYPE  NO_STDIO
}
```

Пусни го с `dtaction Notes`. Ако няма подаден файл, средата пита за него.

## Променливи на средата

| Променлива | Значение |
|---|---|
| `CDE_INSTALLATION_TOP`, `CDE_CONFIGURATION_TOP`, `CDE_DATA_TOP` | Основните папки |
| `CDE_SCALE` | Мащаб: 1 или 2 |
| `DTDATABASESEARCHPATH` | Папки за действия, типове и панел |
| `DT_CONFIG_PATH` | Папки за `sys.dtwmrc` и системните ресурси |
| `MWMRC` | Друг файл вместо `~/.mwmrc` |
| `DTSOURCEPROFILE` | При `true` се чете и профилът на обвивката |
| `CDE_SYSFS_ROOT` | Друга папка вместо `/sys` и `/proc`, за проби на аплетите |

## Външни команди

Аплетите и контролният панел ползват наличните в системата: `setxkbmap`, `nmcli`, `rfkill`, `timedatectl`, `locale`, `pactl`, `amixer`, `mixer`, `lpoptions`, `lpstat`. Ако команда липсва, съответната възможност не работи, но програмата продължава.
