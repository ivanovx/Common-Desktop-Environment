# MWM: оставаща миграция от C към Swift

**Обхват:** класическият Motif `mwm` и общата му Swift основа в `motif/Sources/Dtwm` и `motif/Sources/DtwmCore`. C източниците в `motif/clients/mwm` са референция и остават налични за сравнение. CDE/WSM функции, специфични за `dtwm`, са извън този списък, освен когато споделят MWM код.

**Критерий за отметка:** функцията трябва да е реализирана и сравнена с C `mwm` при възпроизводим сценарий. Наличието на Swift тип или парсер само по себе си не е завършване.

## Състояние накратко

Swift версията вече има базова X11 рамка за прозорци, основно управление на състоянието, менюта и binding-и, `MwmConfiguration`, `MwmResources` и собствен `ResourceDatabase`. Текущият обхват е частичен; тази бележка изброява работата, която остава преди да се обяви паритет с C `mwm`.

Последните промени добавиха разширяване на legacy `.mwmrc` `include { ... }` блокове, относителни пътища, `$VARIABLE` и `~`, както и съхраняване на няколко legacy resource names. Те още не са компилирани или диференциално проверени. `-xrm`/X Resource семантиката, пълното изпълнение на действията и старите Xt опции остават незавършени.

# P1 — X Resources и конвертори

- [ ] Провери алгоритъма `ResourceDatabase` срещу Xrm за tight (`.`)/loose (`*`) binding, wildcard, name/class приоритет, пропуснати нива и tie-breaking; включи реални `XrmGetResource` сравнения.
- [ ] Съпостави източниците и реда: `XAPPLRESDIR`, app-defaults, `RESOURCE_MANAGER`, `.Xdefaults` fallback, `XENVIRONMENT` и командния ред. Добави `XUSERFILESEARCHPATH`/`XFILESEARCHPATH`, locale и host-specific fallback, ако C/Xt ги използва в този build.
- [ ] Провери app name/class и `-name`, `mwm`/`Mwm`, screen name/index, screen-specific ресурси, клиентски instance/class ресурси и `client`/`icon`/`feedback` subresources.
- [ ] Съпостави целия набор `WmResNames.h` и `WmResource.c` по тип, default и scope. Някои legacy имена вече се запазват като сурови стойности; това не означава, че са конвертирани или приложени.
- [ ] Пренеси конверторите от `WmResCvt.c`: boolean/enums, policy списъци със `+`/`-`, focus, decoration/function masks, geometry/size, icon placement, names, bitmap/pixmap, colors/fonts и invalid-value fallback.
- [ ] Валидирай ресурси и `-xrm` с полезни diagnostics вместо тихо игнориране; запази C default при невалидна стойност.
- [ ] Провери precedence между defaults, app/resource DB, screen/client overrides и command-line `-xrm`; командният ред трябва да има същия приоритет като Xt/C `mwm`.

# P1 — командни опции и startup

- [ ] Съпостави `Options.parse` с аргументите, приемани от C/Xt `mwm`: `-display`, `-name`, `-xrm`, `-bg`/`-background`, `-fg`/`-foreground`, `-geometry`, `-bd`/`-bordercolor`, `-bw`/`-borderwidth`, `-fn`/`-font`, `-iconic`, `-rv`/`-reverse`/`+rv`, `-synchronous`, `-xnllanguage`, `-selectionTimeout`, help/version и валидните им съкращения.
- [ ] Сега част от Xt опциите само се консумират без да влияят на resource DB; свържи всяка опция със съответната стойност/поведение или изрично отхвърли само ако legacy `mwm` също я отхвърля.
- [ ] Съпостави `-multiscreen`/`-screens`, screen selection, invalid screen handling, display error-и, app identity/class и startup defaults.
- [ ] Съхрани exit code и текстовите грешки, които използват startup scripts, и провери `-help`/`-version` без X server.

# P2 — приемане и замяна

- [ ] Добави Linux build/install workflow, който изгражда отделно Swift `mwm` и C `mwm` референцията и запазва rollback.
- [ ] Подготви fixtures от реални `system.mwmrc`, `.mwmrc`, app-defaults и `RESOURCE_MANAGER` свойства.
- [ ] Създай differential suite за config parse tree, resolved resource values, actions, root/client properties, focus, geometry и menu behavior.
- [ ] Запиши известни разлики и критерии за приемане; не изключвай legacy C `mwm` от build/install преди да е преминат паритетът.

## C референции

- `motif/clients/mwm/WmResParse.c` — `.mwmrc`, function table, bindings, include-и и startup/session parsing.
- `motif/clients/mwm/WmResource.c`, `WmResCvt.c`, `WmResNames.h` — X Resource имена, defaults, scopes и converters.
- `motif/clients/mwm/WmFunction.c`, `WmMenu.c`, `WmWinConf.c`, `WmManage.c`, `WmCEvent.c` — изпълнение на actions, менюта, конфигурация и lifecycle.
- Swift имплементацията: `motif/Sources/DtwmCore/MwmConfiguration.swift`, `MwmResources.swift`, `ResourceDatabase.swift` и `motif/Sources/Dtwm/WindowManager.swift`/`main.swift`.
