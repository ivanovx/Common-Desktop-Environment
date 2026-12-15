# Техническа спецификация: Пренаписване на Motif Window Manager (`mwm` / `dtwm`) на Swift + Cairo върху X11

**Версия:** 1.0  
**Дата:** 14 декември 2026  
**Целеви операционни системи:** Debian GNU/Linux, FreeBSD  
**Основен стек:** Swift 6+, C-Interop (`libX11`, `libcairo`), X11 / ICCCM / EWMH  
**Референтен код:** [`cdesktopenv/mwm`](https://github.com/cdesktopenv/mwm) (`clients/mwm`)

---

## 1. Цел и обхват на проекта

Целта на проекта е пълно пренаписване на класическия **Motif Window Manager (`mwm`)** и специфичните му CDE разширения (`dtwm` поведение) на **Swift** с 2D рендеринг през **Cairo** върху **X11**, без зависимости от legacy библиотеките `libXm` (Motif) и `libXt` (X Toolkit Intrinsics).

### 1.1 Основни принципи
* **Визуална автентичност:** Запазване на характерните 3D релефни фасети (raised/sunken), ъглови и странични манипулатори за преоразмеряване, заглавна лента и менюта на Motif/CDE.
* **Модерен, чист код:** Структуриране в Swift Package Manager (Monorepo) с общ фундаментален модул (`DtCore`), споделен с `dtpanel` и бъдещите `dt*` приложения (`dtcalc`, `dtpad`, `dtfile`).
* **Висока производителност и нисък отпечатък:** Event-driven архитектура без polling в покой (~0% CPU при idle), минимална консумация на памет и кеширане на Cairo буферите.
* **Преносимост:** Еднаква компилация и работа на Debian (разработка/тестване) и FreeBSD (целева продукционна среда).

---

## 2. Системна архитектура

### 2.1 Структура на Swift Package (Monorepo)

```text
cde-swift/
├── Package.swift
├── Sources/
│   ├── CX11/                     # Системен C мост към X11 (Xlib, Xutil, Xatom, Xrandr)
│   │   └── include/
│   │       ├── cx11.h
│   │       └── module.modulemap
│   ├── CCairo/                   # Системен C мост към libcairo
│   │   └── include/
│   │       ├── ccairo.h
│   │       └── module.modulemap
│   ├── DtCore/                   # Споделен слой за всички компоненти на средата
│   │   ├── X11/
│   │   │   ├── X11Connection.swift
│   │   │   ├── X11Atoms.swift
│   │   │   └── X11ErrorHandler.swift
│   │   ├── Theme/
│   │   │   ├── CDEPalette.swift
│   │   │   └── MotifRenderer.swift
│   │   └── Config/
│   │       └── XResourcesReader.swift
│   ├── dtwm/                     # Прозоречен мениджър (Swift + Cairo)
│   │   ├── main.swift
│   │   ├── WindowManager.swift
│   │   ├── ManagedWindow.swift
│   │   ├── FrameDecorator.swift
│   │   ├── EventLoop.swift
│   │   ├── EWMHManager.swift
│   │   ├── ICCCMManager.swift
│   │   ├── WorkspaceManager.swift
│   │   ├── MenuEngine.swift
│   │   └── Config/
│   │       ├── MwmrcLexer.swift
│   │       ├── MwmrcParser.swift
│   │       └── ActionDispatcher.swift
│   └── dtpanel/                  # Съществуващ Swift панел (консуматор на DtCore)
└── Tests/
    └── DtwmTests/
2.2 Поток на данни и събития (Mermaid)
Mermaid
flowchart TD
    XServer["X11 Server (Xorg / Xephyr)"]
    EventLoop["Swift Event Loop (XNextEvent / DispatchSource)"]
    WM["WindowManager Core"]
    ClientMgr["ManagedWindow Registry"]
    Decorator["FrameDecorator (Cairo ImageSurface)"]
    EWMH["ICCCM / EWMH & Workspace Sync"]
    Panel["dtpanel (Swift) & dt* Apps"]

    XServer -- "MapRequest / ConfigureRequest / Input / Expose" --> EventLoop
    EventLoop --> WM
    WM --> ClientMgr
    WM --> EWMH
    ClientMgr -- "State / Focus / Resize" --> Decorator
    Decorator -- "ARGB32 -> XImage / Pixmap (XPutImage)" --> XServer
    EWMH -- "_NET_CLIENT_LIST / _NET_ACTIVE_WINDOW / Struts" --> XServer
    XServer <-- "ClientMessage / PropertyNotify" --> Panel
3. Функционални изисквания
3.1 Управление на прозорци (Core Window Management)
Инициализация и прихващане на Root прозореца:

Регистриране на собствен XSetErrorHandler за безопасно игнориране на асинхронни BadWindow / BadDrawable грешки.

Заявяване на SubstructureRedirectMask | SubstructureNotifyMask | ButtonPressMask | PropertyChangeMask върху DefaultRootWindow.

Проверка за вече активен window manager (ако XSelectInput върне BadAccess, изход с ясно съобщение).

Сканиране и осиновяване (XQueryTree) на вече съществуващи видими прозорци при стартиране.

Reparenting модел (Motif Frame):

За всеки управляван клиентски прозорец (override_redirect == false и не е DOCK/DESKTOP):

Създаване на родителски frame прозорец.

Добавяне на клиентския прозорец към SaveSet (XAddToSaveSet), за да не изчезнат прозорците при рестарт на WM.

Изпълнение на XReparentWindow(display, client, frame, borderWidth, titleHeight + borderWidth).

Интерактивни операции с мишка и клавиатура:

Преместване (Move) чрез влачене на заглавната лента или Alt + LeftClick (с опция за непрозрачно преместване или класическа Motif outline рамка).

Преоразмеряване (Resize) от 8-те зони (4 ъгъла и 4 страни) с промяна на X11 курсора (XC_top_left_corner, XC_sb_h_double_arrow и др.) и визуален индикатор за размерите (80x24 за терминали или WxH в пиксели).

Бутони в заглавната лента:

Ляв бутон (Window Menu): Отваря контекстно меню (Restore, Move, Size, Minimize, Maximize, Close).

Десни бутони: Minimize (иконифициране), Maximize (вкл./изкл.).

Двоен клик върху заглавната лента: Maximize или Shade (конфигурируемо).

Политики на фокус (Focus Policies):

explicit (Click-to-Focus — по подразбиране в CDE).

pointer (Focus-Follows-Mouse).

3.2 Рендеринг с Cairo (FrameDecorator)
Буфериране и производителност:

Рендерирането на декорациите се извършва в паметта чрез cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height).

Качването към X11 Pixmap / frame прозорец (XCreateImage + XPutImage) се изпълнява само при:

Първоначално създаване на рамката.

Промяна на размера (ConfigureNotify / Resize).

Промяна на фокуса (active <-> inactive).

Промяна на заглавието (_NET_WM_NAME / WM_NAME).

Натискане/пускане на декоративен бутон (pressed състояние).

При Expose събитие се копира директно кешираният Pixmap чрез XCopyArea без повторно извикване на Cairo.

Motif 3D фасети и цветови модел:

Изчисляване на 4 нюанса от базовия цвят на палитрата (background):

topShadowColor (светъл горен/ляв ръб)

bottomShadowColor (тъмен долен/десен ръб)

selectColor (фон при натиснат бутон)

foreground (цвят на текста и символите)

Визуална цел (референтна снимка на Java Desktop Environment):

Активната заглавна лента използва наситен синьо-лилав вертикален градиент, светъл текст и тънък светъл вътрешен кант, ограден от тъмносин външен ръб. Неактивните прозорци използват по-приглушен вариант на същата палитра, така че активният прозорец да се откроява.

Декоративните бутони са компактни и кръгли, с фин металически/релефен кант и ясни символи за минимизиране, максимизиране/възстановяване и затваряне. При hover бутонът получава дискретно осветяване, а при натискане — вдлъбнат релеф и съответстващ фон. Заглавната лента и рамката запазват Motif 3D фасетите, но използват по-мека, леко заоблена външна форма като в референцията.

Тази визуална посока се отнася само за декорациите на прозорците; тапетът, панелът и съдържанието на клиентските приложения не се рендерират от `dtwm`. Цветовете и състоянията остават конфигурируеми чрез палитрата и X Resources.

Стандартна дебелина на фасетите: 2px за външната рамка на прозореца и 1px–2px за бутоните и разделителите в заглавната лента.

3.3 Съвместимост със стандарти (ICCCM, EWMH и Motif Hints)
Стандарт / Свойство	Насока	Предназначение
_MOTIF_WM_HINTS	Четене	Контрол над декорации (border, resizeh, title, menu, minimize, maximize) и разрешени функции.
WM_PROTOCOLS	Четене / Изпращане	Поддръжка на WM_DELETE_WINDOW (чисто затваряне без XKillClient) и WM_TAKE_FOCUS.
WM_NORMAL_HINTS	Четене	Спазване на min_width, min_height, max_width, max_height, width_inc, height_inc (критично за dtterm).
WM_TRANSIENT_FOR	Четене	Разпознаване на диалогови прозорци, поставянето им над родителския прозорец и опростени рамки.
_NET_SUPPORTED	Публикуване	Обявяване на поддържаните EWMH атоми върху root прозореца.
_NET_CLIENT_LIST	Публикуване	Списък на всички управлявани прозорци (използва се от Taskbar-а на dtpanel).
_NET_ACTIVE_WINDOW	Двупосочно	Публикуване на фокусирания прозорец и обработка на ClientMessage за активиране от dtpanel.
_NET_WM_WINDOW_TYPE	Четене	Разпознаване на _NET_WM_WINDOW_TYPE_DOCK (за dtpanel), DIALOG, SPLASH, MENU.
_NET_WM_STRUT_PARTIAL	Четене	Резервиране на екранното пространство за dtpanel, така че максимизираните прозорци да не го покриват.
_NET_CURRENT_DESKTOP	Двупосочно	Управление на виртуалните работни пространства (Workspaces) и синхронизация с превключвателя в панела.
3.4 Конфигурационен парсер (mwmrc и X Resources)
Пренаписване на конфигурационния слой от cdesktopenv/mwm на чист Swift:

Поддръжка на mwmrc синтаксис:

Menu <Name> { ... } (Root меню при клик на десктопа, Window меню).

Keys <Name> { ... } (Клавишни комбинации, напр. Alt<Key>Tab, Alt<Key>F4).

Buttons <Name> { ... } (Действия с мишката върху root, frame, title, icon).

Вградени f.* функции (Action Dispatcher):

f.move, f.resize, f.minimize, f.maximize, f.restore, f.raise, f.lower, f.kill (close), f.focus_key, f.next_key, f.prev_key, f.exec (стартиране на команди), f.restart, f.quit_mwm.

Четене на ресурси (Mwm* / Dtwm*):

Четене от RESOURCE_MANAGER свойството на X11 или ~/.Xdefaults (напр. Dtwm*keyboardFocusPolicy, Dtwm*resizeBorderWidth, Dtwm*activeBackground, Dtwm*background).

4. Изисквания за изграждане (Build) на Debian и FreeBSD
4.1 Системни зависимости
На Debian:

Bash
sudo apt-get install -y build-essential pkg-config libx11-dev libxrandr-dev libcairo2-dev
На FreeBSD:

Bash
pkg install pkgconf libX11 libXrandr cairo
4.2 Конфигурация на Package.swift
Използване на .systemLibrary с pkgConfig, за да се избегнат твърдо зашити пътища (/usr/include срещу /usr/local/include):

Swift
// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "CDESwift",
    targets: [
        .systemLibrary(
            name: "CX11",
            pkgConfig: "x11 xrandr"
        ),
        .systemLibrary(
            name: "CCairo",
            pkgConfig: "cairo"
        ),
        .target(
            name: "DtCore",
            dependencies: ["CX11", "CCairo"]
        ),
        .executableTarget(
            name: "dtwm",
            dependencies: ["DtCore", "CX11", "CCairo"]
        )
    ]
)
5. План за разработка по фази
Фаза 1: Фундамент (DtCore) и минимален Reparenting WM
[ ] Настройка на CX11 и CCairo модулите и проверка на билда на Debian.

[ ] Реализация на X11Connection, X11Atoms и безопасен X11ErrorHandler.

[ ] Прихващане на SubstructureRedirectMask и базово reparent обгръщане на прозорци.

[ ] Тестване в Xephyr :2 -screen 1280x800 с xterm.

Фаза 2: Motif рендеринг с Cairo и интерактивност
[ ] Имплементация на MotifRenderer в DtCore (3D фасети, бутони, активна/неактивна палитра).

[ ] Кеширане на декорациите в X11 Pixmap и обработка на Expose.

[ ] Пълна логика за преместване (Move), 8-посочно преоразмеряване (Resize) и смяна на курсорите.

[ ] Обработка на бутоните в заглавната лента (Menu, Minimize, Maximize) и WM_DELETE_WINDOW.

Фаза 3: EWMH, Workspaces и интеграция с dtpanel
[ ] Поддръжка на _NET_WM_WINDOW_TYPE_DOCK и _NET_WM_STRUT_PARTIAL за долния Swift панел.

[ ] Публикуване на _NET_CLIENT_LIST и _NET_ACTIVE_WINDOW за списъка с прозорци в панела.

[ ] Имплементация на виртуални работни пространства (_NET_CURRENT_DESKTOP, _NET_WM_DESKTOP).

[ ] Поддръжка на XRandR при промяна на резолюцията на екрана.

Фаза 4: Конфигурация (mwmrc), менюта и пренос на FreeBSD
[ ] Лексер и парсер за .mwmrc / .dtwmrc и Mwm* / Dtwm* ресурси.

[ ] Контекстни менюта (Root Menu и Window Menu), рендерирани с Cairo.

[ ] Билд, оптимизация (swift build -c release) и интеграционен тест на FreeBSD.

6. Критерии за приемане (Acceptance Criteria)
Стабилност: Продължителна работа в X11 сесия при отваряне, затваряне, бързо преоразмеряване и убиване (kill -9) на клиентски прозорци без срив на dtwm.

Производителност: При липса на потребителска активност процесът dtwm използва 0% CPU (блокиран в XNextEvent / poll) и под 15–20 MB RSS RAM.

Съвместимост с dtpanel: Панелът се позиционира без рамка в долния край на екрана, максимизираните прозорци спират точно над горния му ръб, а превключването на прозорци и работни пространства от панела работи мигновено.

Съвместимост с legacy X11/Motif програми: Програми като xterm, xclock и класически CDE/Motif приложения зачитат WM_NORMAL_HINTS и _MOTIF_WM_HINTS коректно.