# MWM към Swift: статус на миграцията

Проверка на работното дърво към 17 декември 2026 г. Референтният код е
`clients/mwm`; Swift реализацията е в `Sources/Dtwm` и `Sources/DtwmCore`.

Планът за довършване е в `MIGRATION_ROADMAP.md`. Swift `mwm`/`dtwm` са
изпълнимите по подразбиране в CDE; legacy C източниците са запазени, но не се
изграждат или инсталират по стандартния път. Swift manager-ът
изпраща `_DT_WM_READY`, така че C `dtsession` да може да продължи стартирането и
да пусне външния Swift `dtpanel`.

Инвентаризацията на `clients/mwm` и `clients/dtwm` показва съответно 33 и 52
`.c` файла: 30 имена са общи, 3 са само в `mwm`, а 22 са допълнения в `dtwm`.
Това е броене на изходни единици, не оценка за редове код или процент паритет.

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
- Интеграция по подразбиране: CDE компилира Swift `mwm`/`dtwm` и ги инсталира
  под стандартните им имена и `-swift` aliases; legacy C `dtwm` е изключен от
  Automake, а C `mwm` е opt-in в CMake чрез `CDE_BUILD_LEGACY_MWM=ON`.
- XSMP вече има първа реална Swift/libSM връзка при `SESSION_MANAGER`, ICE
  дескрипторът се обработва в същия poll цикъл като X11, а Swift отговаря на
  save-yourself и die; пълната XSMP фаза и SM restart properties още липсват.
- Taskbar-ът запазва стабилния ред от `_NET_CLIENT_LIST`, преглежда задачите
  на страници при тесен панел и автоматично показва страницата на новия активен
  прозорец; цветовата палитра на панела и рамките е уеднаквена към GNOME 2 /
  Clearlooks стил.

Това са частични реализации на поведенията, а не доказана пълна съвместимост.
Подробният списък на текущия прототип е в `README.md`.

## Съпоставка на C модулите

„Частично“ означава, че Swift кодът покрива сродна функционалност, но не е
доказан еквивалент на целия C модул.

