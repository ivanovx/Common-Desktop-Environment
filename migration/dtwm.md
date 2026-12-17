# dtwm: оставаща миграция от C към Swift

## Обхват и критерий

Този backlog покрива CDE разширенията на `motif/clients/dtwm` спрямо общия
Motif window manager. Swift изпълнимият код е в `motif/Sources/Dtwm` и
`motif/Sources/DtwmCore`; старите C файлове са референция за сравнение.
Общите `mwm` пропуски (window lifecycle, `.mwmrc`, X Resources, Motif hints и
графика) остават в [`migrаtion/mwm.md`](../migrаtion/mwm.md) и важат и за
`dtwm`, освен ако тук е указано друго.

Статусът по-долу е backlog, не твърдение за липса на всякаква реализация.
Функция се отбелязва завършена само след сравнение със съответния C сценарий;
наличието на Swift тип, property или UI контрол само по себе си не доказва
поведенчески паритет.

## P0 — WSM двоичен протокол и workspace семантика

- [x] Пренеси X11 selection transport слоя на `WmWsmLib`: Swift обработва
  `WM_Sn`/`WSM_Sn`, target/property/format проверка, TARGETS/MULTIPLE/TIMESTAMP,
  асинхронно изпращане и получаване, reply callback lifecycle, timeout и
  конверсионни откази. Нужен е последващ wire-level differential тест срещу
  Motif UTM/C `WmWsmLib`.
- [x] Свържи `DtwmCore.WSMProtocol` codec-а и selection transport-а със Swift
  `dtwm` event loop-а. Transport-ът dispatch-ва през `onWsmRequest` hook;
  dtwm-specific request handler/state mapping остава отделна задача.
- [ ] Реализирай/сравни семантиката за CONNECT/version negotiation, EXTENSIONS,
  CONFIG_FORMAT, GET_STATE, SET_STATE и REGISTER_WINDOW; запази screen-local
  negotiation state и legacy error codes.
- [ ] Реализирай WM-specific WSM targets: get/set background window, windows
  query, focus и pointer; провери location flags, property matching,
  allowed/prohibited атрибути и резултатните window/property списъци.
- [ ] Свържи WSM state с реалните workspace, frame, client/icon и stacking
  данни. Провери special/icon window ID mask, global/window/icon data format,
  partial config diffs и window property updates.
- [ ] Сравни workspace protocol properties/actions ба C `WmWsm.c`,
  `WmProtocol.c` и `WmWsmLib/*.c`; C `WmWsm.c` съдържа и `GetPCD` ancestry
  lookup, който трябва да има Swift еквивалент и проверка при frame/icon дерева.

## P0 — прозорци във workspaces и CDE състояния

- [ ] Съпостави `WmWrkspace.c`, `WmWinState.c`, `WmWinList.c`, `WmWinInfo.c` и
  `WmManage.c`: add/remove/rename workspace, текущ workspace, occupancy,
  sticky/all-workspaces прозорци, minimize/restore, transient/modal семейства и
  restart/adoption поведение.
- [ ] Провери атомарност и синхронизация между workspace switch, active/focused
  прозорец, stacking, visibility, task list и `_DT_WORKSPACE_*` properties.
- [ ] Довърши протокола за workspace occupancy/presence и multi-window selection;
  провери `f.occupy`, `f.occupy_all`, `f.remove`, create/delete/title и
  `f.workspace_presence` срещу C поведение, включително грешки и edge cases.
- [ ] Имплементирай липсващите CDE WM actions и context-и; action-и, разпознати
  от parser-а, не трябва да завършват като no-op. Подробният общ MWM action
  списък остава в `migrаtion/mwm.md`.

## P1 — Front Panel, подпанели и desktop integration

- [ ] Съпостави `WmFP.c`, `UI.c`, `PanelS.c`, `Button.c` и `Clock.c` с
  `FrontPanelController.swift`/`FrontPanel.swift` и `dtpanel-swift`: всички
  control типове, server/client panel режим, позиции/геометрия, auto-hide/lock,
  менюта, clock, help, session exit и контролни ресурси.
- [ ] Довърши drop targets във всички подпанели, drag/drop протоколите и CDE
  action semantics за `PUSH_ACTION`/`DROP_ACTION`, включително multiple files,
  selection transfer и отказ на неподдържан target.
- [ ] Провери CDE front-panel startup, ready handshake и shutdown/restart с
  реалния `dtsession`; гарантирай, че забавяне или падане на panel-а не блокира
  WM event loop или спира часовника/управлението на прозорци.
- [ ] Съпостави desktop/backdrop/window icon и CDE application launch пътищата;
  провери глобалния icon lookup, legacy XPM/XBM fallback и пропуснати help,
  action database и ToolTalk hook-ове.

## P1 — CDE протоколи, сесия и комуникация

