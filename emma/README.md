# Архитектура и структура на Emma Desktop System (EDS)

Версия 2026.12, автор Ivan Ivanov <me@ivanov.pro>. Версията и авторът се задават на едно място: `Sources/Core/EDSVersion/EDSVersion.swift`.

EDS е един пакет на Swift Package Manager, разделен на слоеве. **Зависимостите вървят само надолу**: `Apps`, `Tools` → `Kits` → `Platform` → `Core` → `CShim`. Едно приложение не ползва кода на друго: общото е в `Kits`. `Tests/ArchitectureTests` проверява `Package.swift` и импортите спрямо това правило.

- `CShim` е само C заглавия и мостове към системните библиотеки; от него зависи `Platform`, за да се проверява `Core` без X сървър.
- X11 не е безопасна за няколко нишки: извикванията към нея са в главния цикъл, а бавната работа връща резултата си в него.
- Програмите си говорят през `EDSMessaging`, не направо през libdbus.

## Модули

| Слой | Модули |
| :--- | :--- |
| `Sources/CShim/` | `CX11`, `CXext`, `CXpm`, `CSM`, `CICE`, `CCairo`, `CPAM`, `CNLTypes`, `DtTermSystem`, `DtTermPango`, `DtTermWideChar`, `CDBus` |
| `Sources/Platform/EDSMotifBridge/` | `MotifX11`, `MotifGraphics`, `MotifControls` |
| `Sources/Platform/SVGRendering/` | SVG през librsvg, отворена по време на работа |
| `Sources/Platform/EDSMessaging/` | `EDSBus`: D-Bus session шината (над libdbus-1, shim `CShim/CDBus`) |
| `Sources/Platform/EDSAuth/` | `PAMCore` (`libpam-swift.so`), C заглавия в `Include/` |
| `Sources/Core/EDSCore/` | `DtSvcCore` |
| `Sources/Core/EDSTheme/` | `MotifTheme` |
| `Sources/Core/EDSGeometry`, `EDSImages`, `EDSResources` | Правоъгълници и частично прерисуване; декодирани изображения (XPM, XBM); търсене в X ресурсите |
| `Sources/Core/` | `DtwmCore` (модел на прозоречния мениджър, без X11) |
| `Sources/Kits/` | `DtPanelCore` (иконите и резолвърът им, моделът на панела), `DesktopModel` (настройките и местата на иконите на работния плот), `MotifDesktop`, `MotifDtSvc`, `DtSvc` |
| `Sources/Apps/<програма>/` | изпълнимите target-и и техните `*Core` модули: dtwm, dtpanel, dtfile, dtpad, dtterm, dticon, dtlogin, dtsession, dtstyle, dtcalc, dtcm, dtcreate, dthello, dtpdm, dtprintinfo, dtscreen, dttools |
| `Sources/Tools/` | `dtbuild` (`edsinstall`, `dtcpp`, `dtmerge`), `WMToolSupport`, `ewmhcheck`, `wmstress`, `wmclose`, `xshot` |
| `Tests/` | тестовете на всички модули |

Изграждане:

```sh
swift build --package-path emma              # всичко
swift build --package-path emma --product dtwm
swift test  --package-path emma
emma/make.sh                                 # пълен билд с данните (edsinstall) в emma/build
```

Иконите и тапетите остават в `assets/` в корена на репото; `edsinstall`
ги слага в инсталацията (`appconfig/icons`, `wallpapers`). Инсталационните скриптове
(`install_apt.sh`, `install_rpm.sh`, `install_freebsd.sh`) също са в корена.
