# Програмите на средата

[← Към съдържанието](../README.md)

57 модула в `cde-swift/Sources/Apps`: 36 програми и 21 библиотеки. Повечето програми са разделени на две:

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
| [`dtlock`](#dtlock) | Заключване на екрана | `dtlock`, `dtcheckpass` |
| [`dtshutdown`](#dtshutdown) | Изключване и рестартиране | `dtshutdown` |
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
| [`dtwelcome`](#dtwelcome) | Поздравителен прозорец | `DtWelcomeCore`, `dtwelcome` |
| [`dthello`](#dthello) | Картина, докато сесията се зарежда | `DtHelloCore`, `dthello` |
| [`dttools`](#dttools) | Команди без прозорец | виж по-долу |

## Процесите на средата

### Вход

Код: `Apps/dtlogin`. Описание: [Вход в системата](../login.md).

```mermaid
flowchart BT
    L[DtLogin<br/>демон, root] --> X[DtLoginX11]
    X --> C[DtLoginCore<br/>настройки, PAM, XDMCP]
    G[DtGreet<br/>екран за вход] --> UI[DtGreetUI]
    UI --> S[MotifScreen]
    H[DtChooser<br/>избор на машина] --> UI
    UI --> C
    C --> P[PAMCore]
```

`DtLoginCore` е най-тестваният модул: 199 теста.

### dtsession

Код: `Apps/dtsession`. Пуска прозоречния мениджър и плота, запазва и възстановява програмите чрез XSMP. Инсталира се като `dtsession` и `dtsession-swift`. Опцията `--dry-run` показва какво би пуснал, без да го пуска. Описание: [Сесия](../session.md).

### dtlock

Код: `Apps/dtlock`. Заключва екрана, докато потребителят напише паролата си. Пуска го `dtsession`: по заявка или след време без действие. Паролата се проверява през PAM услугата `dtsession`. На FreeBSD я проверява малката setuid програма `dtcheckpass`, защото там само root чете паролите; на Linux това прави `unix_chkpwd` от PAM. `dtlock -render file.png` рисува екрана във файл. Описание: [Сесия](../session.md#заключване-и-скрийнсейвър).

### dtshutdown

Код: `Apps/dtshutdown`. Пита и после изключва или с `-restart` рестартира компютъра. Преди това `dtsession` запазва и приключва сесията.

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

Код: `Apps/dtcontrol`. Настройки на системата в един прозорец. Работи само едно копие. Второто пускане показва първото чрез D-Bus. Опцията `-page` отваря дадена страница.

| Страница | Какво променя | Кога важи |
|---|---|---|
| Вид | Отваря разделите на `dtstyle` | веднага |
| Шрифтове | Размер на текста: 90, 100, 110 или 125% | за програмите, пуснати след това |
| Курсори | Тема и размер на курсора, с преглед | на плота веднага, в програмите след ново пускане |
| Регион | Формати за дата и число, валута; за другите програми, самата среда е на английски | при следващото влизане |
| Клавиатура | Подредби и клавиш за смяна | веднага |
| Дата и час | Часови пояс, сверяване по мрежата, час, часовник в панела | веднага; за първите три се иска парола |
| Мрежа | Wi-Fi: включване, списък с мрежи, свързване | веднага |
| Мишка, звук, екран, Bluetooth, захранване, панел, начални програми, „Относно“ | | |

Команда, която иска администраторски права, се пуска в терминал със `sudo` или `su` (`RootCommand`).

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

Код: `Apps/dtscreen`. Скрийнсейвъри: `blank`, `flame`, `hop`, `life`, `logos`, `image`, `pyro`, `qix`, `rotor`, `swarm`, `worms`. Сам не заключва екрана; това прави [`dtlock`](#dtlock).

### dthello

Код: `Apps/dthello`. Закрива екрана с логото на Emma и на Swift, докато сесията се зарежда. Без файла на логото показва само текста.

### dtwelcome

Код: `Apps/dtwelcome`. Поздравителен прозорец: логото, описание на средата, бутони към основните програми, логото на Swift, авторът и благодарностите към създателите на CDE. Показва се сам при първото влизане (`dtwelcome -login` от XDG autostart), а с отметката долу при всяко. Има го и в менюто Launch.

## dttools

Код: `Apps/dttools`. Команди, които скриптовете и сесията ползват.

| Команда | Какво прави |
|---|---|
| `dtaction` | Изпълнява действие от командния ред |
| `dtexec` | Пуска команда и следи края ѝ |
| `dtdbcache` | Пази прочетената база от действия и я дава по D-Bus. D-Bus я пуска при нужда; спира след 30 секунди без работа. |
| `dtdspmsg` | Изписва преведено съобщение от каталог |
| `dterror` | Показва съобщение в прозорец. Ползват го действията, които не могат да се изпълнят, и `dtopen`. |
| `dtsearchpath` | Съставя пътищата за търсене на потребителя |
| `dtappgather` | Събира програмите за потребителя. Работи като root (setuid), затова е със статичен Swift. |
| `dttypes` | Показва типовете данни и защо файл е разпознат така |

Общата логика е в `DtSearchPaths`, `DtChildMonitor`, `DtAppGathering` и `DtMessageText`.
