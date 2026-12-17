# MWM: оставаща миграция от C към Swift

**Обхват:** класическият Motif `mwm` и общата му Swift основа в `motif/Sources/Dtwm` и `motif/Sources/DtwmCore`. C източниците в `motif/clients/mwm` са референция и остават налични за сравнение. CDE/WSM функции, специфични за `dtwm`, са извън този списък, освен когато споделят MWM код.

**Критерий за отметка:** функцията трябва да е реализирана и сравнена с C `mwm` при възпроизводим сценарий. Наличието на Swift тип или парсер само по себе си не е завършване.

## Състояние накратко

Swift версията вече има базова X11 рамка за прозорци, основно управление на състоянието, менюта и binding-и, `MwmConfiguration`, `MwmResources` и собствен `ResourceDatabase`. Текущият обхват е частичен; тази бележка изброява работата, която остава преди да се обяви паритет с C `mwm`.

Последните промени добавиха разширяване на legacy `.mwmrc` `include { ... }` блокове, относителни пътища, `$VARIABLE` и `~`, както и съхраняване на няколко legacy resource names. Те още не са компилирани или диференциално проверени. `-xrm`/X Resource семантиката, пълното изпълнение на действията и старите Xt опции остават незавършени.

## C референции

- `motif/clients/mwm/WmResParse.c` — `.mwmrc`, function table, bindings, include-и и startup/session parsing.
- `motif/clients/mwm/WmResource.c`, `WmResCvt.c`, `WmResNames.h` — X Resource имена, defaults, scopes и converters.
- `motif/clients/mwm/WmFunction.c`, `WmMenu.c`, `WmWinConf.c`, `WmManage.c`, `WmCEvent.c` — изпълнение на actions, менюта, конфигурация и lifecycle.
- Swift имплементацията: `motif/Sources/DtwmCore/MwmConfiguration.swift`, `MwmResources.swift`, `ResourceDatabase.swift` и `motif/Sources/Dtwm/WindowManager.swift`/`main.swift`.
