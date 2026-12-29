# Рисуване, събития и нишки

## Път на едно рисуване

```mermaid
flowchart LR
    ev["Събитие"] --> state["Промяна в състоянието"]
    state --> damage["<b>CDEGeometry</b><br/>кои правоъгълници са остарели"]
    damage --> paint["<b>CairoDrawing</b>, <b>Controls</b><br/>рисуване в RasterSurface"]
    paint --> blit["<b>XImageBlitter</b><br/>само промененото"]
    blit --> x["X сървър"]
```

Пикселите се рисуват в паметта на програмата и се качват готови. За растери от 64 KB нагоре се ползва споделена памет (MIT-SHM), когато сървърът е на същия компютър.

## Цикъл на събитията

`X11EventLoop` в модула `MotifX11` е сърцето на почти всяка програма с прозорец.

```mermaid
flowchart TB
    dispatch["<b>1. Обработка</b><br/>до 256 събития наведнъж;<br/>поредните движения на мишката се сливат"]
    commit["<b>2. Показване</b><br/>таймери, прерисуване на отбелязаното,<br/>едно изпращане към сървъра"]
    wait["<b>3. Чакане</b><br/>poll без ограничение<br/>или до следващия таймер"]
    dispatch --> commit --> wait
    wait -->|"X събитие"| dispatch
    wait -->|"резултат от нишка"| dispatch
    wait -->|"друг файл: XSMP, терминал"| dispatch
    wait -->|"таймер"| dispatch
```

Следствия за кода:

- Обработчикът на събитие **отбелязва** промяната, а не рисува веднага.
- Много събития водят до едно рисуване.
- Ако няма събития и таймери, програмата не ползва процесор.

| Клас | Задача |
|---|---|
| `XEventRouter` | Намира чий е прозорецът и предава събитието |
| `TimerScheduler` | Именувани таймери, без отделна нишка |
| `RepaintQueue` | Прозорците, чакащи прерисуване |
| `MainThreadMailbox` | Връща работа от друга нишка в X нишката |

## Частично прерисуване

Има два подхода според прозореца.

**Контроли.** `ControlWindow` и `FormWindow` пазят пикселите си. Контрола казва кой правоъгълник се е променил, а `DamageRegion` събира съседните.

**Сцена.** `PaintedScene` се ползва в `dtfile`, `dtpad`, `dticon` и `dtpanel`. Програмата описва целия прозорец като списък от части, а сцената сравнява новия списък с предишния:

```mermaid
flowchart LR
    old["Предишен списък"] --> cmp{"Сравнение"}
    new["Нов списък:<br/>част = място + вид"] --> cmp
    cmp -->|"еднакви"| none["Нищо не се рисува"]
    cmp -->|"разлика"| rects["Рисуват се само<br/>променените правоъгълници"]
```

> **Важно:** всичко, което променя вида на част, трябва да е в нейния `Look` тип (`FileLook`, `PadLook`, `IconLook`, `PanelLook`). Ако го няма там, промяната няма да се покаже на екрана.

## Нишки

```mermaid
flowchart LR
    subgraph xt["X нишка"]
        loop["X11EventLoop"]
        win["Прозорци и състояние"]
        loop --> win
    end
    subgraph workers["Работни нишки"]
        icons["Икони, снимки"]
        files["Четене на файлове"]
        cmds["Външни команди"]
    end
    win -->|"BackgroundWork.run"| workers
    workers -->|"MainThreadMailbox.post"| loop
    subgraph busT["Нишка на шината"]
        dbus["DesktopBus върху SerialLoop"]
    end
    dbus -->|"MainThreadMailbox.post"| loop
```

Правила:

1. Xlib, прозорците и състоянието на програмата се ползват само от X нишката.
2. Бавна работа се пуска с `CDEWork`, а резултатът се връща с `mailbox.post`.
3. В дълго работещи програми не се ползват `DispatchQueue.global()`, `concurrentPerform` и `Task`.
4. Cairo е безопасен в друга нишка, ако тя има собствен контекст.

| Средство в `CDEWork` | Кога |
|---|---|
| `BackgroundWork.run` | Кратка работа с край; най-много 4 едновременно |
| `BackgroundWork.parallel` | Сметки, разделени между ядрата; най-много 4 нишки заедно с викащата |
| `BackgroundWork.dedicated` | Работа, която чака нещо друго, или отделен цикъл |
| `SerialLoop` | Поредна работа с таймери и файлове извън X нишката |

`dtsession` е изключение: той надзирава процеси, ползва няколко нишки и пази състоянието си със заключвания.

## Контроли

Модулът `MotifControls` предлага готови форми:

```mermaid
classDiagram
    class FormWindow {
        +layout()
        Tab и Return
    }
    class FormControl {
        +rect
        рисува само себе си
    }
    FormWindow "1" o-- "*" FormControl
    FormControl <|-- FormButton
    FormControl <|-- FormLabel
    FormControl <|-- FormField
    FormControl <|-- FormList
    FormControl <|-- FormCheckBox
    FormControl <|-- FormRadioGroup
    FormControl <|-- FormSlider
    FormControl <|-- FormTextArea
    FormControl <|-- FormMenuBar
    FormControl <|-- FormOptionMenu
    FormControl <|-- FormGroup
    FormControl <|-- FormCanvas
    FormWindow <|-- MessageForm
    FormWindow <|-- FileSelectionForm
```

`FormCanvas` е за собствено рисуване вътре във форма. `CascadeMenu` прави Launch менюто.

## Мащаб за плътни екрани

`DisplayScale` дава цяло число 1 или 2. Програмите работят в логически пиксели, а умножението става при растерите, прозорците и събитията. Стойността идва от `CDE_SCALE`, после от `Xft.dpi`, накрая от размера на екрана.

`dtwm` смята рамките във физически пиксели, защото размерът им може да е нечетен.

## Икони и снимки

```mermaid
flowchart TB
    name["Име на икона, напр. Dtcalc"] --> loc["<b>IconLocator</b>"]
    loc --> svg{"Има ли SVG?"}
    svg -->|"да"| cache{"Нарисувана ли е вече?"}
    cache -->|"да"| read["~/.cache/cde/svg"]
    cache -->|"не"| rsvg["librsvg, после запис в кеша"]
    svg -->|"не"| old["Стари XPM и XBM икони"]
    read --> mem["<b>DesktopIconCache</b><br/>в паметта, с ограничение"]
    rsvg --> mem
    old --> mem
```

Старите имена на CDE се превеждат към имената на freedesktop в `IconNames`. Иконите на приложенията следват този ред (`IconThemeResolver`):

1. картина от `assets/icons` за самото приложение или за неговия вид документ, например `x-office-spreadsheet` за LibreOffice Calc (`ApplicationIcons`);
2. собствената икона на приложението от системните теми;
3. картина от `assets/icons` за вида програма, накрая за категорията.

Размерът на текста (`TextScale`) се прилага в `CairoDrawing.fontSize`. Затова не викай `cairo_set_font_size` направо.

Тапетът се пази готов в `~/.cache/cde/wallpaper` и се чете направо от файла, без копие в паметта на процеса.

## Измерване

`dtperf` измерва паметта, процесорното време и събужданията на програмите. Описан е в [Инструменти](packages/tools.md#dtperf).
