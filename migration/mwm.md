# MWM: оставаща миграция от C към Swift

**Обхват:** класическият Motif `mwm` и общата му Swift основа в `motif/Sources/Dtwm` и `motif/Sources/DtwmCore`. C източниците в `motif/clients/mwm` са референция и остават налични за сравнение. CDE/WSM функции, специфични за `dtwm`, са извън този списък, освен когато споделят MWM код.

**Критерий за отметка:** функцията трябва да е реализирана и сравнена с C `mwm` при възпроизводим сценарий. Наличието на Swift тип или парсер само по себе си не е завършване.

## Състояние накратко

Swift версията вече има базова X11 рамка за прозорци, основно управление на състоянието, менюта и binding-и, `MwmConfiguration`, `MwmResources` и собствен `ResourceDatabase`. Текущият обхват е частичен; тази бележка изброява работата, която остава преди да се обяви паритет с C `mwm`.

Последните промени добавиха разширяване на legacy `.mwmrc` `include { ... }` блокове, относителни пътища, `$VARIABLE` и `~`, както и съхраняване на няколко legacy resource names. Те още не са компилирани или диференциално проверени. `-xrm`/X Resource семантиката, пълното изпълнение на действията и старите Xt опции остават незавършени.

## P0 — прозоречна стабилност за MWM

- [ ] Сравни със C `mwm` пълния lifecycle: MapRequest/MapNotify, Unmap/withdraw, Destroy, Reparent, повторно map-ване, осиновяване на вече съществуващи клиенти и shutdown. Следи за дублирани frame-и, save-set/border възстановяване, orphan-и и правилно `WM_STATE`.
- [ ] Провери transient/modal йерархиите: parent/child focus, minimize/restore, stacking, циклични/липсващи родители и промяна на `WM_TRANSIENT_FOR`.
- [ ] Провери всички focus режими и протоколи: explicit/pointer, click-to-focus, auto-raise, Alt+Tab, `WM_TAKE_FOCUS`, `WM_HINTS` input/initial state и `WM_PROTOCOLS`.
- [ ] Завърши `ConfigureRequest` и stacking семантиката: sibling translation, Above/Below/TopIf/BottomIf/Opposite, невалиден sibling и взаимодействие с transient семейства.
- [ ] Съпостави `WM_NORMAL_HINTS` min/max, base/increments, aspect, gravity, user/program position, resize edges, maximize/fullscreen и гранични/невалидни стойности.
- [ ] Синхронизирай ICCCM/EWMH свойства при всеки преход: `_NET_CLIENT_LIST`, stacking, active window, hidden/maximized, allowed actions, frame extents и `WM_STATE`.
- [ ] Добави/провери възстановими X protocol error пътища и диагностика; не допускай една лоша клиентска заявка да прекрати WM или да остави фокуса/грабовете заключени.
- [ ] Изпълни повтаряеми X11 сценарии в изолиран Xephyr/Xvfb и сравни резултатите с C `mwm`; изпитай поне отваряне, минимизиране, възстановяване, затваряне, бързи configure заявки и отказ на клиент.

## P1 — `.mwmrc`: граматика, приоритети и изпълнение

### Граматика и включвания

- [ ] Направи диференциална проверка на `Menu`, `Keys` и `Buttons` граматиката спрямо `WmResParse.c`: кавички/escape-и, коментари, продължение на ред, whitespace, разделители, mnemonic-и, accelerator-и и всички event/modifier/context комбинации.
- [ ] Довърши всички menu item варианти, включително separator форми, празен label, title, accelerator, nested/cascade менюта, client-command записи (CCI) и поведението при дублирани имена.
- [ ] Определи и съпостави alias семантиката за менюта/именувани binding sets и CCI. Проверявай липсващи/cyclic cascade препратки и невалидни имена при зареждане.
- [ ] Запази правилния ред на конфигурациите: builtin defaults → system `.mwmrc` → user `.mwmrc`; локална дефиниция да замества само същото име и да не изтрива несвързани менюта/sets.
- [ ] Провери legacy include block реда, вложени include-и, относителни пътища и filename expansion спрямо `_DtWmParseFilenameExpand`; добави името на файла и точния ред към parse/include грешките.
- [ ] Съпостави поведението при malformed блок, непозната функция, невалиден context/event, липсващ аргумент и непозната cascade цел. Диагностиката трябва да показва файл и ред, а валидните останали записи да се обработват както при C.

### `f.*` actions

