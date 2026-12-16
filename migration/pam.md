# PAM: остаща миграция към Swift

## Обхват и текущо състояние

Този документ сравнява legacy CDE PAM в `libs/pam` с текущия `libs/pam-swift`.
Swift пакетът вече съдържа framework core и експортира основните CDE `pam_*`
entry points, но засега е opt-in за `dtlogin`; той **не е drop-in заместител**
на цялата CDE PAM инсталация или на Linux-PAM.

В Swift вече има начални реализации на:

- PAM status/item/message модели и транзакция с conversation и module data;
- classic CDE/Solaris `pam.conf` parser, `other` fallback и Linux `pam.d`
  bracket control actions;
- stack evaluation за authentication, credentials, account, session и
  двуфазна password change;
- публичните CDE API calls, използвани от `dtlogin`, включително
  `pam_start/end`, item/data API, conversation helpers, strerror и module
  entry points;
- динамично зареждане на съвместими CDE PAM providers през `dlopen`/`dlsym`;
- отделна shared library `libpam-swift.so`, която се инсталира без подмяна на
  системния `libpam.so`.

Това доказва само текущия път за интеграция и избраните операции. Наличието на
C ABI и provider loader не доказва пълна ABI, поведенческа или двоична
съвместимост с всички PAM клиенти и модули.

## Какво остава

### P0 — пълна съвместимост на CDE PAM API и ABI

- Съпоставка на всяка декларация и структура в `libs/pam/libpam/pam_appl.h` и
  `pam_modules.h` с експортираните Swift символи, типовете, константите,
  размерите, alignment и ownership правилата.
- Проверка на всички валидни и невалидни `pam_handle_t` пътища, повторно
  задаване на items, NULL указатели, грешни item типове, lifecycle след
  `pam_end`, module cleanup ред и точните PAM return codes.
- Проверка, че CDE provider ABI е пълна: правилен `pam_sm_*` signature,
  flags, аргументи, разговори, `pam_get_data`/`pam_set_data`, helper-и и
  освобождаване на response буфери.
- Описване и реализиране на всички публични CDE/legacy entry points, които не
  се използват от `dtlogin`; текущата имплементация е ограничена до API,
  изведени от наличния кодов път, а не до доказан пълен ABI parity.
- C harness за ABI/layout и CDE sample provider-и срещу `libpam-swift`, после
  сравнение със legacy `libpam` за същите входове и конфигурации.

### P0 — PAM конфигурация и stack семантика

- Съпоставка на parser-а с legacy CDE `pam.conf`: синтаксис, whitespace,
  коментари, quoting/escaping, повтарящи се записи, грешки и номера на редове.
- Поддръжка на всички валидни CDE control правила и същото поведение при
  required/requisite/sufficient/optional, `PAM_IGNORE`, module load failure,
  password update и credential flags.
- Задаване на точна политика за реда и fallback на service-specific и `other`
  стековете, включително празен/липсващ service.
- Linux `pam.d` не е пълна съвместимост: `include` и `substack` не се поддържат;
  трябва да се уточнят и реализират нужните Linux правила, control mappings и
  config directory приоритети, ако Swift PAM ще се използва с Linux stacks.
- Съобщения за грешки, локализация, debug поведение и съвместимост с legacy
  конфигурационни опции.

### P0 — транзакции, conversation и credential сигурност

- Stress и lifecycle проверка на едновременен достъп до PAM handle, callback,
  provider и module data; текущите lock-ове не заменят тестове за reentrancy и
  callback deadlock.
- Проверка на conversation протокола за множество prompt-ове, смесени стилове,
  NULL/частични отговори, грешен брой responses, callback failure и allocation
  failure; гарантиране, че всеки C response се освобождава точно веднъж.
- Преглед на копията и изчистването на AUTHTOK/OLDAUTHTOK в Swift `String` и
  `Data`: copy-on-write и временни UTF-8 буфери може да оставят копия; secrets
  трябва да имат контролирана памет/zeroization стратегия без логване.
- Точна съвместимост на module-data cleanup callback-ите при `pam_end`,
  повторно задаване на ключ, грешка и прекратяване на module stack.
- Проверка на границите на C pointers и buffer lengths в bridge/helper функциите.

