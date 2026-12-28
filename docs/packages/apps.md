# Програмите на средата

[← Към съдържанието](../README.md)

51 модула в `cde-swift/Sources/Apps`: 31 програми и 20 библиотеки. Повечето програми са разделени на две:

```mermaid
flowchart LR
    M["dtcalc<br/>прозорец, меню, клавиши"] --> C["DtCalcCore<br/>логика без X11"]
    M --> K["Kits и Platform"]
    T["DtCalcCoreTests"] --> C
```

Модулът с име `…Core` не отваря прозорец, затова тестовете го проверяват без X сървър.

## Преглед

| Програма | Роля | Модули |
|---|---|---|
| [`dtlogin`](#вход) | Вход в системата | `DtLoginCore`, `DtLoginX11`, `DtGreetUI`, `DtLogin`, `DtGreet`, `DtChooser` |
| [`dtsession`](#dtsession) | Мениджър на сесията | `DtSessionSwift` |
| [`dtwm`](#dtwm) | Прозоречен мениджър и панел | `Dtwm` (с `DtwmCore` от Core) |
| [`dtpanel`](#dtpanel) | Самостоятелен панел | `DtPanel` |
| [`dtfile`](#dtfile) | Файлов мениджър и работен плот | `DtFileCore`, `DtFile`, `DtCopy` |
| [`dtterm`](#dtterm) | Терминал | `DtTermCore`, `DtTerm` |
| [`dtpad`](#dtpad) | Текстов редактор | `DtPadCore`, `DtPad` |
| [`dticon`](#dticon) | Редактор на икони | `DTIcon` |
| [`dtcalc`](#dtcalc) | Калкулатор | `DtCalcCore`, `dtcalc` |
| [`dtcm`](#dtcm) | Календар | `DtCmCore`, `dtcm`, `dtcm_insert`, `dtcm_delete`, `dtcm_lookup` |
| [`dtstyle`](#dtstyle) | Вид на средата | `DtStyleCore`, `dtstyle` |
| [`dtcontrol`](#dtcontrol) | Настройки на системата | `DtControlCore`, `dtcontrol` |
| [`dttaskman`](#dttaskman) | Процеси и натоварване | `DtTaskCore`, `dttaskman` |
| [`dtcreate`](#dtcreate) | Създаване на действия | `DtCreateCore`, `dtcreate` |
| [`dtprintinfo`, `dtpdm`](#печат) | Печат | `DtPrintCore`, `dtprintinfo`, `DtPdmCore`, `dtpdm` |
| [`dtscreen`](#dtscreen) | Скрийнсейвъри | `DtScreenCore`, `dtscreen` |
| [`dthello`](#dthello) | Екран за добре дошли | `DtHelloCore`, `dthello` |
| [`dttools`](#dttools) | Команди без прозорец | виж по-долу |

## Процесите на средата

### Вход

Код: `Apps/dtlogin`. Описание: [Вход в системата](../login.md).

```mermaid
flowchart BT
    L[DtLogin<br/>демон, root] --> X[DtLoginX11]
    X --> C[DtLoginCore<br/>настройки, PAM, XDMCP]
    G[DtGreet<br/>екран за вход] --> UI[DtGreetUI]
    H[DtChooser<br/>избор на машина] --> UI
    UI --> C
    C --> P[PAMCore]
```

`DtLoginCore` е най-тестваният модул: 199 теста.

### dtsession

Код: `Apps/dtsession`. Пуска прозоречния мениджър и плота, запазва и възстановява програмите чрез XSMP. Инсталира се като `dtsession` и `dtsession-swift`. Опцията `--dry-run` показва какво би пуснал, без да го пуска. Описание: [Сесия](../session.md).

### dtwm

Код: `Apps/dtwm`. Рамки, работни пространства, преден панел и аплети в един процес. Един и същ модул се инсталира като `dtwm`, `dtwm-swift`, `mwm` и `mwm-swift`. Описание: [Прозоречен мениджър](../window-manager.md).

### dtpanel

Код: `Apps/dtpanel`. Предният панел като отделна програма, за среда с чужд прозоречен мениджър. При `dtwm` не е нужен, защото там панелът е вграден.

Опции: `--fp`, `--icons`, `--display`, `--workspaces`, `--exit-after`, `--no-wm`, `--demo`, `--dump`.

## Файлове и текст

### dtfile

Код: `Apps/dtfile`.

- `dtfile` отваря прозорец с папка, `dtfile -desktop` рисува работния плот, `dtfile -list` само изписва.
- `DtFileCore` държи логиката за папки, подреждане и файлови операции.
- `dtfile_copy` (модул `DtCopy`) копира и мести в отделен процес, така че прозорецът не чака.
- Типовете файлове идват от MIME базата чрез `CDEFreedesktop`.

### dtterm

Код: `Apps/dtterm`.

```mermaid
flowchart LR
    SH[обвивка] <--> PTY[PTYProcess]
    PTY --> BUF[TerminalBuffer<br/>DtTermCore]
    BUF --> R[PangoRenderer]
    R --> W[прозорец]
    W -- клавиши, XIM --> PTY
```

`DtTermCore` пази екрана (`TerminalBuffer`), историята (`Scrollback`) и клетките (`TerminalCell`). Кадрите са най-много един на 16 ms, а на бавна машина до един на 100 ms. Курсорът спира да мига след 10 секунди без действие, за да не буди процесора.

### dtpad

Код: `Apps/dtpad`. Текстов редактор. Документът и операциите върху него са в `DtPadCore`.

### dticon

Код: `Apps/dticon`. Рисува икони XPM и XBM. Няма отделен `Core` модул и тестове.

## Настройки

### dtstyle

Код: `Apps/dtstyle`. Видът на средата: цветове, шрифт, фон, клавиатура, мишка, звуков сигнал, екран, прозорци и начало на сесията. Всеки раздел е отделен прозорец.

### dtcontrol

Код: `Apps/dtcontrol`. Настройки на системата в един прозорец със страници: вид, клавиатура, мишка, звук, екран, дата и час, мрежа, Bluetooth, захранване, панел, начални програми и „Относно“. Работи само едно копие. Второто пускане показва първото чрез D-Bus.

### dttaskman

Код: `Apps/dttaskman`. Процеси, процесор, памет и видеокарта.

| Източник | Откъде чете |
|---|---|
| `ProcReader` | `/proc` на Linux |
| `PSReader` | `ps` на FreeBSD |
| `GraphicsReader` | AMD, Intel и NVIDIA (NVML) |
| `ProcessEnder` | Спира процес, при нужда със `sudo` или `su` |

### dtcreate

Код: `Apps/dtcreate`. Прави действие и тип файл с икона, без да се пише `.dt` на ръка. `DtCreateCore` чете и записва файловете (`ActionStore`, `DefinitionFile`, `IconFiles`).

## Малки програми

### dtcalc

Код: `Apps/dtcalc`. Смята със собствени числа (`BigNumber`, поне 55 цифри). Операциите се изпълняват в реда на въвеждане, без предимство на умножението, както в оригинала. Настройките са в `.dtcalcrc`.

### dtcm

Код: `Apps/dtcm`. Календар с изглед по ден, седмица, месец и година. Пази събитията като iCalendar в `~/.dt/calendars/`, поддържа повторения и внася стария формат Callog. `dtcm_insert`, `dtcm_delete` и `dtcm_lookup` правят същото от командния ред.

### Печат

Код: `Apps/dtprintinfo` и `Apps/dtpdm`. `dtprintinfo` показва принтерите и заданията с `lpstat` и `lpq` и ги спира с `cancel`. `dtpdm` настройва печата през CUPS: без файлове записва избора с `lpoptions`, с файлове ги печата с `lp`.

### dtscreen

Код: `Apps/dtscreen`. Скрийнсейвъри: `blank`, `flame`, `hop`, `life`, `logos`, `image`, `pyro`, `qix`, `rotor`, `swarm`, `worms`. Не заключва екрана.

### dthello

Код: `Apps/dthello`. Показва поздрав при вход.

## dttools

Код: `Apps/dttools`. Команди, които скриптовете и сесията ползват.

| Команда | Какво прави |
|---|---|
| `dtaction` | Изпълнява действие от командния ред |
| `dtexec` | Пуска команда и следи края ѝ |
| `dtdbcache` | Пази прочетената база от действия и я дава по D-Bus. D-Bus я пуска при нужда; спира след 30 секунди без работа. |
| `dtdspmsg` | Изписва преведено съобщение от каталог |
| `dtsearchpath` | Съставя пътищата за търсене на потребителя |
| `dtappgather` | Събира програмите за потребителя. Работи като root (setuid), затова е със статичен Swift. |
| `dttypes` | Показва типовете данни и защо файл е разпознат така |

Общата логика е в `DtSearchPaths`, `DtChildMonitor`, `DtAppGathering` и `DtMessageText`.
