# config

Конфигурационните файлове на средата. `edsinstall` ги генерира и инсталира.

| Папка | Какво има |
| --- | --- |
| `dtlogin/` | Скриптове за вход (`Xsession`, `Xsetup`, `Xstartup`, `Xreset`, `Xfailsafe`), настройки на входа |
| `dtsession/` | Настройки на сесията (`sys.session`, `sys.resources`, `sys.font`, `dtsession.resources`) |
| `dtwm/` | Настройки на прозоречния мениджър (`Dtwm.defs`, `sys.dtwmrc`) |
| `dtsearchpath/` | Скриптовете `0010.dtpaths` и `0030.dttmpdir`, които `Xsession` пуска |
| `dtstyle/` | `Palettes.src` дава имената на палитрите |
| `dtterm/` | Описание на терминала `dtterm.ti` и `.desktop` записът |
| `dtfile/`, `dtpad/` | `.desktop` записите за менютата |
| `pam/` | PAM услугите `dtlogin` и `dtsession` |
| `session/` | Сесията EDS за други екрани за вход (`eds.desktop`) |
| `services/` | Пускане на `dtlogin` при старт: systemd, FreeBSD, NetBSD, OpenBSD |
| `dtopen/` | Скриптът, с който се отварят снимки, видео, PDF и PostScript |
| `types/` | Действията и типовете файлове (`.dt`), панелът (`dtwm.fp`) |
| `palettes/` | Цветовите палитри (`.dp`) |
| `fontaliases/` | Имената на шрифтовете |
| `localized/C/` | Текстовете (`.tmsg`), които се вписват в горните файлове |

- `.src` минава през препроцесора, който вписва пътищата на инсталацията.
- `.in` файловете от `session/` и `services/` не се инсталират: готовите са в `emma/build/contrib` и се копират на ръка.
- Ресурсите и съобщенията на програмите са в Swift кода им.
