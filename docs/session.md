# Сесия

`dtsession` е първата програма на средата след входа и последната, която спира. Кодът е в `cde-swift/Sources/Apps/dtsession/DtSessionSwift/`.

## Преди dtsession: скриптът Xsession

```mermaid
flowchart LR
    log["Дневник<br/>~/.dt/startlog"] --> env["Променливи<br/>на средата"]
    env --> prof["~/.dtprofile"]
    prof --> xd["Xsession.d/*"]
    xd --> hello["dthello"]
    hello --> paths["dtsearchpath"]
    paths --> shell["профилът на обвивката,<br/>ако DTSOURCEPROFILE=true"]
    shell --> start["dtsession"]
```

`dtsearchpath` задава пътищата за търсене на действия, икони и помощ. Ако `~/.dtprofile` липсва, той се създава от `sys.dtprofile`.

## Части на dtsession

```mermaid
flowchart TB
    main["main"] --> plan["<b>StartupPlan</b><br/>какво да се пусне"]
    main --> mgr["<b>SessionManager</b><br/>пътища, ресурси, настройки"]
    main --> sup["<b>SessionSupervisor</b><br/>процесите и редът"]
    sup --> mgr
    sup --> win["<b>SessionWindow</b><br/>разговор с dtwm и dtstyle"]
    sup --> xsmp["<b>XSMPSessionServer</b><br/>запазване на програмите"]
    sup --> msg["<b>SessionMessaging</b><br/>заявки по D-Bus"]
    sup --> color["<b>ColorServer</b><br/>цветове от палитрата"]
    sup --> scripts["<b>SessionScriptRunner</b><br/>sessionetc, sessionexit"]
    sup --> child["<b>SessionChild</b><br/>пуснатите програми"]
    sup --> lock["<b>ScreenLocker</b><br/>пуска и пази dtlock"]
    win --> idle["<b>IdleScreen</b><br/>скрийнсейвър и време за заключване"]
```

## Стартиране

```mermaid
sequenceDiagram
    participant S as dtsession
    participant X as X сървър
    participant B as D-Bus
    participant W as dtwm
    participant D as dtfile -desktop
    participant C as Други програми

    S->>S: избира сесия: current, home или системна
    S->>X: зарежда ресурсите с xrdb
    S->>X: сесиен прозорец, цветове, мишка, клавиатура
    S->>S: отваря XSMP, задава SESSION_MANAGER
    S->>B: пуска шината, ако няма, и приема заявки
    S->>W: пуска dtwm
    W->>X: поема прозорците и показва панела
    W-->>S: _DT_WM_READY
    S->>C: възстановява запазените програми
    S->>D: пуска работния плот
    S->>C: XDG autostart
    S->>C: скрипт sessionetc
```

`dtsession` чака `_DT_WM_READY` до 15 секунди. Ако съобщението не дойде, запазените програми, работният плот и XDG autostart не се пускат, но сесията продължава.

Какво се пуска, решават по ред: командният ред, ресурсите и стойностите по подразбиране.

| Ресурс | По подразбиране | Значение |
|---|---|---|
| `Dtsession*wmStartupCommand` | `dtwm-swift` | Прозоречен мениджър |
| `Dtsession*desktopStartupCommand` | `dtfile -desktop` | Работен плот; `none` го изключва |
| `Dtsession*panelStartupCommand` | няма | Отделен панел вместо вградения |
| `Dtsession*waitWmTimeout` | `15` | Секунди за изчакване, от 1 до 300 |

`dtsession --dry-run` показва избора, без да пуска нищо.

## Коя сесия се възстановява

```mermaid
flowchart TB
    start["Без опция -session"] --> c{"Има ли запазена<br/>~/.dt/sessions/current?"}
    c -->|"да"| cur["Текуща сесия"]
    c -->|"не"| h{"Има ли запазена<br/>~/.dt/sessions/home?"}
    h -->|"да"| home["Начална сесия"]
    h -->|"не"| sys["Системна: sys.session"]
```

