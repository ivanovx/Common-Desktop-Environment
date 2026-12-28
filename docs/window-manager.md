# Прозоречен мениджър

`dtwm` управлява прозорците и рисува предния панел, известията и системната лента. Кодът е в `cde-swift/Sources/Apps/dtwm/Dtwm/`, а логиката без X11 е в `cde-swift/Sources/Core/DtwmCore/`.

Същият изпълним файл се инсталира и като `mwm`. Името, с което е пуснат, определя кои ресурси и кой системен файл с менюта да ползва.

## Части

```mermaid
flowchart TB
    subgraph app["Dtwm"]
        WM["<b>WindowManager</b><br/>състояние и обработка на събития"]
        Deco["<b>Decorations</b><br/>рамки"]
        FP["<b>FrontPanel</b><br/>панел"]
        Applets["<b>AppletTray</b><br/>аплети"]
        Tray["<b>SystemTray</b><br/>икони на чужди програми"]
        Notes["<b>NotificationPresenter</b><br/>известия"]
        Dialogs["<b>Dialogs</b><br/>менюта и диалози"]
        Bridge["<b>CDEIntegration</b><br/>работни пространства за други програми"]
        XSMP["<b>SessionInterop</b><br/>връзка с dtsession"]
    end
    subgraph core["DtwmCore"]
        Conf["MwmConfiguration<br/>менюта, клавиши"]
        Res["MwmResources<br/>X ресурси"]
        Geo["FrameLayout, WindowPlacement<br/>геометрия"]
        WS["WorkspaceState"]
        Store["SessionStore"]
    end
    WM --> Deco
    WM --> FP
    FP --> Applets
    FP --> Tray
    WM --> Notes
    WM --> Dialogs
    WM --> Bridge
    WM --> XSMP
    WM --> Conf
    WM --> Res
    WM --> Geo
    WM --> WS
    WM --> Store
```

`WindowManager` е разделен на разширения по теми, всяко в свой файл в `WindowManagement/`:

| Тема | Файлове `WindowManager+…` |
|---|---|
| Живот на прозореца | `Lifecycle`, `Iconify`, `Transients`, `ClientHints`, `Shutdown` |
| Място и ред | `Geometry`, `Stacking`, `Workspaces`, `Drag` |
| Вход от потребителя | `Input`, `Keyboard`, `Bindings`, `Actions`, `Focus` |
| Протоколи на X | `Events`, `Requests`, `Properties`, `EWMH`, `Selections`, `Extensions`, `Colormaps`, `ClientCommands` |
| Панел и диалози | `FrontPanel`, `Applets`, `LaunchMenu`, `Dialogs`, `Notifications`, `Decorations` |
| Връзка със средата | `Startup`, `EventLoop`, `Session`, `Bus` |

## Стартиране

1. Поема управлението на прозорците на екрана. Ако друг мениджър вече го прави, приключва с грешка.
2. Обявява възможностите си в `_NET_SUPPORTED` и работните пространства.
3. Прави панела и чете запазеното състояние на прозорците.
4. Слага рамки на прозорците, които вече са отворени.
5. Закача клавишите и бутоните от настройките.
6. Свързва се с XSMP и праща `_DT_WM_READY` към `dtsession`.

При няколко X екрана с `-multiscreen` или `-screens` всеки екран има свой `WindowManager` в отделна нишка.

## Живот на един прозорец

```mermaid
stateDiagram-v2
    [*] --> Withdrawn: програмата създава прозорец
    Withdrawn --> Normal: MapRequest, слага се рамка
    Normal --> Iconic: минимизиране
    Iconic --> Normal: възстановяване
    Normal --> Withdrawn: програмата го скрива
    Iconic --> Withdrawn: програмата го скрива
    Withdrawn --> [*]: прозорецът е унищожен
```

При минимизиране прозорецът остава в списъка на панела. Прозорец от друго работно пространство е скрит, но не е минимизиран.

Прозорците на работния плот (`_NET_WM_WINDOW_TYPE_DESKTOP`), лентите, менютата и подсказките не получават рамка.

## Рисуване на рамките

```mermaid
flowchart LR
    change["Промяна: фокус,<br/>заглавие, размер"] --> mark["Рамката се отбелязва"]
    mark --> batch["Край на групата събития"]
    batch --> key{"Различен ли е<br/>DecorationKey?"}
    key -->|"не"| skip["Нищо не се рисува"]
    key -->|"да"| raster["Рисуване с Cairo<br/>в работни нишки"]
    raster --> upload["Качване на лентите<br/>към X сървъра"]
```

