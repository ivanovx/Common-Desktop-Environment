# Core: логика без прозорци

[← Към съдържанието](../README.md)

11 модула в `cde-swift/Sources/Core`. Никой от тях не използва X11, Cairo или D-Bus, затова се тестват без графична среда.

```mermaid
flowchart BT
    SP[CDESystemPaths]
    RES[CDEResources]
    FD[CDEFreedesktop] --> SP
    IMG[CDEImages] --> SP
    WM[DtwmCore] --> SP
    WM --> RES
    subgraph free["Без зависимости"]
        VER[CDEVersion]
        TXT[CDEText]
        WORK[CDEWork]
        SVC[DtSvcCore]
        GEO[CDEGeometry]
        THEME[MotifTheme]
    end
```

## Общи

### CDEVersion
Версията, авторът и авторските права (`CDEVersion`) и благодарностите към създателите на CDE (`CDECredits`) на едно място. Ползват я `cdeinstall`, `dtwm`, `dtsession`, `dtcontrol`, `dtwelcome` и `dttaskman`.

### CDEText
Подреждане на имена (`NameOrder`) и изписване на час и дата (`TimeText`), числа и валути по правилата на даден език (`LocaleFormats`), без да се зарежда ICU. ICU би добавила много памет във всяка програма.

### CDEWork
Фонова работа без глобалните опашки на GCD:

| Тип | Роля |
|---|---|
| `BackgroundWork` | Пуска работа извън X нишката |
| `SerialLoop` | Последователна опашка на собствена нишка |
| `SignalWatcher` | Превръща сигналите на Unix в обикновени извиквания |
| `WorkerThread` | Нишка с малък стек |
| `Lock` | Заключване |
| `MonotonicClock` | Време, което не се влияе от сверяване на часовника |

Как се използват: [Рисуване, събития и нишки](../rendering.md).

### CDESystemPaths
Къде системата държи файловете си. На FreeBSD пакетите са под `/usr/local`, на Linux под `/usr`. Кодът пита `SystemPaths`, вместо да изписва пътя.

## Данни и настройки

### CDEFreedesktop
Стандартите на freedesktop.org: `DesktopEntry` (файлове `.desktop`), `Autostart`, `MimeTypes`, `MimeApplications`, `KeyFile`, `BaseDirectories` (`XDG_*`). Ползват го `dtfile`, `dtsession` и `DtPanelCore`.

### DtSvcCore
Сърцевината на старата библиотека libDtSvc. Код: `Core/CDECore/DtSvcCore`.

| Тип | Роля |
|---|---|
| `DatabaseReader`, `DesktopDatabase` | Четат файловете `.dt` |
| `Action`, `ActionPlanner` | Действията и какво точно да се изпълни с дадени аргументи |
| `DataTypes` | Разпознават файл по име, права и съдържание |
| `CDEPaths`, `DatabasePath`, `SessionDirectories` | Папките на CDE |
| `ShortCommand` | Пуска кратка команда и връща изхода ѝ |
| `MessageLog` | Дневник на грешките |
| `MotifColorCalculation` | Смята светлия, тъмния и натиснатия цвят по правилата на Motif |

Планирането и изпълнението са разделени: тук се решава *какво* да се пусне, а [DtSvc](kits.md#dtsvc) го пуска.

### CDEResources
`ResourcePattern`: сравнява X ресурс като `Dtwm*icon.background` с име на ресурс.

### DtwmCore
Логиката на прозоречния мениджър: настройки и меню от `.dtwmrc`, геометрия, състояние на работните пространства (`WorkspaceState`), протоколът между dtwm и програмите, известия и запис на сесията (`SessionStore`). Повече: [Прозоречен мениджър](../window-manager.md).

## Рисуване

### CDEGeometry
`PixelRect`, `DamageRegion`, `PaintedScene`, `ScenePart`, `SceneShift`, `SceneDamage`: сравняват предишната и новата картина и намират кое трябва да се прерисува. Оттук идва [частичното прерисуване](../rendering.md).

### CDEImages
Четене на XPM и XBM, четене и запис на курсори (`XcursorFile`), `RGBAImage`, `VectorPath`, имена на цветове.

### MotifTheme
Палитрата и шрифтовете на темата. Код: `Core/CDETheme/MotifTheme`.
