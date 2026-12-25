# dtpanel-swift

Swift Front Panel с 45 px долна лента в стил Java Desktop System / GNOME 2.
Запазва зеления бутон `Launch`, добавя бързи икони за `dtfile` и `dtpad`, и
показва активните прозорци на два реда с височина 21 px. LCD часовникът е
вдясно с голям час и дата във формат ден/месец/година под него.
Палитрата се споделя с `motif` чрез `DtPanelCore/JDSTheme.swift`.

## Обхват

Портнат е **Front Panel-ът** (`DataBaseLoad.c`, `Parse.c`, `Clock.c`, `UI.c`/`Button.c` – основното поведение).
Самият панел не управлява прозорци: работи като X11 клиент и ползва EWMH и CDE
workspace протоколите. За употреба с Swift `dtwm` изключете вградения панел с
`-xrm 'Dtwm*useFrontPanel: false'`, после стартирайте `dtpanel`.

## Карта: legacy C → Swift

| C (dtwm)                                   | Swift                                        |
|--------------------------------------------|----------------------------------------------|
| `_DtDbRead`, DTDATABASESEARCHPATH          | `FpLoader`, `FpReader` (FpDatabase.swift)    |
| `Parse.c` (StringToBoolean/Int/Action/...) | `FpFieldParser`, `FpTyped` (FpParsing.swift) |
| `XParseGeometry`                           | `XGeometry.parse`                            |
| `FrontPanelReadDatabases()` (избор, LOCKED, DELETE, дубликати, POSITION_HINTS) | `FpResolver` |
| ACTION записи / `DtActionInvoke`           | `ActionRegistry` (чете `.dt`, подменя `%Arg_1%`) |
| Clock/Date контроли, mail монитор          | `ClockCollector`, `FileStatusMonitor` (actors) |
| XPM/XBM икони                              | `XpmDecoder`, `XbmDecoder`, `IconLocator`    |
| Разполагане на кутии/превключвател/подпанели | `PanelLayout`                              |
| Xlib прозорец, рисуване, събития           | `Sources/DtPanel` (`XCanvas`, `PanelApp`)    |

## Сглобяване и употреба

```
sudo apt install libx11-dev libcairo2-dev librsvg2-dev  # Linux
swift build -c release
swift test                       # тестове на ядрото

.build/release/dtpanel --demo --dump          # без X: показва разрешеното дърво
.build/release/dtpanel --demo --no-wm         # примерен панел
.build/release/dtpanel                        # чете ~/.dt/types, /usr/local/dt/appconfig/types/C, ... (*.fp, *.dt)
.build/release/dtpanel --fp Examples/dtwm.fp --icons /usr/dt/appconfig/icons/C --stats
```

Опции: `--fp`, `--demo`, `--icons`, `--workspaces N`, `--stats`, `--no-wm`, `--display`, `--dump`.
Панелът не може да се мести или затваря с мишката; `--no-wm` изключва резервирането на екранно място.
Менюто Start зарежда приложенията от XDG `.desktop` файловете в `XDG_DATA_HOME` и `XDG_DATA_DIRS`
и ги групира по категории; записи с `Hidden=true` или `NoDisplay=true` се пропускат.

## Умишлени разлики от оригинала

- Избор на PANEL/SWITCH: пазено е поведението от C кода (последният LOCKED, иначе **първият** прочетен).
- Дубликати: най-ранният `LOCKED` печели, иначе последно прочетеният. `DELETE` върху LOCKED запис маха цялата група
  (опростяване на индексната логика в `EliminateDeleted`).
- `FILE` контроли: без DtDts, етикетът е името на файла, а действието е `Open` → `xdg-open`.
- `MONITOR_TYPE mail|file`: индикатор, ако файлът съществува и е непразен (пощата – `$MAIL`, `/var/mail/$USER`).
- `DATE_FORMAT` по подразбиране `%b%n%e` (предположение, не е потвърдено в получените файлове).
- Текстът се рисува с core X шрифтове (без Xft/UTF-8), затова кирилица в етикети може да не се показва.
- Не са реализирани: drag&drop (DROP_ACTION), `client` контроли (CLIENT_NAME), install zone, help, tooltips, `.msg` каталози.

## Статус на проверката

Ядрото е тествано с `swift test` (Swift 6.0.3, Linux). X11 частта е проверена на Xvfb:
панелът се рисува, подпанелът се отваря с клик. Не е тестван с истински CDE икони/`.fp` файлове
(в получения архив няма `dtwm.fp`), нито под истински window manager.
