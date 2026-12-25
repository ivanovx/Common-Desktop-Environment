# dtpad-swift

Текстовият редактор на CDE (`dtpad`), пренаписан на Swift.

## Какво е пренесено

В получения архив няма самия редакторски уиджет (`DtEditor` е в libDtWidget), затова двигателят на редактора
е написан наново. Пренесена е логиката на dtpad.

| Legacy C (dtpad)                              | Swift                                                   |
|-----------------------------------------------|---------------------------------------------------------|
| `main.c`: `option_list`, `resources`, `Usage()` | `PadOptions` (същите опции, същият текст на Usage)    |
| `fileIo.c`: `LoadFile`, кодове за грешка, съобщения (set 6) | `PadFileIO.load`, `LoadStatus`, `PadSession.load/include` |
| `fileIo.c`: `AddPound`, `PanicSave`           | `PadFileIO.addPound/panicSavePath`, `PadSession.panicSave` (+ SIGHUP/SIGTERM/SIGINT и X IO грешка) |
| `fileCB.c`: Save, Save As, New, Open, Include, `SaveUnsaved`, saveOnClose | `PadSession.save/saveAs/newDocument/closeDecision` |
| `dtpad.c`: заглавие (`ChangeMainWindowTitle`), `SetStatusLineMsg` | `PadSession.title`, `statusMessage`      |
| `editCB.c`: Undo, Cut, Copy, Paste, Clear, Delete, Select All, Find/Change | `TextDocument`                 |
| `formatCB.c`: Format Paragraph / All          | `TextDocument.formatParagraph/formatAll`, `TextFormatter` |
| `optionsCB.c`: Wrap To Fit, Overstrike, Status Line | `PadSession.options`, `LineLayout`, `PadView`      |

## Сглобяване и употреба

```
sudo apt install libx11-dev
swift build -c release
swift test                         # 16 теста на ядрото
.build/release/dtpad [-statusLine] [-wrapToFit] [-overstrike] [-viewOnly] [-saveOnClose]
                     [-missingFileWarning] [-noReadOnlyWarning] [-noNameChange] [файл]
```

Менюта File / Edit / Format / Options. Подканите (Open, Save As, Find, Change, Settings) се въвеждат в реда най-долу
(Enter = потвърждение, Esc = отказ; въпросите са `y`/`n`).
Клавиши: Ctrl+N/O/S/Q, Ctrl+Z/Y, Ctrl+X/C/V, Ctrl+A, Ctrl+F, F3 / Ctrl+G, Ctrl+H, Insert (Overstrike),
Shift+стрелки и влачене с мишката за селекция, двоен клик – дума, колело – превъртане.

## Поведение

- Файлови грешки и предупреждения са като в `LoadFile`: само за четене, липсващ файл (предупреждение само с `-missingFileWarning`),
  директория, device файл, премахнати нулеви байтове. Име на файл, започващо с `-` или `*`, се отхвърля.
- Файл с невалиден UTF-8 се чете като ISO-8859-1 и се записва обратно по същия начин (без повреда).
- Записът е на място (запазва права и inode), както в оригинала.
- `-noNameChange`: „Save As“ не сменя името, свързано с текста.
- При `-wrapToFit` Save пита дали меките редове да станат твърди (`saveWithNewlines`).
- `-saveOnClose`: при затваряне записва мълчаливо; при грешка се изключва и прозорецът остава отворен.
- Edit > Clear замества селекцията с интервали; Delete я премахва (както DtEditor).

## Предположения и ограничения

- Полетата по подразбиране на Format са ляво 1 / дясно 72 / ляво подравняване (диалогът не е в получения код).
- Undo е многостъпков (по-богат от DtEditor); последователното писане е една стъпка.
- Съобщенията за грешка при запис са мои (каталогът ги няма във вида, в който го получих).
- Core X шрифтове: показват се само ISO-8859-1 символи (останалите като `?`), а въвеждането е през `XLookupString`
  (без кирилица/XIM). Файлове с кирилица се запазват непроменени, ако не се редактират в тях.
- Не са реализирани: обслужване на `Edit`/`Display` по D-Bus шината (`-server`, `-standAlone`, `-noBlocking`, `-exitOnLastClose` се приемат, но нямат ефект),
  `-session`/`-workspaceList`, X Print, проверка на правописа, диалози за Find/Change и Format (заменени с ред за подкана),
  Help, системен X клипборд (клипбордът е вътрешен), множество прозорци.

## Проверка

`swift test` – 16 теста (Swift 6.0.3, Linux). На Xvfb проверено: писане, табове, селекция с мишка, менюта със
забранени елементи, статус ред, запис (Ctrl+S), пренасяне, `-viewOnly`, аварийно записване при `SIGTERM`.
Не е тестван под истински CDE/window manager.