Рамката е четири отделни ленти около прозореца. Пазят се готови, затова при `Expose` само се качват отново. Ако прозорецът не се вижда, рамката му не се рисува.

При влачене се прилагат най-много 60 стъпки в секунда. При промяна на размера `dtwm` изчаква програмата да нарисува предишния размер, ако тя поддържа `_NET_WM_SYNC_REQUEST`.

## Преден панел

Съдържанието на панела идва от записите `PANEL`, `BOX`, `CONTROL`, `SUBPANEL` и `SWITCH` във файловете `.fp`.

```mermaid
flowchart LR
    files["Файлове .fp"] --> reader["<b>FpReader</b><br/>текст към записи"]
    reader --> resolver["<b>FpResolver</b><br/>избор и дубликати"]
    resolver --> conf["<b>FpConfiguration</b><br/>дърво на панела"]
    conf --> layout["<b>PanelLayout</b><br/>координати"]
    layout --> draw["<b>FrontPanel</b><br/>рисуване"]
    dt["Файлове .dt"] -.->|"при първото щракване"| actions["<b>ActionRegistry</b>"]
    actions -.-> draw
```

При еднакви записи печели първият с `LOCKED`, а ако няма такъв, последно прочетеният. Файловете на потребителя се четат последни.

Кодът за четене е в `DtPanelCore`, затова отделният `dtpanel` показва същия панел.

### Аплети

| Аплет | Източник на данни в Linux | Във FreeBSD |
|---|---|---|
| Клавиатура | XKB и `setxkbmap` | същото |
| Wi-Fi | `/sys`, `/proc/net/wireless`, `nmcli` или `rfkill` | интерфейсите `wlan` |
| Bluetooth | `/sys`, `rfkill` | няма |
| Звук | `pactl`, после `amixer` | `pactl`, `amixer` или `mixer` |
| Батерия | `/sys/class/power_supply` | `sysctl` |
| Часовник | системното време | същото |

Аплет без съответния хардуер не се показва. Всеки аплет сам казва колко често да се обновява, а часовникът се буди веднъж в минута, освен ако показва секунди. Редът и скритите аплети са в `~/.dt/panel-applets`.

### Как се добавя аплет

1. Направи клас, който изпълнява протокола `PanelApplet`, в `FrontPanel/Applets/`.
2. Сложи четенето на данните в `DtPanelCore/Applets/`, за да се тества без X сървър.
3. Добави го в `AppletTray`: в списъка `all` и в `defaultOrder`.
4. Опиши го в `PanelAppletInfo` на `dtcontrol`, за да може да се скрива оттам.

## Launch меню

Менюто събира любими програми, инсталирани приложения по категории, менюто от `.mwmrc` и команди за сесията. Приложенията идват от `.desktop` файловете. Папките им се следят, затова новоинсталирана програма се появява без ново влизане.

## Настройки

```mermaid
flowchart LR
    ad["app-defaults/Dtwm"] --> R["<b>MwmResources</b>"]
    rm["RESOURCE_MANAGER<br/>на X сървъра"] --> R
    xrm["опция -xrm"] --> R
    sys["sys.dtwmrc"] --> C["<b>MwmConfiguration</b>"]
    usr["~/.mwmrc"] --> C
    R -->|"имена на менюта<br/>и клавишни групи"| C
```

- **X ресурсите** задават цветове, поведение и брой работни пространства (по подразбиране 4).
- **`.mwmrc`** задава менюта, клавиши и бутони с функциите `f.*`, например `f.exec` и `f.goto_workspace`.

Личният файл е `~/.mwmrc`. Друг файл се посочва с ресурса `configFile` или с променливата `MWMRC`.

Местата на прозорците се пазят в `~/.dtwm-swift/session.json`.

## Стандарти

| Стандарт | Състояние |
|---|---|
| ICCCM | Състояния, размери, фокус, цветови карти |
| EWMH | Списък на прозорци, цял екран, работни пространства, типове, синхронизация. Липсват `_NET_WM_FULLSCREEN_MONITORS` и навиването на прозорец. |
| Motif | `_MOTIF_WM_HINTS`, клиентски команди, протоколът WSM за работни пространства |
| Системна лента | System Tray Protocol и XEMBED, без StatusNotifier |
| Известия | `org.freedesktop.Notifications` с действия, текст и снимка |

Съответствието се проверява с инструмента `ewmhcheck`.
