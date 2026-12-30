# Platform: X11, Cairo, D-Bus и PAM на Swift

[← Към съдържанието](../README.md)

Седем модула в `cde-swift/Sources/Platform`. Те превръщат библиотеките на C в удобни Swift типове. Над този слой повечето код не трябва да вика C функции направо.

```mermaid
flowchart BT
    subgraph core["Core"]
        WORK[CDEWork]
        GEO[CDEGeometry]
        IMG[CDEImages]
        TH[MotifTheme]
    end
    subgraph shim["CShim"]
        CX[CX11, CXext]
        CC[CCairo]
        CB[CDBus]
        CI[CICE]
        CP[CPAM, CLogin]
    end
    X11[MotifX11] --> CX
    X11 --> WORK
    GFX[MotifGraphics] --> X11
    GFX --> CC
    GFX --> GEO
    GFX --> IMG
    GFX --> TH
    CTL[MotifControls] --> GFX
    SVG[SVGRendering] --> CC
    BUS[CDEBus] --> CB
    BUS --> WORK
    ICE[CDEICE] --> CI
    PAM[PAMCore] --> CP
```

`MotifGraphics` използва и `CMemory`. Пълните списъци са в [таблицата](dependencies.md).

## Прозорци и рисуване

### MotifX11
Цикълът на събитията и всичко около връзката с X сървъра.

| Тип | Роля |
|---|---|
| `X11EventLoop` | Чака събития, таймери и файлови дескриптори |
| `XEventRouter` | Праща събитието на прозореца, за който е |
| `TimerScheduler` | Таймери |
| `MainThreadMailbox` | Връща резултат от фонова нишка в X нишката |
| `RepaintQueue` | Събира заявките за рисуване в една |
| `AtomTable`, `XProperties` | Атоми и свойства на прозорци |
| `DisplayScale` | Мащаб на екрана |
| `FolderWatch` | Следи папка за промени |
| `XkbRules` | Клавиатурните подредби |
| `ScreenSaverExtension` | MIT-SCREEN-SAVER: кога никой не ползва компютъра |

### MotifGraphics
Рисуване с Cairo в памет и изпращане към X. `RasterSurface` държи картината, `XImageBlitter` я праща (през `SharedSegment`, когато е голяма), `BevelColors` смята релефните ръбове, `TextShaping` и `TextRuns` подготвят текста, `ThemeCache` пази ресурсите на темата.

### MotifControls
Контролите с вид на Motif: `FormWindow` и елементите `Form…`, `ControlWindow`, `CascadeMenu`, `PanelControls`, `WidgetTree`. Моделите им са отделени от рисуването, затова имат тестове (`MotifControlsTests`).

### SVGRendering
Рисува SVG икони с `librsvg`. Библиотеката се зарежда с `dlopen` при първата нужда.

## Услуги

### CDEBus
D-Bus върху `libdbus-1`: връзка, методи, сигнали, имена. Код: `Platform/CDEMessaging/CDEBus`. Кой какво изпраща: [Комуникация](../communication.md).

### CDEICE
Поставя собствен обработчик на грешките на ICE. Без него libICE спира процеса, когато някоя програма прекъсне връзката.

### PAMCore
Собствена реализация на PAM: чете настройките и изпълнява стека от модули. Код: `Platform/CDEAuth/PAMCore`. Излиза и като библиотека `libpam-swift.so` с интерфейса на C. Ползват го `DtLoginCore` и `dtlock`. `PasswordHelper` проверява паролата на самия потребител, когато процесът не е root. Повече: [Вход в системата](../login.md).
