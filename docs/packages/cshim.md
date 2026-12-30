# CShim: връзка към библиотеките на C

[← Към съдържанието](../README.md)

Най-долният слой: 15 модула в `cde-swift/Sources/CShim`. Четиринадесет от тях са `systemLibrary`: файл `module.modulemap` и заглавен файл, без компилиран код. `CPAM` е единственият модул с истински `.c` файлове.

| Модул | Към какво води | Защо е нужен |
|---|---|---|
| `CX11` | libX11 | Връзката с X сървъра, прозорци, събития, XIM, XKB |
| `CXext` | libXext | MIT-SHM (картини през обща памет) и SHAPE |
| `CXpm` | libXpm | XPM картини за иконите в `dtwm` |
| `CSM` | libSM | Управление на сесията (XSMP) |
| `CReaper` | `prctl`, `procctl` | Програмите, останали без родител, минават към `dtsession`, за да ги спре накрая |
| `CICE` | libICE | Транспортът под XSMP |
| `CCairo` | cairo, cairo-xlib | Рисуването |
| `CDBus` | libdbus-1 | D-Bus |
| `CPAM` | Интерфейсът на PAM модулите | Функции с променлив брой аргументи (`variadic.c`) и извикването на `pw(8)` на FreeBSD (`pw.c`) |
| `CLogin` | `setusercontext`, `setlogin`, `procctl` | Влизане на потребителя, различно на Linux и BSD |
| `CMemory` | `malloc` на glibc и jemalloc | Ограничава арените и връща свободната памет на системата |
| `CNLTypes` | `nl_types.h` | Каталози със съобщения (`catopen`, `catgets`) |
| `DtTermSystem` | pty, termios, ioctl | Псевдотерминалът на `dtterm` |
| `DtTermPango` | pango, pangocairo | Текстът в `dtterm` |
| `DtTermWideChar` | `wcwidth` | Широчина на знаците в клетки |

## Правила

- Тук има само декларации и съвсем малки `static inline` функции за неща, които Swift не може да извика: макроси, променлив брой аргументи, разлики между операционните системи.
- Логика не се пише тук. Мястото ѝ е в [Core](core.md) или [Platform](platform.md).
- `librsvg` няма модул: `SVGRendering` я зарежда с `dlopen` при нужда, за да не заема памет в програмите без SVG. Така и `ScreenSaverExtension` в `MotifX11` зарежда `libXss`: система без нея губи само скрийнсейвърите и автоматичното заключване.
