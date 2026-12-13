# dtpanel-swift

Front Panel на CDE (от `dtwm`), пренаписан на Swift по архитектурата от `PLAN.md`.

## Обхват

Портнат е **Front Panel-ът** (`DataBaseLoad.c`, `Parse.c`, `Clock.c`, `UI.c`/`Button.c` – основното поведение).
**Не е портнат window managerът** (`Wm*.c`, ~1.5 MB): декорации, фокус, менюта, workspace логика и т.н.
Панелът работи като самостоятелен X11 клиент и ползва EWMH (`_NET_CURRENT_DESKTOP` и др.) за работните пространства.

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
sudo apt install libx11-dev      # Linux
swift build -c release
swift test                       # 19 теста на ядрото

.build/release/dtpanel --demo --dump          # без X: показва разрешеното дърво
.build/release/dtpanel --demo --no-wm         # примерен панел
.build/release/dtpanel                        # чете ~/.dt/types, /usr/local/dt/appconfig/types/C, ... (*.fp, *.dt)
.build/release/dtpanel --fp Examples/dtwm.fp --icons /usr/dt/appconfig/icons/C --stats
```

Опции: `--fp`, `--demo`, `--icons`, `--workspaces N`, `--stats`, `--no-wm`, `--display`, `--dump`.
Десен бутон върху дръжка затваря панела.

## Умишлени разлики от оригинала

- Избор на PANEL/SWITCH: пазено е поведението от C кода (последният LOCKED, иначе **първият** прочетен).
- Дубликати: най-ранният `LOCKED` печели, иначе последно прочетеният. `DELETE` върху LOCKED запис маха цялата група
  (опростяване на индексната логика в `EliminateDeleted`).
- `FILE` контроли: без DtDts, етикетът е името на файла, а действието е `Open` → `xdg-open`.
- `MONITOR_TYPE mail|file`: индикатор, ако файлът съществува и е непразен (пощата – `$MAIL`, `/var/mail/$USER`).
- `DATE_FORMAT` по подразбиране `%b%n%e` (предположение, не е потвърдено в получените файлове).
- Текстът се рисува с core X шрифтове (без Xft/UTF-8), затова кирилица в етикети може да не се показва.
- Не са реализирани: drag&drop (DROP_ACTION), `client` контроли (CLIENT_NAME), install zone, help, меню на панела, tooltips, `.msg` каталози.

## Статус на проверката

Ядрото е тествано с `swift test` (Swift 6.0.3, Linux). X11 частта е проверена на Xvfb:
панелът се рисува, подпанелът се отваря с клик. Не е тестван с истински CDE икони/`.fp` файлове
(в получения архив няма `dtwm.fp`), нито под истински window manager.