- [ ] Автоматизирай parity инвентара между C `functionTable[]` в `WmResParse.c` и Swift `MwmAction`/`WindowManager.execute`.
- [ ] За всеки класически MWM action пренеси и parser-а, и изпълнението, позволените contexts и аргументите: no-arg, string, optional string/group, numeric, CCI и shell command.
- [ ] Провери `f.exec`/`!command` escaping, quoted command-и, shell arguments и асинхронно стартиране.
- [ ] Довърши неизпълнените/частичните функции за прозорец, root, icon, меню, focus, colormap, refresh, icon packing, restart/quit и `f.pass_keys`; не оставяй разпознат action да се сведе до log/no-op.
- [ ] Провери Motif action policy: клиентски `_MOTIF_WM_HINTS` функции/декорации трябва да забраняват неподдържаните действия и менюта, а не само да влияят на външния вид.
- [ ] CDE/WSM `f.*` разширенията се документират отделно, но shared parser-ът не трябва да ги приема като успешно изпълними, ако активната `mwm` реализация няма тази услуга.

## P1 — X Resources и конвертори

- [ ] Провери алгоритъма `ResourceDatabase` срещу Xrm за tight (`.`)/loose (`*`) binding, wildcard, name/class приоритет, пропуснати нива и tie-breaking; включи реални `XrmGetResource` сравнения.
- [ ] Съпостави източниците и реда: `XAPPLRESDIR`, app-defaults, `RESOURCE_MANAGER`, `.Xdefaults` fallback, `XENVIRONMENT` и командния ред. Добави `XUSERFILESEARCHPATH`/`XFILESEARCHPATH`, locale и host-specific fallback, ако C/Xt ги използва в този build.
- [ ] Провери app name/class и `-name`, `mwm`/`Mwm`, screen name/index, screen-specific ресурси, клиентски instance/class ресурси и `client`/`icon`/`feedback` subresources.
- [ ] Съпостави целия набор `WmResNames.h` и `WmResource.c` по тип, default и scope. Някои legacy имена вече се запазват като сурови стойности; това не означава, че са конвертирани или приложени.
- [ ] Пренеси конверторите от `WmResCvt.c`: boolean/enums, policy списъци със `+`/`-`, focus, decoration/function masks, geometry/size, icon placement, names, bitmap/pixmap, colors/fonts и invalid-value fallback.
- [ ] Валидирай ресурси и `-xrm` с полезни diagnostics вместо тихо игнориране; запази C default при невалидна стойност.
- [ ] Провери precedence между defaults, app/resource DB, screen/client overrides и command-line `-xrm`; командният ред трябва да има същия приоритет като Xt/C `mwm`.

## P1 — командни опции и startup

- [ ] Съпостави `Options.parse` с аргументите, приемани от C/Xt `mwm`: `-display`, `-name`, `-xrm`, `-bg`/`-background`, `-fg`/`-foreground`, `-geometry`, `-bd`/`-bordercolor`, `-bw`/`-borderwidth`, `-fn`/`-font`, `-iconic`, `-rv`/`-reverse`/`+rv`, `-synchronous`, `-xnllanguage`, `-selectionTimeout`, help/version и валидните им съкращения.
- [ ] Сега част от Xt опциите само се консумират без да влияят на resource DB; свържи всяка опция със съответната стойност/поведение или изрично отхвърли само ако legacy `mwm` също я отхвърля.
- [ ] Съпостави `-multiscreen`/`-screens`, screen selection, invalid screen handling, display error-и, app identity/class и startup defaults.
- [ ] Съхрани exit code и текстовите грешки, които използват startup scripts, и провери `-help`/`-version` без X server.

## P2 — приемане и замяна

- [ ] Добави Linux build/install workflow, който изгражда отделно Swift `mwm` и C `mwm` референцията и запазва rollback.
- [ ] Подготви fixtures от реални `system.mwmrc`, `.mwmrc`, app-defaults и `RESOURCE_MANAGER` свойства.
- [ ] Създай differential suite за config parse tree, resolved resource values, actions, root/client properties, focus, geometry и menu behavior.
- [ ] Запиши известни разлики и критерии за приемане; не изключвай legacy C `mwm` от build/install преди да е преминат паритетът.

## C референции

- `motif/clients/mwm/WmResParse.c` — `.mwmrc`, function table, bindings, include-и и startup/session parsing.
- `motif/clients/mwm/WmResource.c`, `WmResCvt.c`, `WmResNames.h` — X Resource имена, defaults, scopes и converters.
- `motif/clients/mwm/WmFunction.c`, `WmMenu.c`, `WmWinConf.c`, `WmManage.c`, `WmCEvent.c` — изпълнение на actions, менюта, конфигурация и lifecycle.
- Swift имплементацията: `motif/Sources/DtwmCore/MwmConfiguration.swift`, `MwmResources.swift`, `ResourceDatabase.swift` и `motif/Sources/Dtwm/WindowManager.swift`/`main.swift`.
