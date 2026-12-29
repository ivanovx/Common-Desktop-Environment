# utils

Файлове на програмите, които вече са на Swift, но не са код: скриптове, настройки и
описания. Генерира ги и ги инсталира `cdeinstall`; текстовете им са в `cde/programs/localized/C`.

| Папка | Какво има |
| --- | --- |
| `dtlogin/` | Скриптове за вход (`Xsession`, `Xsetup`, `Xstartup`, `Xreset`, `Xfailsafe`), настройки на входа |
| `dtsession/` | Настройки на сесията (`sys.session`, `sys.resources`, `sys.font`) |
| `pam/` | PAM услугите `dtlogin` и `dtsession` |
| `dtterm/` | Описание на терминала `dtterm.ti` |
| `dtwm/` | Настройки на прозоречния мениджър (`Dtwm.defs`, `sys.dtwmrc`) |
| `dtsearchpath/` | Скриптовете `0010.dtpaths` и `0030.dttmpdir`, които `Xsession` пуска |
| `dtfile/`, `dtpad/` | `.desktop` записите за менютата |
| `dtstyle/` | `Palettes.src` дава имената на палитрите |
| `dttypes/` | Ръководството `dttypes.1` |

- `.src` минава през препроцесора, който вписва пътищата на инсталацията.
- Ресурсите и съобщенията на програмите са в Swift кода им.
