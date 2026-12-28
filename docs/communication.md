# Комуникация между процесите

Програмите на средата нямат обща памет. Те се разбират по пет начина:

```mermaid
flowchart LR
    subgraph ways["Начини"]
        direction TB
        P["<b>X свойства и съобщения</b><br/>прозорци, сесия, цветове"]
        S["<b>X селекции</b><br/>копиране, влачене, работни пространства"]
        D["<b>D-Bus</b><br/>заявки и известия"]
        I["<b>XSMP</b><br/>запазване на сесията"]
        F["<b>Файлове</b><br/>настройки"]
    end
```

| Искам да… | Начин |
|---|---|
| поискам нещо от друга програма или да я отворя | D-Bus заявка |
| съобщя, че нещо се е променило | D-Bus известие |
| предам файлове или текст с мишката или през буфера | X селекции |
| кажа нещо за свой прозорец | X свойство по ICCCM или EWMH |
| запазя настройка, която друга програма следи | Файл |

## D-Bus

Кодът е в модула `CDEBus`, класът е `DesktopBus`. Операциите пазят имената си от стария ToolTalk.

| Вид | Адрес | Кой получава |
|---|---|---|
| **Заявка** | метод на `org.cde.Handler.<ОПЕРАЦИЯ>`, път `/org/cde/Handler` | Една програма, която връща отговор |
| **Известие** | сигнал `org.cde.Notice.<ОПЕРАЦИЯ>`, път `/org/cde/Notice` | Всички, които го следят |

Аргументите са с тип `(s a(siay))`: файл и списък от (вид, посока, байтове). Програма приема заявка, като заеме името `org.cde.Handler.<ОПЕРАЦИЯ>`.

### Операции с обработчик

| Операция | Вид | Обработва | Действие |
|---|---|---|---|
| `Control_Panel` | заявка | `dtcontrol` | Отваря контролния панел на дадена страница |
| `Task_Manager` | заявка | `dttaskman` | Показва прозореца |
| `XSession_Exit` | заявка | `dtsession` | Край на сесията |
| `Save_Session` | заявка | `dtsession` | Запазва сесията |
| `Resources_Reload` | заявка | `dtsession` | Чете отново X ресурсите |
| `Display_Lock` | заявка | `dtsession` | Приема се, но заключването още не е направено |
| `DtDtsCache` | заявка | `dtdbcache` | Проверява `.dt` файловете; пуска се от D-Bus при нужда |
| `Panel_Applets_Changed` | известие | `dtwm`, `dtcontrol`, `dtpanel` | Четат отново `~/.dt/panel-applets` |
| `DtActivity_Beginning`, `DtActivity_Began` | известие | никой от проекта | Начало и край на запазване |

Външни интерфейси:

| Име | Програма |
|---|---|
| `org.freedesktop.Notifications` | `dtwm`, ако друга програма не го е заела |
| `org.freedesktop.ScreenSaver`, метод `Lock` | `dtsession`, със същото ограничение за заключването |

### Операции без обработчик

Файловете в `cde/programs/types/` съдържат действия, чиито съобщения днес никоя програма от проекта не приема. Такова действие завършва с грешка, освен ако друга програма не заеме името:

- работа с файлове: `DtFile_Move`, `DtFile_Copy`, `DtFile_Link`, `DtFile_PutOnWorkspace`, `DtTrash_Empty`, `DtTrash_Remove`, `DtTools_Show`
- отваряне на данни: `Display`, `Edit`, `Print`, `Instantiate`
- други: `DtPanel_Restore`, `DtTerminal_New`, `DtInfo_LoadInfoLib`, `DtInfo_ShowInfoAtLoc`

Работата с файлове и кошчето през прозореца на `dtfile` не минава през тези съобщения и не е засегната.

### Пример: промяна в контролния панел

```mermaid
sequenceDiagram
    actor U as Потребител
    participant C as dtcontrol
    participant F as ~/.dt/panel-applets
    participant B as D-Bus
    participant W as dtwm

    U->>C: скрива аплета за батерия
    C->>F: записва applets.hidden
    C->>B: известие Panel_Applets_Changed
    B->>W: сигнал
    W->>F: чете файла
    W->>W: прерисува панела
    B->>C: същият сигнал, пропуска се по номера на процеса
```

