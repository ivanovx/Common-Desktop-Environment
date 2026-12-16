# ToolTalk: оставаща миграция към Swift

## Обхват и текущо състояние

Това е инвентар на оставащата работа по `libs/tt` и паралелната реализация в
`libs/tt-swift`. Swift пакетът в момента е прототип/съвместим слой; той **не е
пълна замяна** на legacy ToolTalk и не трябва да се задава като системен
default, докато не бъдат изпълнени критериите за съвместимост по-долу.

Вече има частични Swift реализации на:

- начални модели за съобщения, шаблони и статуси;
- JSON-базиран брокер върху Unix-domain socket за Swift клиенти: регистрация,
  шаблони, изпращане/доставка, отговор и почистване при прекъсване;
- начален legacy RPC/XDR слой върху постоянен `AF_UNIX` socket: ONC RPC v2
  framing, основни XDR типове, CDE низове, socket именуване, `NULLPROC`,
  проверка на сесията и заделяне на process key;
- ограничена поддръжка на AUTH_NONE/AUTH_SYS и проверка на конфигурирани
  ICEAUTH cookies.

Тези компоненти не покриват целия wire protocol или публичния API. JSON
транспортът е само Swift-to-Swift и не е съвместим с legacy `libtt`.

## Какво остава

### P0 — завършване на legacy RPC/XDR и сесийния брокер

- Дефиниране и декодиране на аргументите/резултатите за **всички** процедури в
  `cde/lib/tt/lib/mp/mp_rpc_interface.h`; в момента сървърът има общ handler,
  а повечето процедури нямат реална Swift dispatch логика.
- Запазване на точния ред, signedness, nullable стойности, opaque данни,
  масиви, XDR padding, RPC статуси, грешки и multi-fragment record поведение.
- Пълна state машина за сесия, процеси и канали: присъединяване/напускане,
  `JOIN_SESSION`, `SET_FD_CHANNEL`, `ALLOC_PROCID_KEY`, удостоверяване,
  heartbeat/прекъсване, повторно свързване и освобождаване на ресурси.
- Реален lifecycle на ICEAUTH: файл, права, заключване, четене/запис,
  генериране и отмяна на cookie и съвместима политика по подразбиране.
- Маршрутизиране по шаблони с всички правила за scope, operation, class,
  address, file, disposition, state и session; множество получатели и точна
  семантика на accept/reject/abstain.
- Опашки, ред на доставка, timeout-и, отказани/изчезнали получатели, повторни
  опити и поведение при бавен клиент. Да се избегне блокиране на целия брокер
  при един клиент.
- Съвместимо стартиране на получатели (`TT_START`), ptype резолюция и предаване
  на чакащото съобщение след стартиране.
- Да се запазят очакваните session endpoint discovery и CDE X11 root property
  интеграции, ако legacy приложенията ги използват; транспортът на самата
  шина остава Unix socket.

### P0 — пълният `libtt` API

- Пренесени са още **0 от 221** инвентаризирани публични декларации като
  съвместима реализация; списъкът е в [`../libs/tt-swift/C_API_COVERAGE.md`](../libs/tt-swift/C_API_COVERAGE.md).
- Реализиране на всички групи `tt_*`: session/procid/context, message и
  arguments, pattern и pattern contexts, file/object операции, defaults,
  callbacks, tracing, allocation и auth API.
- Възпроизвеждане на legacy handle стойностите и валидността им, error кодове,
  string/binary ownership, `tt_free`/mark semantics, callbacks и `tt_fd`
  поведението.
- Осигуряване на C ABI shim само там, където е нужно за съществуващите C
  приложения. Основната логика и имплементацията да са Swift; shim-ът не
  трябва да остане скрита legacy реализация.
- Проверка чрез C клиент срещу Swift daemon и Swift клиент срещу legacy daemon.

### P1 — ToolTalk Types Database и compiler

