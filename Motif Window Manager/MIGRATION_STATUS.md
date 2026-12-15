# MWM към Swift: статус на миграцията

Проверка на работното дърво към 15 декември 2026 г. Референтният код е
`clients/mwm`; Swift реализацията е в `Sources/Dtwm` и `Sources/DtwmCore`.

## Какво вече е пренесено

- Управление на X11 прозорци: root ownership, осиновяване, frame/reparent,
  Configure/Map заявки, фокус, преместване, resize и основни състояния.
- Рисуване на рамки, бутони, менюта, обратна връзка и икони чрез Cairo.
- Основни ICCCM и EWMH свойства и действия, transient/group state, workspaces,
  рестартни snapshot-и и част от CDE/WSM и client-command протоколите.
- Swift модели за геометрия, ограничения, workspace/session state, ресурси и
  `.mwmrc` менюта, клавишни/бутонни bindings и действия.
- Започната MWM продуктова интеграция: SwiftPM вече публикува и `mwm`, и
  `dtwm` имена за изпълнимия файл; CLI приема традиционните `-display`,
  `-screens`, `-multiscreen`, `-help` и `-version` варианти.

Това са частични реализации на поведенията, а не доказана пълна съвместимост.
Подробният списък на текущия прототип е в `README.md`.

## Съпоставка на C модулите

„Частично“ означава, че Swift кодът покрива сродна функционалност, но не е
доказан еквивалент на целия C модул.

| C модул | Swift покритие | Статус |
| --- | --- | --- |
| `WmMain.c` | `Sources/Dtwm/main.swift`, `WindowManager.swift`, `X11EventLoop.swift` | Пренесен към Swift: locale startup, identity, CLI/resource параметри, multi-screen startup, signal/quit/restart и собствен X11 event loop с маршрутизация към menu/workspace/client/window handlers; Xt app-context и widget dispatch са заменени от Swift/Xlib event loop, тъй като приложението няма Xt widgets |
| `WmManage.c`, `WmWinConf.c`, `WmWinInfo.c`, `WmWinList.c`, `WmWinState.c` | `WindowManager.swift`, `DtwmCore` | Частично: lifecycle, size-hints recalculation, ConfigureRequest sibling/stacking, WM state transitions, per-event attributes cache и отделни `_NET_CLIENT_LIST`/`_NET_CLIENT_LIST_STACKING` са покрити; остава parity на C transient/withdraw/modal/stack list edge cases и extended Motif/WSM states |
| `WmResource.c`, `WmResCvt.c`, `WmResParse.c` | `MwmResources.swift`, `ResourceDatabase.swift`, `MwmConfiguration.swift` | Частично: `-xrm`/application-name matching, app-default/RESOURCE_MANAGER/XENVIRONMENT слоеве и запазване на appearance pixmap/font/save-under стойности са добавени; конверторите към Motif/Xt типове и част от mwmrc семантиките липсват |
| `WmCDecor.c`, `WmIDecor.c`, `WmGraphics.c`, `WmImage.c` | `FrameRenderer.swift`, `IconWindow.swift`, `IconBitmapCache.swift` | Частично: renderer-ът и форматите не са parity-complete |
| `WmMenu.c`, `WmFunction.c`, `WmCmd.c` | `PopupMenu.swift`, `MwmConfiguration.swift`, `ClientCommandRegistry.swift` | Частично: липсват действия и Xt/client-command edge case-ове |
| `WmEvent.c`, `WmCEvent.c`, `WmProperty.c`, `WmProtocol.c` | `WindowManager.swift`, `CdeWorkspaceBridge.swift` | Частично: покрити са основни X11/ICCCM/EWMH/CDE събития |
| `WmCPlace.c`, `WmIPlace.c`, `WmKeyFocus.c`, `WmColormap.c` | `WindowPlacement.swift`, `IconPlacementGrid.swift`, `FocusPolicy.swift`, `WindowManager.swift` | Частично: интерактивно първоначално позициониране с pointer/keyboard grabs, стрелки и Space за resize; grid inverse lookup, близка свободна икона и resource-aware pack; modal focus блокира cycling. Остават пълните C sizing режими, transient focus edge case-ове и colormap parity |
| `WmIconBox.c`, `WmFeedback.c` | `IconBox.swift`, `FeedbackWindow.swift` | Частично |
| `WmWsm.c`, `WmWsmLib/*.c` | `CdeWorkspaceBridge.swift` | WSM properties/actions са частични; двоичният WSM wire protocol не е пренесен |
| `WmSignal.c` | `SignalCoordinator` в `main.swift`, shutdown в `WindowManager.swift` | Частично: SIGINT/SIGTERM/SIGHUP/SIGQUIT, SIGCHLD reaping и POSIX fatal-signal focus reset/close/re-raise са пренесени; оригиналната WSM conditional semantics не е |
| `WmXSMP.c` | `SessionState.swift` | Само локални snapshot-и; XSMP клиентска сесия не е мигрирана |
| `WmError.c` | X error/IO error closures в `WindowManager.swift` | Частично: X error database request names и serial/resource diagnostics са добавени; Xt handlers и оригиналната managed-window error flag/context семантика не са |
| `version.c` | `--version` в `main.swift` | Статичният release идентификатор `Motif mwm 2.3.4 Release.` е пренесен; идентификационният ELF string marker не е |

Остава работа по целия XSMP lifecycle, оставащата POSIX signal handling логика,
WSM wire protocol,
пълната X Resources семантика и `WmResNames.h`, пълния исторически `.mwmrc`
синтаксис, Motif Xt поведение и parity на фокус/стек/иконни кутии. Не е
извършено сравнение на поведението с оригиналния `mwm` в X сървър.

## Build и граници на проекта

`Package.swift` изгражда Swift executable продукти `mwm`/`dtwm` и `DtwmCore`;
X11, Cairo и Xpm са системни C модули за interop. `CMakeLists.txt` продължава да
изгражда оригиналния C executable `mwm` и `Wsm`. Следователно репозиторият не е
мигриран изцяло към Swift и все още предлага отделен C build.

В тази сесия Swift build-ът не можа да се провери: командата `swift` липсва в
PATH на работната среда. Функционалните и X11 интеграционни тестове също не са
изпълнявани.