### Как се добавя операция

1. Ако я ползва кодът на няколко програми, добави името ѝ в `DesktopOperation` (`CDEBus/DesktopOperations.swift`).
2. В програмата, която я обработва, извикай `bus.handle([...])` за заявка или `bus.observe([...])` за известие.
3. Обработчикът работи в нишката на шината. Върни се в X нишката с `mailbox.post`, преди да пипаш прозорци.
4. Ако D-Bus трябва сам да пуска програмата, добави я в `busActivated` в `cdeinstall/Contents.swift`.

## X свойства и съобщения

### Сесия

`dtsession` има невидим прозорец. Другите програми го намират по свойството `_DT_SM_WINDOW_INFO` на основния прозорец (root).

```mermaid
flowchart LR
    dtwm -->|"_DT_WM_READY<br/>_DT_WM_EXIT_SESSION<br/>_DT_WM_LOCK_DISPLAY"| win(("сесиен<br/>прозорец"))
    dtpanel -->|"_DT_WM_EXIT_SESSION<br/>_DT_WM_LOCK_DISPLAY"| win
    dtstyle -->|"_DT_SM_*_INFO<br/>_DT_SM_SAVE_TO_HOME<br/>_DT_SM_RESTORE_DEFAULT"| win
    win --> dtsession
```

| Свойство на root | Кой го пише | Значение |
|---|---|---|
| `RESOURCE_MANAGER` | `dtsession` | X ресурсите за всички програми |
| `_DT_SM_PREFERENCES` | `dtsession` | Ресурсите, добавени от самата сесия |
| `_DT_RESTORE_MODE`, `_DT_RESTORE_DIR` | `dtsession` | Коя сесия е възстановена и откъде |
| `_DT_SAVE_MODE` | `dtsession` | Къде се запазва в момента |

### Цветове

`dtsession` държи селекцията `Customize Data:<екран>`. Програмите на Motif питат през нея за цветовете на палитрата.

### Работни пространства

`dtwm` публикува `_NET_CURRENT_DESKTOP` и другите свойства на EWMH, както и по-старите `_DT_WORKSPACE_LIST` и `_DT_WORKSPACE_CURRENT`. Друга програма сменя пространството със заявка в `_DT_WM_REQUEST`. От кода това се прави с `WorkspaceClient` в `MotifDtSvc`.

## Копиране и влачене

| Какво | Формат |
|---|---|
| Текст | `CLIPBOARD` и `PRIMARY` |
| Файлове през буфера | `x-special/gnome-copied-files` и `text/uri-list` |
| Влачене на файлове | XDND, версия 5 |

Форматите са общоприети, затова работят и с файлови мениджъри на други среди. Влачене вътре в един прозорец на `dtfile` минава по същия път.

## Действия

Действие от `.dt` файл стига до програма по два пътя:

```mermaid
flowchart TB
    click["Бутон в панела"] --> reg["<b>ActionRegistry</b><br/>DtPanelCore"]
    form["Програма или dtaction"] --> inv["<b>ActionInvoker</b><br/>DtSvc"]
    reg -->|"COMMAND"| sh["Команда за /bin/sh"]
    reg -->|"TT_MSG"| dta["dtaction"] --> inv
    inv --> ask["Въпроси към потребителя<br/>ActionDialogs"]
    ask --> plan["<b>ActionPlanner</b><br/>DtSvcCore"]
    plan -->|"COMMAND"| launch["CommandLauncher"]
    plan -->|"TT_MSG"| send["MessageSender"] --> bus["D-Bus"]
```

Панелът ползва по-леката пътека, защото не му трябват въпроси и типове данни.

## Файлове като комуникация

| Файл | Пише | Следи |
|---|---|---|
| `~/.dt/dtfile/desktop.json` | `dtstyle`, `dtfile` | `dtfile -desktop` чрез inotify или kqueue |
| `~/.dt/panel-applets` | `dtwm`, `dtcontrol` | чрез `Panel_Applets_Changed` |
| `.desktop` файловете | инсталираните програми | `dtwm` за Launch менюто |