- Пренасяне на `tt_type_comp` и parser-а/serializer-а за съществуващия XDR
  формат, включително диагностика и съвместимост с вече генерирани бази.
- Зареждане и сливане на ptype/otype определения, наследяване, сигнатури,
  аргументни режими/типове, default database и приоритет на пътищата.
- Стартиране на правилния ptype за операция и object type matching.
- Запазване на стандартните CDE type дефиниции и локализираните ресурси.

### P1 — `tttk` и Desktop Services

- Пренасяне на API от `cde/include/Tt/tttk.h`, callback/state helper-и и
  message set поведението.
- File-scoped notices и синхронизация между редактор и файлов мениджър;
  промяна, запис, преместване и изтриване на файл.
- Actions/`DtActionInvoke`, Help заявки, drag-and-drop и Document/Media
  Exchange съобщения.
- Интеграция със Swift `dtsession`, `dtwm`, `dtfile`, `dtpad` и панела, като
  едновременно продължат да работят старите CDE C клиенти.

### P1 — обектна база данни и файлови обекти

- Пренасяне на `rpc.ttdbserverd`, протокола му и устойчивото съхранение на
  ToolTalk object metadata.
- Пренасяне на `mini_isam` или дефиниране на доказано съвместим Swift формат,
  включително миграция/четене на съществуващи данни.
- Locking, конкурентен достъп, crash recovery, възстановяване на индекси и
  file/object mapping.
- Host/netfile преобразуванията и file/object lifecycle операциите от API.

### P2 — инструменти, поддръжка и пакетиране

- Swift версии на `ttauth`, `tttrace`, `tttar`, `dbck`, `tt_type_comp`,
  `ttsession` и съответните shell/helper инструменти.
- Пренасяне на диагностиката, trace форматите, архивния формат, поправката на
  бази, съобщенията за грешки и локализациите.
- `configure`/`make`/`make install` да строят и инсталират Swift компонентите
  без да изтриват или подменят legacy C файловете/бинарните файлове преди
  изричното compatibility gate.
- Runtime конфигурация: пътища, права на socket-а, runtime directory,
  environment variables, стартиране/спиране от `dtsession` и чисто shutdown.

## Съвместимост извън локалния socket

Заявеният транспорт за локалната шина е Unix/Linux domain socket. Историческото
ToolTalk поддържа и routing между хостове/сесии и файлове през мрежови услуги;
това не е включено в текущия Swift прототип. Ако то остава изискване за CDE,
трябва да се портне като отделен, удостоверен транспорт и съвместимост с
`rpc.ttdbserverd`, без да се заменя локалната AF_UNIX шина.

## Критерии преди замяна на legacy C

1. Всички RPC процедури имат точен XDR encode/decode и сървърна семантика.
2. 221-те `tt_c.h` декларации са реализирани и преминали API/ownership проверки.
3. Старите C приложения могат да използват Swift daemon, а Swift приложенията
   могат да използват legacy daemon за поддържаните операции.
4. Type database, auto-start, авторизация, файлови обекти, restart и shutdown
   работят с наличните CDE данни.
5. Интеграционните сценарии за `dtsession`, `dtwm`, `dtfile`, `dtpad` и Actions
   минават без зависване, загубени съобщения или оставени socket-и/process-и.
6. Само след това Swift вариантите стават default при build/install; legacy C
   остава наличен до приключване на реалните mixed-client тестове.

## Източници за проверка

- [`libs/tt-swift/MIGRATION.md`](../libs/tt-swift/MIGRATION.md) — статусът на
  прототипа и текущите completion gates.
- [`libs/tt-swift/C_API_COVERAGE.md`](../libs/tt-swift/C_API_COVERAGE.md) —
  инвентарът на 221-те публични C API декларации.
- `cde/lib/tt/lib/mp/mp_rpc_interface.h` — legacy RPC procedure contract.
- `libs/tt` и `cde/lib/tt` — legacy изходен код за сравнение.
