# dtfile-swift

Файловият мениджър на CDE (`dtfile`) и неговият помощник `dtfile_copy` (dtcopy), пренаписани на Swift.

## Обхват

Пренесена е **логиката** на dtfile, а потребителският интерфейс е преработен с класическа GNOME 1.0/CDE стилистика (Xlib вместо Motif): менюта, toolbar, Location поле и разделен изглед с дърво от директории и файлове.
Оригиналът е ~2,5 MB Motif код (диалози, drag&drop, ToolTalk, Desktop обекти, помощ) – това **не** е пренесено.

| Legacy C                              | Swift (`DtFileCore`)                                   |
|---------------------------------------|--------------------------------------------------------|
| `Main.h` LT_* типове, `Directory.c`   | `LogicalType`, `FileClassifier`, `DirectoryListing`    |
| `Filter.c/.h` (DEFAULT_FILTER, match_flag) | `FileFilter`                                      |
| подреждане (`order`, `direction`)     | `SortSpec`, `SortOrder`, `SortDirection`               |
| `Prefs.h`, параметри от `dtfile.man`  | `DtFileOptions` (`-dir host:path,...`, `-view`, `-order`, `-direction`, `-grid`, `-restricted`, `-title`) |
| `IconicPath.c`                        | `IconicPath`                                           |
| `Trash.c` (`~/.dt/Trash`, `.trashinfo`)| `TrashCan` (същият формат на файла и именуване `име_N.ext`) |
| `dtcopy/dosync.c`, `main_dtcopy.c`, `generate_NewPath` | `SyncEngine`, `SyncOptions`, `OverwritePolicy` |
| `Find.c`                              | `FindEngine`                                           |
| `ModAttr.c`, `MkDir.c`, преименуване  | `Permissions`, `FileOps`                               |
| ls -l изглед „attributes“             | `AttributeFormatter`                                   |

Изпълними файлове: `dtfile` (X11 изглед), `dtfile_copy` (CLI, с опциите на оригинала).
В CDE инсталацията Swift `dtfile` заема стандартния път `bin/dtfile`, който се
използва от действията `OpenFolder`, `DtfileHome` и Trash. Прозорците му са
обикновени X11 прозорци с `WM_CLASS=Dtfile` и се управляват от избрания `mwm`
или `dtwm`, включително Swift вариантите.

## Сглобяване

```
sudo apt install libx11-dev
swift build -c release
swift test                                   # 16 теста на ядрото
.build/release/dtfile -dir ~ -view small_icon
.build/release/dtfile -list /etc -view attributes -order size -direction descending   # без X
.build/release/dtfile_copy -ct -nd -v ~/proj /tmp/backup      # merge; без -nd = „replace“ (трие излишното!)
```

### Клавиши и бутони във `dtfile`
Двоен клик – отваряне (папка в същия изглед, файл през `xdg-open`); Ctrl/Shift+клик – множествен избор;
Backspace – нагоре; Ctrl+B/F – назад/напред; Delete – в кошчето; Ctrl+A/C/X/V; F5 – презареждане; колело – превъртане. Полето Location приема път при фокус и Enter.
Менютата File/Edit/Layout/Commands/Help предоставят файлови операции, изгледи и навигация. Toolbar-ът съдържа Back/Up/Forward/Rescan/Home и режими Icon/Brief/Detailed/Custom; отметката Show all files управлява скритите файлове.
Директорията се следи с inotify/kqueue; на `rereadTime` (2 s) секунди се препрочита само в мрежови файлови системи.

## Поведение и предположения

- `DEFAULT_FILTER` (DOT_FILE, DOT_FOLDER, CURRENT_FOLDER) скрива скритите файлове и `..` по подразбиране; `..` се добавя към всяка папка освен `/` и корена при `-restricted`.
- Шаблонът в `FileFilter.pattern` се прилага към файловете, не към папките (предположение).
- `dtfile_copy`: по подразбиране **изтрива** излишното в целта (като `dosync.c`); `-nd` = merge. Символични връзки се копират като връзки, освен при `-fc`.
- Поддържани опции: `-from -to -n -kn -ko -nd -na -nr -fc -ct -move/-mv -v -q -cr`; GUI опциите на dtfile (`-popDown`, `-confirmErrors`, ...) се приемат и игнорират. Липсват връзки (`-ll -lf -ld -lc`), `-cd -cf`, проверка на права.
- Без диалог за презаписване във `dtfile` поставянето (Ctrl+V) запазва старото като `име_N` (политика `rename`).
- Не са реализирани: отдалечени хостове, `-session`, `-noview`, drag&drop, filetype/action база (DtDts), Desktop икони, ACL, смяна на собственик, CDE икони (рисуват се прости глифове), `-grid off`.
- X UI използва core X шрифтове – кирилица (напр. в имена на файлове) може да не се изобразява.

## Проверка

`swift test` – 16 теста на ядрото (Swift 6.0.3, Linux). X11 изгледът е пробван на Xvfb: четирите изгледа,
избор, двоен клик, Backspace, Delete → кошче (проверен формат на `.trashinfo`). Не е тестван с истински CDE среда.