- [ ] Довърши `WmXSMP.c` parity за save-yourself фази, phase 2, save-complete,
  shutdown-cancelled, die, interaction request/grant/deny, restart/clone/
  discard properties, client ID и reconnect/timeout handling.
- [ ] Съпостави CDE `dtwm.db` и proxy-client persistence форматите: client
  geometry, workspace occupancy, iconic state, stacking, icon position и
  възстановяване след session restart. JSON snapshot-ът не замества XSMP/CDE
  persistence contract.
- [ ] Съпостави `WmIPC.c`, `WmProtocol.c` болон `WmEwmh.c`: CDE session
  messages, ToolTalk/desktop-service hooks, `_DT_SM_*` properties, Motif
  client-command interface (CCI), EWMH/ICCCM interoperability, TARGETS,
  MULTIPLE и timestamp semantics.
- [ ] Пренеси Help service integration от `WmHelp.c`: `f.help`/help mode,
  topic/context lookup, locale-aware volumes, fallback при липсващ viewer и
  keyboard help actions.

## P1 — ресурси, парсери и locale

- [ ] Съпостави `WmResParse.c`, `WmParse.c`, `WmParseP.c`, `Parse.c`,
  `WmResource.c`, `WmResCvt.c`, `WmResNames.h` и `DataBaseLoad.c`: dtwm
  resource names/defaults/converters, system/user precedence, screen/client
  scopes, locale databases, malformed input diagnostics и legacy aliases.
- [ ] Довърши CDE `sys.dtwmrc`/user `dtwmrc` синтаксиса и функциите, които
  надграждат `.mwmrc`: workspace menus, front-panel commands, workspace
  functions, action database references, aliases/includes и error recovery.
- [ ] Съпостави locale/message catalog поведение на `dtwm.msg`, `XtLocaleBridge`
  и help/resources; преведи и форматирай диагностиките според CDE locale.

## P2 — разширени X11/DTWM подсистеми

- [ ] Multi-head/multi-screen (`WmMultiHead.c`): screen-specific root,
  selection ownership, resources, workspace state, panel placement, geometry,
  display restart и screens с различни размери/visual/depth.
- [ ] OpenLook compatibility (`WmOL.c`): hints, decorations, pushpin,
  window-menu behavior и interaction with Motif hints; документирай изрично
  кои legacy extensions не се поддържат.
- [ ] Graphics/image/backdrop parity от `WmImage.c`, `WmGraphics.c`,
  `WmBackdrop.c`, `WmIDecor.c`, `WmIconBox.c`: pixmap depth/visual/colormap,
  XPM/XBM fallback, masks, icon box management, backdrop resources и cleanup.
- [ ] CDE error recovery/diagnostics (`WmError.c`, `WmSignal.c`): X protocol
  errors, client destruction races, recoverable resource failures, signal
  shutdown, child reaping, logging и стабилно освобождаване на grabs/selections.
- [ ] Проверка на server grabs, colormap install/uninstall, focus transitions,
  keyboard/pointer grabs и startup/shutdown ordering спрямо C implementation.

## P2 — build, install и parity acceptance

- [ ] `configure`/`make`/`make install` да изграждат и инсталират `dtwm-swift`
  и всички Swift зависимости/resources без да подменят C `dtwm` по време на
  сравнителния етап; проверявай install paths и session selection.
- [ ] Създай differential Xephyr сценарии C `dtwm` срещу Swift `dtwm-swift`:
  workspace switch/occupancy, presence dialog, WSM client request, CDE panel,
  session save/restart, multi-screen, menu/action, help, icon/colormap и
  клиентски race/error cases.
- [ ] Сравни X properties, selection replies (байт по байт), focus, stacking,
  geometry, workspace visibility, process lifecycle и CDE session database.
- [ ] Обнови `motif/MIGRATION_STATUS.md` и тази бележка с резултати/разлики;
  изключвай legacy C модули от основния път само след паритет и rollback
  проверка.

## Основни C референции

- `motif/clients/dtwm/` — пълният CDE dtwm слой; особено `WmWrkspace.c`,
  `WmWsm.c`, `WmFP.c`, `PanelS.c`, `WmXSMP.c`, `WmIPC.c`, `WmProtocol.c`,
  `WmHelp.c`, `WmMultiHead.c`, `WmOL.c`, `WmResParse.c`, `WmResource.c` и
  `WmBackdrop.c`.
- `motif/clients/mwm/WmWsmLib/` — WSM packing/unpacking, selection transport,
  callbacks, negotiation, utility и освобождаване на данни.
- `motif/Sources/Dtwm/` и `motif/Sources/DtwmCore/` — Swift реализация.
- `motif/MIGRATION_STATUS.md` и `motif/MIGRATION_ROADMAP.md` — общ статус и
  MWM/dtwm пътна карта.
