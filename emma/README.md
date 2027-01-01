# Архитектура и структура на Emma Desktop System (EDS)

Версия 2026.12, автор Ivan Ivanov <me@ivanov.pro>. Версията и авторът се задават на едно място: `Sources/Core/EDSVersion/EDSVersion.swift`.

За да държиш пренаписването на **Emma Desktop System** чисто, компилируемо и без циклични зависимости, най-добрата структура е **слоест monorepo с Swift Package Manager (SPM)**, където C/системните биндинги са напълно изолирани от `EDSCore` и `dt/*` приложенията.

Основното правило: **зависимостите вървят само надолу** (`Apps`, `Tools` → `Kits` → `Platform` → `Core` → `CShim`), а едно приложение не ползва кода на друго: общото е в `Kits`. `Tests/ArchitectureTests` проверява `Package.swift` и импортите спрямо това правило. Никоя библиотека в `libs/` не трябва да знае за `dtpanel`, `dtfile` или `dtsession`.

---

## Препоръчителна структура на директориите

```text
emma/
├── Package.swift                  # Коренов манифест (или workspace с няколко пакета)
├── Sources/
│   ├── CShim/                     # Само modulemap + C headers (без бизнес логика)
│   │   ├── CPAM/
│   │   ├── CDBus/
│   │   ├── CX11/
│   │   └── CMotif/
│   ├── Platform/                  # Безопасни Swift обвивки около ниското ниво
│   │   ├── EDSAuth/               # PAM сесии, RAII handles, async/sync граници
│   │   ├── EDSMessaging/          # D-Bus session шината (EDSBus)
│   │   └── EDSMotifBridge/        # Хендъли, callbacks, lifetime management за Motif/X11
│   ├── Core/                      # Домейн и инфраструктура (независими от UI)
│   │   ├── EDSCore/               # Пътища, ресурси, Xrm/Dt config парсер, логове
│   │   ├── EDSSession/            # Състояние на сесия, env, lock/unlock модели
│   │   └── EDSTheme/              # Color sets, 3D bevel метрики, шрифтови правила
│   ├── Kits/                      # Общото за няколко приложения: икони, панел, работен плот, действия
│   └── Apps/                      # Тънки executable таргети (`dt/*`)
│       ├── dtpanel/
│       ├── dtsession/
│       ├── dtfile/
│       └── dtpad/
├── Assets/                        # Сурови ресурси (не се компилират в .swift файлове)
│   ├── icons/                     # XPM, PNG, SVG, размерни варианти
│   └── wallpapers/
├── Packaging/                     # FreeBSD/Linux инсталационни правила (PREFIX, desktop/session)
└── Tests/
```

---

## Как да разпределиш текущите модули

| Текущо | Къде отива | Защо |
| :--- | :--- | :--- |
| `libs/pam`, `dbus`, `motif` | `CShim/*` + `Platform/*` | Разделяш суровия C ABI (`module.modulemap`) от Swift типовете, `defer`/RAII освобождаването и `Sendable` границите. |
| `libs/core` | `Core/EDSCore` (+ `EDSSession`, `EDSTheme`) | Избягваш „god module“. Сесийната логика и темите еволюират по-често от базовите типове. |
| `assets/wallpapers`, `icons` | `Assets/` + `Kits` | Тапетите не бива да влизат в статични архиви на бинаритата; `Kits` търси по тема, DPI и `EDS_DATA_DIRS` / `PREFIX`. |
| `application/dt` | `Apps/dt*` | Всеки `dt*` бинарен файл остава тънък composition root (CLI парсинг + event loop + wiring). |

---

## Ключови архитектурни решения за Swift 6

1. **Изолирай X11/Motif нишката още от ден 1**
   Motif и Xlib не са безопасно многонишкови. Дръж всички X11/Widget вызови в `EDSMotifBridge` зад ясно дефиниран нишков модел (един UI/X11 loop или контролиран executor), а фоновите операции (PAM проверки, индексация на файлове, IPC) връщай през структурирани събития към този loop.
2. **Не смесвай типове на шината в `EDSCore`**
   Ако утре добавиш D-Bus, Unix sockets или локален daemon мост, `dtpanel` и `dtfile` трябва да говорят с абстракция в `EDSMessaging` (напр. съобщения/схеми), а не директно с нисконивови C структури.
3. **Раздели `CShim` от `Platform` в `Package.swift`**
   Така можеш да слагаш специфични `linkerSettings` (`-lpam`, `-lXm`, `-lXt`, `-lX11`, `-lTT`) само където са нужни и да пишеш unit тестове за `EDSCore` и `EDSTheme` без работещ X сървър.
4. **Третирай `Assets/` като runtime данни, не като codegen**
   Дръж манифест/индекс (напр. JSON или генериран списък с имена на икони по време на build/install), а реалните файлове инсталирай в `$PREFIX/share/dt/icons` и `$PREFIX/share/dt/wallpapers` (с fallback към локалната папка при разработка).
5. **Версионирай съвместимостта с оригиналния CDE**
   Запази малък `Compat` слой (парсване на стари `.dt` / X resources и env променливи), за да не цапаш новите Swift модели с legacy quirks.

---

## Минимален скелет за `Package.swift`

```swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CDE",
    platforms: [.macOS(.v14)], // само за IDE/индексация при нужда; реалният таргет е Linux/FreeBSD
    products: [
        .executable(name: "dtpanel", targets: ["dtpanel"]),
        .library(name: "EDSCore", targets: ["EDSCore"]),
    ],
    targets: [
        .systemLibrary(name: "CPAM", path: "Sources/CShim/CPAM"),
        .systemLibrary(name: "CX11", path: "Sources/CShim/CX11"),
        .systemLibrary(name: "CMotif", path: "Sources/CShim/CMotif"),
        .systemLibrary(name: "CDBus", path: "Sources/CShim/CDBus", pkgConfig: "dbus-1"),

        .target(name: "EDSAuth", dependencies: ["CPAM"]),
        .target(name: "EDSMessaging", dependencies: ["CDBus"]),
        .target(name: "EDSMotifBridge", dependencies: ["CX11", "CMotif"]),

        .target(name: "EDSCore", dependencies: []),
        .target(name: "EDSTheme", dependencies: ["EDSCore"]),
        .target(name: "Kits", dependencies: ["EDSCore"]),

        .executableTarget(
            name: "dtpanel",
            dependencies: ["EDSCore", "EDSTheme", "Kits", "EDSMotifBridge", "EDSMessaging"]
        ),
    ]
)
```

---

## Практичен ред за миграция

1. Първо стабилизирай границата **`CShim` → `Platform`** за `dtpanel` (най-видимият таргет).
2. Изнеси общите типове за пътища, теми и икони в `EDSCore` / `Kits`.
3. Едва след като имаш 2–3 работещи `dt*` приложения, унифицирай `EDSMessaging` и `EDSAuth` интерфейсите.
---

## Реализация

Целият Swift код на EDS е в този пакет: един `Package.swift`, една
компилация. Предишните 22 пакета от `libs/` и `programs/` са преместени тук
с историята си. Имената на модулите не са сменени, затова `import`-ите
остават същите; сменено е само мястото им по слоевете.

| Слой | Модули |
| :--- | :--- |
| `Sources/CShim/` | `CX11`, `CXext`, `CXpm`, `CSM`, `CICE`, `CCairo`, `CPAM`, `CNLTypes`, `DtTermSystem`, `DtTermPango`, `DtTermWideChar`, `CDBus` |
| `Sources/Platform/EDSMotifBridge/` | `MotifX11`, `MotifGraphics`, `MotifControls` |
| `Sources/Platform/SVGRendering/` | SVG през librsvg, отворена по време на работа |
| `Sources/Platform/EDSMessaging/` | `EDSBus`: D-Bus session шината (над libdbus-1, shim `CShim/CDBus`); ToolTalk е премахнат |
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