- **Текущата** (current) се записва при всеки изход.
- **Началната** (home) е избрано от потребителя състояние, което се записва от Style Manager.

| Файл в папката на сесията | Съдържание |
|---|---|
| `dtsession.db` | Програмите и командите им |
| `dt.resources` | X ресурси |
| `dt.settings` | Мишка, клавиатура, звук, екран |

Поддържа се и старият файл `dt.session` на CDE 1.0.

## Запазване и изход

```mermaid
sequenceDiagram
    actor U as Потребител
    participant W as dtwm
    participant S as dtsession
    participant P as Програми с XSMP
    participant O as Стари програми

    U->>W: Изход
    W->>S: _DT_WM_EXIT_SESSION
    S->>S: мести старата папка в current.old
    S->>O: WM_SAVE_YOURSELF
    O-->>S: обновена WM_COMMAND
    S->>P: SaveYourself
    alt програма отказва изхода
        P-->>S: отказ
        S->>S: връща старата папка
        S-->>W: сесията продължава
    else всички са готови
        P-->>S: SaveYourselfDone
        S->>S: записва dtsession.db, dt.settings, dt.resources
        S->>S: скрипт sessionexit
        S->>P: SIGTERM, след 5 s SIGKILL
    end
```

За програмите с XSMP се чака до 15 секунди. Ако времето изтече, се записва това, което са успели да съобщят.

Изход може да поиска и заявката `XSession_Exit` по D-Bus, както и сигналите `SIGTERM`, `SIGINT` и `SIGHUP`.

## Заключване и скрийнсейвър

```mermaid
sequenceDiagram
    participant X as X сървър
    participant S as dtsession
    participant L as dtlock
    participant P as PAM

    alt менюто, панелът или D-Bus
        X->>S: _DT_WM_LOCK_DISPLAY, Display_Lock
    else никой не ползва компютъра
        X->>S: MIT-SCREEN-SAVER: сейвърът се включи
        S->>S: пуска действието на сейвъра, чака времето за заключване
    end
    S->>L: пуска dtlock
    L->>X: прозорец над всичко, взема клавиатурата и мишката
    loop докато паролата е грешна
        L->>P: проверява паролата в отделна нишка
        P-->>L: отговор
    end
    L-->>S: код 0
```

- Екранът остава заключен, докато `dtlock` не върне код 0. Ако спре по друга причина, `dtsession` го пуска отново.
- Ако системата не може да провери парола, екранът не се заключва и потребителят вижда съобщение.
- Времената се избират в Style Manager, раздел Screen. Без избор няма автоматично заключване.
- Времето без действие го мери X сървърът, затова `dtsession` не се буди, а програма за филми може да спре сейвъра.
- Сейвърът рисува в прозорец над заключения екран. Първият клавиш го маха и се вижда диалогът за парола.

| Ресурс | Значение |
|---|---|
| `dtsession*extension.saverTimeout` | Минути до скрийнсейвъра; `0` го изключва |
| `dtsession*extension.lockTimeout` | Минути до заключването; `0` го изключва |
| `dtsession*extension.cycleTimeout` | Минути до следващия сейвър |
| `dtsession*extension.saverList` | Действията на сейвърите |
| `dtsession*extension.random` | Случаен ред |

## Когато dtwm спре неочаквано

`dtsession` не приема спирането на прозоречния мениджър за изход на потребителя. Пуска го отново най-много 2 пъти за цялата сесия. След това запазва и приключва сесията.

Краят на другите програми, включително на работния плот, не засяга сесията.

## Еднакъв вид за чуждите програми

`dtsession` задава следните променливи, ако потребителят не ги е задал:

| Променлива | Ефект |
|---|---|
| `GTK_CSD=0` | GTK 3 оставя рамката на dtwm |
| `MOZ_GTK_TITLEBAR_DECORATION=system` | Firefox ползва системната заглавна лента |
| `QT_QPA_PLATFORMTHEME=gtk3` | Qt следва темата на GTK, ако приставката е инсталирана |