### P1 — миграция на PAM modules

Legacy дървото съдържа `unix`, `dce`, `dial_auth`, `rhosts_auth` и `sample`
providers. Те не са пренесени като Swift модули; loader-ът само зарежда вече
компилиран provider, който съответства на CDE ABI.

- Порт на CDE `unix` provider-ите: authentication, account, credentials,
  session, password change, password aging и локални/NIS/NIS+ пътища.
- Порт или изрично отпадане на DCE providers и свързаните им RPC/name-service
  зависимости.
- Порт на `dial_auth` и `rhosts_auth` със същата конфигурация, prompts и
  политики за доверие.
- Запазване на sample modules като ABI conformance fixtures; те сами по себе
  си не осигуряват production authentication.
- Разделяне на platform-specific providers: Linux `/etc/shadow`, NSS, PAM
  modules и CDE/Solaris/NIS/DCE семантиката не са взаимозаменяеми.

### P1 — интеграция с login и session

- Завършване на реалната интеграция с `dtlogin`: authentication, account
  checks, credential setup, session open/close, password expiry и cleanup.
- Проверка на привилегирования режим: конфигурационните пътища и provider
  библиотеките да не могат да се подменят чрез environment variables,
  symlink-и или потребителски директории; доверен root/path validation да
  съвпада с CDE security очакванията.
- Проверка на средата при `make install`: headers, SONAME, rpath/link flags,
  file ownership/permissions и отделно име на библиотеката.
- Запазване на default system PAM до успешни login/logout, отказ, грешен
  password, expired password и session teardown сценарии в изолирана среда.

### P2 — Linux PAM съвместимост и deployment

- Дефиниране на целта: само CDE legacy PAM providers ли са нужни, или и
  обикновени Linux-PAM приложения/modules. В момента README изрично казва, че
  system Linux modules не са drop-in providers.
- Ако се изисква Linux PAM parity: покриване на пълния Linux PAM public ABI,
  Linux module ABI, конфигурационни правила, environment/data APIs и
  съвместими Linux modules. Не се приема, че съвпадащи имена `pam_*` са
  достатъчни за двоична съвместимост.
- Документирани upgrade/rollback стъпки, паралелно инсталиране, package
  dependencies и избор на Swift library само за CDE процесите, които са
  изградени за нея.

## За „native към Linux kernel“

PAM е userspace framework/API между приложения и authentication modules, а не
kernel wire protocol. Kernel няма стандартен PAM endpoint, към който
`libpam` да се свърже директно. Swift имплементацията правилно използва native
Linux userspace interfaces чрез libc и dynamic-loader функции там, където са
нужни. Остава да се пренесат и проверят самият PAM ABI/stack и конкретните
providers; kernel-dev headers не заменят това.

## Критерии преди замяна

1. Всички CDE headers, symbols, layouts, ownership и error semantics са
   покрити и проверени от C clients/providers.
2. Classic CDE конфигурацията и stack резултатите съвпадат с legacy
   имплементацията за всички операции.
3. Избраните production modules са Swift или доказано ABI-съвместими, като
   legacy `unix`/DCE зависимости не се приемат за налични само защото loader-ът
   работи.
4. `dtlogin` login/logout/password/session пътищата са проверени, включително
   отказ и аварийно прекъсване; credentials и secrets се почистват коректно.
5. Linux-PAM compatibility е отделно потвърдена, ако е изисквана; CDE
   compatibility сама по себе си не я покрива.
6. Само след това може да се сменя default за съответния CDE компонент.
   Системният `libpam.so` не се заменя без отделно доказана Linux ABI parity.

## Източници

- [`libs/pam-swift/README.md`](../libs/pam-swift/README.md) — заявеният обхват
  и известните ограничения на Swift пакета.
- [`libs/pam-swift/Package.swift`](../libs/pam-swift/Package.swift) — текущият
  shared library target.
- `libs/pam-swift/Sources/PAMCore` — Swift core, parser, stack и C ABI bridge.
- `libs/pam/libpam` — legacy C framework и публичните CDE headers.
- `libs/pam/pam_modules` — legacy providers, които трябва да се портнат или
  изрично да останат извън целевия обхват.
- `cde/lib/pam` — CDE build copy за интеграционната/build проверка.
