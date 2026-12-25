# utils

Файлове на програмите, които вече са на Swift, но не са код: скриптове, настройки, съобщения и
описания. Генерира ги и ги инсталира `cde/programs/session-files/Makefile.am`; ресурсите и съобщенията се
превеждат и инсталират от `cde/programs/localized`.

| Папка | Какво има |
| --- | --- |
| `dtlogin/` | Скриптове за вход (`Xsession`, `Xsetup`, `Xstartup`, `Xreset`, `Xfailsafe`), настройки на входа |
| `dtsession/` | Настройки на сесията (`sys.session`, `sys.resources`, `sys.font`), `dtloadresources` |
| `pam/` | PAM услугите `dtlogin` и `dtsession` |
| `dtterm/` | Описание на терминала `dtterm.ti`, ресурси |
| `dtwm/` | Настройки на прозоречния мениджър (`Dtwm.defs`, `sys.dtwmrc`) и съобщения |
| `dtsearchpath/` | Скриптовете `0010.dtpaths` и `0030.dttmpdir`, които `Xsession` пуска |
| `dtaction/` | Съобщения |
| `dtfile/`, `dtpad/` | Ресурси и настройки |
| `dtcalc/`, `dtcreate/` | Ресурси (app-defaults) и съобщения |
| `dthello/`, `dtscreen/`, `dtstyle/` | Ресурси (`.src`) и съобщения; `dtstyle/Palettes.src` дава имената на палитрите |
| `dtpdm/` | Съобщения |
| `dtcm/` | Ресурси (`Dtcm.ad`) и съобщения на календара |

- `.src` минава през препроцесора, който вписва пътищата на инсталацията.
- `.msg` са английските съобщения; преводите са в `cde/programs/localized`.
- `.desktop` са записите за менютата.
- `dtterm.ti` е генериран от `cde-swift/Sources/Apps/dtterm/terminfoChecklist`. При промяна там обнови и него.