| C модул | Swift покритие | Статус |
| --- | --- | --- |
| `WmMain.c` | `Sources/Dtwm/main.swift`, `WindowManager.swift`, `X11EventLoop.swift`, `XtLocaleBridge.swift` | Locale startup използва реалния `XtSetLanguageProc` през Swift/C interop; останалите startup и event функции са Swift/Xlib, като Xt app-context/widget dispatch е заменен от native Swift event loop |
| `WmManage.c`, `WmWinConf.c`, `WmWinInfo.c`, `WmWinList.c`, `WmWinState.c` | `WindowManager.swift`, `DtwmCore` | Частично: ICCCM lifecycle state machine (normal/iconic/withdrawn/destroyed), Map/Unmap/Destroy и ReparentNotify cleanup са добавени; външно reparent събитие вече чисти старата рамка по модела на C; startup adoption филтрира client icon windows и приема mapped/unviewable и restart-iconic клиенти; geometry/configure и EWMH client/stacking са покрити; остава parity на transient/withdraw/modal edge cases и differential lifecycle проверка |
| `WmResource.c`, `WmResCvt.c`, `WmResParse.c` | `MwmResources.swift`, `ResourceDatabase.swift`, `MwmConfiguration.swift` | Частично: Xrm lexer-ът вече пази escaped binding characters и colon; `-xrm`/application-name matching, app-default/RESOURCE_MANAGER/XENVIRONMENT слоеве и appearance resource стойности са добавени; Motif/Xt converters и част от mwmrc семантиките липсват |
| `WmCDecor.c`, `WmIDecor.c`, `WmGraphics.c`, `WmImage.c` | `FrameRenderer.swift`, `IconWindow.swift`, `IconBitmapCache.swift` | Частично: body и active `backgroundPixmap` се tile-ват; добавени са `topShadowPixmap`/`bottomShadowPixmap` с XPM и monochrome XBM tiling; border hint, shadow colors, XBM/XPM resolution, mask-и и кеширане са покрити. Остават client icon pixmap-и с различна depth, пълният C image conversion/fallback и историческите graphics edge cases |
| `WmMenu.c`, `WmFunction.c`, `WmCmd.c`, `WmWrkspace.c`, `WmPresence.c` | `PopupMenu.swift`, `WorkspacePresenceDialog.swift`, `MwmConfiguration.swift`, `WorkspaceState.swift`, `CdeWorkspaceBridge.swift` | Частично: `f.workspace_presence` отваря Swift/Cairo диалог с GTK2 вид, multi-select, All/Cancel/OK и `_DT_WORKSPACE_PRESENCE`; `f.occupy_all`, `f.remove`, create/delete/title имат Swift пътища; менюто вече изпълнява декларираните `.mwmrc` accelerator-и и mnemonic-и. Остават други CDE/Xt действия, WSM wire protocol и client-command edge case-ове |
| `WmInstantTitle.c` | `InstantTitleDialog.swift`, `WindowManager.swift` | Частично: `f.rename` вече отваря GTK2-стилизиран редактор, поддържа клавиатурно въвеждане, Enter/Escape и Save/Cancel; Swift задава/изчиства `_NET_WM_VISIBLE_NAME` и `_NET_WM_VISIBLE_ICON_NAME` и обновява рамка/икона. Xt help/locale callbacks и workspace-modified callback-ът не са пренесени |
| `WmHelp.c`, `WmFunction.c` (`F_Version`) | `VersionDialog.swift`, `WindowManager.swift` | `f.version` отваря нативен GTK2-стилизиран Swift about dialog с release идентификатора; CDE Help browser/topic integration и `f.help`/`f.help_mode` още липсват |
| `UI.c`, `PanelS.c`, `Button.c`, `Clock.c`, `WmFP.c` | `FrontPanelController.swift`, `FrontPanel.swift`, `X11EventLoop.swift`, `WindowManager.swift`, `ude/dtpanel-swift/Sources/DtPanelCore` | Native Swift/Cairo Front Panel зарежда CDE `.fp` контроли и `.dt` actions през `DtPanelCore`; controller прилага `CONTROL_BEHAVIOR` (single/double click), разрешава `PUSH_ACTION`/`DROP_ACTION`, а изгледът показва XPM/XBM икони и отваря подпанели. Добавен е Xdnd приемник за `text/uri-list` върху main-panel контролите с drop action и copy операция. Остават drop targets в подпанелите, всички специални control типове и пълната Xt/Motif widget семантика |
| `WmCDecor.c`, `WmIDecor.c`, `WmGraphics.c`, `WmImage.c` | `FrameRenderer.swift`, `PopupMenu.swift`, `IconWindow.swift`, `IconBox.swift`, `FeedbackWindow.swift` | Визуалният default е променен към класически GTK2/Clearlooks мотив: синьо-сиви активни заглавия, сиви релефни правоъгълни контроли и светли менюта; не е pixel-identical GTK2 тема и Motif image/graphics edge cases остават |
| `WmEvent.c`, `WmCEvent.c`, `WmProperty.c`, `WmProtocol.c` | `WindowManager.swift`, `CdeWorkspaceBridge.swift` | Частично: покрити са основни X11/ICCCM/EWMH/CDE събития |
| `WmCPlace.c`, `WmIPlace.c`, `WmKeyFocus.c`, `WmColormap.c` | `WindowPlacement.swift`, `IconPlacementGrid.swift`, `FocusPolicy.swift`, `WindowManager.swift` | Частично: интерактивно първоначално позициониране с pointer/keyboard grabs, стрелки и Space за resize; grid inverse lookup, близка свободна икона и resource-aware pack; modal focus блокира cycling. Инсталира се целият приоритетен `WM_COLORMAP_WINDOWS` списък и `f.next/previous_colormap` сменят стартовия индекс; остава CDE/Motif parity за server grab и обработката на install/uninstall събития |
| `WmIconBox.c`, `WmFeedback.c` | `IconBox.swift`, `FeedbackWindow.swift` | Частично |
| `WmWsm.c`, `WmWsmLib/*.c` | `CdeWorkspaceBridge.swift` | WSM properties/actions са частични; двоичният WSM wire protocol не е пренесен |
| `WmSignal.c` | `SignalCoordinator` в `main.swift`, shutdown в `WindowManager.swift` | Частично: SIGINT/SIGTERM/SIGHUP/SIGQUIT, SIGCHLD reaping и POSIX fatal-signal focus reset/close/re-raise са пренесени; оригиналната WSM conditional semantics не е |
| `WmXSMP.c` | `SessionInterop.swift`, `SessionState.swift`, `X11EventLoop.swift` | Частично: Swift отваря libSM връзка, обработва ICE събития и изпълнява save/die callbacks; restart/clone/discard properties, XSMP phase protocol и CDE `dtwm.db`/proxy-client форматът още не са пренесени |
| `WmError.c` | X error/IO error closures в `WindowManager.swift` | Частично: X error database request names и serial/resource diagnostics са добавени; Xt handlers и оригиналната managed-window error flag/context семантика не са |
| `version.c` | `--version` в `main.swift` | Статичният release идентификатор `Motif mwm 2.3.4 Release.` е пренесен; идентификационният ELF string marker не е |

