# Компилиране и инсталиране

[← Към съдържанието](README.md)

## Накратко

```sh
sudo ./install.sh          # библиотеките от пакетите на системата
cd cde-swift
./make.sh                  # компилира в build/root
./make.sh check            # тестовете
sudo ./make.sh install     # копира в системата
```

Нужен е **Swift 6.0** или по-нов. На Linux го инсталирай със [swiftly](https://www.swift.org/install/linux/), на FreeBSD идва с пакета `swift6`.

> `README.md` и скриптовете за инсталиране споменават `./swift.sh`, но такъв файл в момента няма в хранилището.

`install.sh` избира скрипта за системата: `install_apt.sh` (Debian, Ubuntu), `install_rpm.sh` (Fedora и подобни) или `install_freebsd.sh`. На FreeBSD кодът се компилира, но работата му не е потвърдена докрай. Виж [FreeBSD.md](../FreeBSD.md).

## Командите на make.sh

| Команда | Какво прави |
|---|---|
| `./make.sh` | Компилира и подготвя цялото дърво в `cde-swift/build/root` |
| `./make.sh check` | Пуска тестовете, по възможност отделени от системата с `unshare` |
| `./make.sh install` | Копира готовото дърво (с root) |
| `./make.sh uninstall` | Маха инсталираното |
| `./make.sh clean` | Изтрива компилираното |

Инсталирането само копира, затова root не се нуждае от Swift.

## Как работи

`make.sh` първо компилира `cdeinstall`, а той върши останалото.

```mermaid
flowchart TD
    A["make.sh"] --> B["компилира cdeinstall"]
    B --> C["swift build за всички програми"]
    C --> D["dtappgather отново, със статичен Swift"]
    D --> E["програми, Swift библиотеки, D-Bus услуги"]
    E --> F["файлове на сесията от шаблони .src"]
    F --> G["типове, скриптове, икони, палитри, тапети, шрифтове"]
    G --> H["преводи: gencat и сливане на .tmsg"]
    H --> I[("build/root")]
    I -- "sudo make.sh install" --> J["копиране в системата"]
    J --> K["dtappgather става setuid 4755"]
    J --> L["tic записва terminfo за dtterm"]
```

На Linux програмите делят една Swift библиотека, която се намира спрямо самата програма (`$ORIGIN/../lib`). Така заемат по-малко диск и памет. Кодът на инсталатора е описан в [Инструменти](packages/tools.md).

## Опции

| Опция | По подразбиране | Значение |
|---|---|---|
| `--prefix=DIR` | `/usr/dt` | Програми и библиотеки |
| `--data-dir=DIR` | като `--prefix` | Типове, икони, app-defaults |
| `--config-dir=DIR` | `/etc/dt` | Настройки на системата |
| `--state-dir=DIR` | `/var/dt` | Дневници и състояние |
| `--pam-dir=DIR` | `/etc/pam.d` или `PREFIX/etc/pam.d` | Файлове на PAM |
| `--without-pam` | | Не инсталира файлове на PAM |
| `--languages=LIST` | само `C` | Например `de_DE.UTF-8,fr_FR.UTF-8`, или `all` |
| `--wallpapers=all` | подбрани | Всички тапети |
| `--misc-fixed` | | Шрифтовете misc-fixed |
| `--utmp-file`, `--wtmp-file` | | Файлове за `sessreg` |
| `--destdir=DIR` | | Инсталира под `DIR`, за правене на пакет |
| `--build-dir=DIR` | `cde-swift/build` | Къде да компилира |
| `--source=DIR` | намира се сам | Хранилището |
| `--static-swift` | | Swift във всяка програма (само Linux) |
| `--debug` | | Без оптимизации |

От средата се четат `DESTDIR` и `CDE_SWIFT_FLAGS` (допълнителни опции за `swift build`).

Налични езици: `de_DE`, `el_GR`, `es_ES`, `fr_FR`, `it_IT`, `ja_JP`, `ko_KR`, `sv_SE`, `zh_CN`, `zh_TW`, всички в UTF-8. `C` се прави винаги.

## Пускане на средата

| Начин | Как |
|---|---|
| От друг екран за вход (GDM, LightDM) | Файлът за сесия е в `cde-swift/build/contrib` (`cde.desktop`) |
| `dtlogin` със systemd | Услугата `dtlogin.service` от `build/contrib`. Изисква и `rpcbind.service`. |
| `dtlogin` на FreeBSD | Скриптът за `/usr/local/etc/rc.d`, после `sysrc dtlogin_enable=YES dbus_enable=YES` |

Файловете в `build/contrib` не се инсталират автоматично. Преди да направиш `dtlogin` постоянен екран за вход, пробвай го ръчно и си остави друг начин за влизане (текстова конзола или SSH).

Какво се случва след това: [Графичната среда](desktop-environment.md).