Остава работа по целия XSMP lifecycle, оставащата POSIX signal handling логика,
WSM wire protocol,
пълната X Resources семантика и `WmResNames.h`, пълния исторически `.mwmrc`
синтаксис, Motif Xt поведение и parity на фокус/стек/иконни кутии. Не е
извършено сравнение на поведението с оригиналния `mwm` в X сървър.

## Build и граници на проекта

SwiftPM и CMake са ограничени до Linux; пакетните providers и инструкциите за
системните X11/Xt/Motif/SM/ICE/Cairo/Xpm зависимости са Linux package-и.

`Package.swift` изгражда Swift executable продукти `mwm`/`dtwm` и `DtwmCore`;
X11 (`CX11`), Xt (`CXT`), Motif (`CXm`), XSMP (`CSM`), ICE (`CICE`), Cairo и Xpm
са системни C модули за interop. Наличието на библиотеките позволява Swift/C
interop, но само по себе си не означава, че CDE session/WSM поведението е пренесено.
`CMakeLists.txt` не изгражда C `mwm`/`Wsm` по подразбиране; те се включват само
с `-DCDE_BUILD_LEGACY_MWM=ON` за сравнителни тестове. Това променя default
build/install пътя, но не означава, че поведението вече е напълно паритетно.

В тази сесия Swift build-ът не можа да се провери: командата `swift` липсва в
PATH на работната среда. Функционалните и X11 интеграционни тестове също не са
изпълнявани.

## Допълнителен dtwm parity одит — 17 декември 2026 г.

| C област | Текущо Swift покритие | Разлики и статус |
| --- | --- | --- |
| `WmMultiHead.c` | `main.swift`, `WindowManager.swift` | Частично: `-multiscreen` стартира отделен WM/event loop и X display connection за всеки избран X screen; root, visual, depth, resources, WSM selection и session snapshot са screen-local. Това не покрива Xinerama monitor-head геометрията от `WmMultiHead.c`. При грешка в един screen вече се иска shutdown на останалите loops, за да не остане процесът частично жив. Няма проверка с различни visual/depth или display restart. |
| `WmOL.c` | Няма еквивалентен Swift модул | OpenLook hints, pushpin, decoration/menu interaction и смесване с Motif hints не са имплементирани. `_OL_*`/OpenLook window-manager extensions изрично остават неподдържани от Swift `dtwm-swift`. |
| `WmImage.c`, `WmGraphics.c`, `WmBackdrop.c`, `WmIDecor.c`, `WmIconBox.c` | `FrameRenderer.swift`, `IconWindow.swift`, `IconBitmapCache.swift`, `IconBox.swift` | Частично: Cairo/X11 pixmap-и, default-screen visual/depth, XBM/XPM bitmap-и и mask/cache lifecycle покриват основни случаи. Непокрити са пълното C pixmap/colormap/depth conversion, backdrop resource semantics, всички XPM/XBM fallback-и, icon-box поведение и някои allocation/error cleanup пътища. |
| `WmError.c`, `WmSignal.c` | `WindowManager.swift`, `main.swift` | Частично: X error handler/logging, termination signal dispatch, child reaping, shutdown cleanup и освобождаване на selection ownership са налични. Няма differential race/error suite за BadWindow/resource exhaustion, X I/O disconnect, signal по време на grab или client destruction. |
| Focus/grabs/colormap | `WindowManager.swift` | Реализирани са focus policy, modal grabs, pointer/keyboard grabs и `WM_COLORMAP_WINDOWS` install ред. Съпоставката с всички C install/uninstall и server-grab преходи остава непроверена. |
| Build/install | `cde/programs/Makefile.am` | Automake компилира Swift продуктите и инсталира Swift `dtwm`/`mwm` под стандартните им имена; C `dtwm` е изключен, а C `mwm` CMake target е opt-in. В тази среда не е изпълнен пълен `configure && make && make install`, следователно install paths и rollback още не са потвърдени runtime. |
| Differential integration | Няма тестова harness реализация | Xephyr C-vs-Swift сценарии, byte-for-byte selection replies и comparison на properties/focus/stacking/geometry/process/session database още не са добавени или изпълнени. Legacy C window manager-ите са изключени от стандартния build/install път; източниците остават за сравнителни проверки. |

Изменението в `main.swift` при multi-screen грешка вече прекратява и останалите
screen loops. В тази среда не е потвърдена Swift компилация или Xephyr сесия;
статусът в таблицата е source-code одит, не runtime parity резултат.
