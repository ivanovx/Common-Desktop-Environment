# TODO: MWM / dtwm Swift migration

Този backlog описва какво остава, за да могат Swift `mwm` и `dtwm` да се
използват стабилно и постепенно да достигнат функционалността на C
реализациите. `mwm` и CDE `dtwm` споделят основата, но `dtwm` има допълнителни
workspace, session и Front Panel изисквания.

Статусът се отбелязва по завършено поведение, а не по броя пренесени C файлове.
Функция се счита за завършена след проверка с подходящ X11/CDE сценарий и
сравнение с C референцията.

## Вече налично

- [x] Swift продуктите `mwm`, `dtwm` и `dtwm-swift`; C `mwm`/`dtwm` остават
  достъпни за паралелно изграждане и сравнение.
- [x] Основни X11 операции: управление на root, осиновяване, frame/reparent,
  MapRequest/ConfigureRequest, основен focus, move/resize и lifecycle state.
- [x] Начална ICCCM/EWMH поддръжка, работни пространства, рамки, икони, менюта,
  bindings и част от CDE/WSM командите.
- [x] CDE `dtsession` startup handshake за Swift `dtwm` и стартиране на отделния
  Swift `dtpanel`.
- [x] Първа XSMP връзка през libSM/libICE; ICE descriptor-ът се обработва в
  Swift event loop; свързани са save-yourself и die callbacks.
- [x] Swift Front Panel и taskbar интеграция; `dtfile`/`dtpad` се управляват
  като обикновени X11 приложения.

## P0 — стабилно управление на прозорци

- [ ] Направи пълна проверка на lifecycle: map, unmap, withdraw, destroy,
  reparent и повторна карта; `ReparentNotify` вече разуправлява клиента и
  чисти старата рамка по модела на C референцията. Остава differential проверка на преходите,
  дублирани frame-и, осиротели икони и client list.
- [ ] Довърши transient/modal дърветата: minimize/restore на цялото дърво,
  правилно наследяване на workspace, фокус и stacking.
- [ ] Провери фокуса във всички режими: explicit, pointer, click-to-focus,
  auto-raise, Alt+Tab, modal grabs и клиенти, които използват `WM_TAKE_FOCUS`.
- [ ] Довърши stacking и ConfigureRequest семантиката, включително sibling
  превод между client/frame прозорци, Above/Below и transient семейства.
- [ ] Съгласувай геометрията с `WM_NORMAL_HINTS`: min/max, increments, aspect,
  gravity, resize edges, maximized/fullscreen и позициониране в workarea.
- [ ] Проверявай EWMH client list, stacking list, active window, desktop,
  hidden/maximized state, allowed actions, frame extents и dock struts при всяка
  смяна на състояние.
- [ ] Увери се, че minimize/restore, workspace switch и shutdown винаги
  възстановяват клиентите и фокуса безопасно.
- [ ] Добави диагностика за X11 protocol errors и неочаквани client lifecycle
  събития, без да прекратяваш целия WM за възстановими грешки.

## P1 — MWM съвместимост

- [ ] Довърши X Resources обработката от `WmResource.c`, `WmResCvt.c` и
  `WmResParse.c`: converters, aliases, defaults, precedence, screen-specific
  ресурси и `WmResNames.h`.
- [ ] Съвмести `.mwmrc` граматиката и поведението: include, менюта, cascade,
  mnemonic и активиране на menu accelerator вече са налични; остават пълна
  cascade/alias семантика, всички separator варианти, function argument-и и
  съпоставка на parse грешките.
- [ ] Съпостави command-line опциите и startup defaults на C `mwm`, Xt/Xrm
  app-name/class избора и screen selection.
- [ ] Пренеси липсващите `f.*` действия за прозорци, root, икони, менюта,
  клиентски команди и restart/quit.
- [ ] Довърши client-command protocol-а и синхронизирай динамичните менюта с
  enable/disable/rename/remove и уведомленията от клиента.
- [ ] Съпостави Motif hints/functions/decorations и правила за dialog,
  transient, input-only и override-redirect прозорци.

## P1 — CDE `dtwm` и workspace поведение

- [ ] Пренеси WSM двоичния wire protocol от `WmWsm.c` и `WmWsmLib`; текущите
  свойства и команди не са достатъчни за пълна CDE workspace съвместимост.
- [ ] Довърши workspace операции: create/delete/rename, occupancy, presence,
  sticky windows, restore на предишен workspace и конфликт с modal прозорци.
- [ ] Довърши Front Panel контролерите: специални control типове, точни
  PUSH/DROP действия, Help, double-click policy и drop targets в подпанелите.
- [ ] Съвмести `_DT_WM_REQUEST`, `_DT_WORKSPACE_HINTS`, presence и session
  callback поведението с C `dtwm`.
- [ ] Потвърди, че `dtsession` стартира Swift `dtwm`, изчаква ready handshake,
  стартира само един panel и правилно реагира на отказ/timeout на WM.
- [ ] Запази C `dtwm` като отделен изпълним файл при инсталация и направи
  избора на C/Swift реализация видим в диагностичния лог.

## P1 — XSMP и възстановяване на сесия

- [ ] Реализирай save-yourself phase 1/2, save-complete и shutdown-cancelled;
  отговаряй на save request само след успешно записване.
- [ ] Публикувай и възстановявай XSMP client ID, restart style, restart
  command, clone command и discard command.
- [ ] Пренеси CDE `dtwm.db`: client geometry, screen, iconic state, workspace,
  icon positions, client matching и proxy-client entries.
- [ ] Съгласувай XSMP записа с ICCCM `WM_SAVE_YOURSELF`; избягвай
  едновременни/дублирани snapshots и изчаквай клиентите когато протоколът го
  изисква.
- [ ] Запази JSON snapshots само като помощна dev функция, а не като
  заместител на XSMP и CDE форматите.
- [ ] Провери session shutdown, die callback, restart и повторен login с C
  `dtsession` и с различни session manager среди.

## P2 — Визия, икони и крайни случаи

- [ ] Довърши GNOME 2 / GTK2 Clearlooks рамките, бутоните и менюто за window
  actions; запази override ресурсите и CDE/Motif функциите.
- [ ] Довърши graphics/image parity за pixmap-и с различна depth, C image
  conversion/fallback и реални X11 проверки на shadow/background pixmap-ите,
  active/inactive ресурси и icon masks.
- [ ] Довърши icon box parity: конфигурируем layout/geometry, Motif selection
  и drag поведение, collision, restore и workspace-specific икони.
- [ ] Провери colormap policy, multi-screen, Xinerama/workarea, display resize,
  signal shutdown и WM crash recovery.
- [ ] Провери прозорците на Swift `dtfile`/`dtpad` през `mwm` и `dtwm`:
  WM_CLASS, focus, taskbar, move/resize, minimize/restore и close.

## P3 — изграждане и приемане

- [ ] Осигури един Linux build workflow за Swift пакетите и C референциите;
  документитай нужните X11/Xt/Motif/SM/ICE/Cairo/Xpm зависимости.
- [ ] Записвай в startup лог executable path, реализация/version, display,
  screen и дали CDE session manager е намерен.
- [ ] Подготви differential сценарии за C `mwm` ↔ Swift `mwm` и C `dtwm` ↔
  Swift `dtwm-swift` в отделни Xephyr/Xvfb сървъри.
- [ ] Сравнявай window properties, client/stacking lists, geometry, focus,
  workspace, minimize/restore, restart и exit поведение.
- [ ] Отметни subsystem за завършен само след преминаване на неговите сценарии
  или след запис на изрично приета разлика спрямо C реализацията.

## Първи следващ етап

1. Довършване на P0 lifecycle/focus/stacking и преглед на EWMH свойствата.
2. Завършване на XSMP фазите и restart properties.
3. Реализация на WSM wire protocol и `dtwm.db`.
4. Differential проверка на прозорци и taskbar в C/Swift сесии.

Подробното състояние на вече пренесените C модули е в
[`MIGRATION_STATUS.md`](MIGRATION_STATUS.md); етапите и зависимостите са в
[`MIGRATION_ROADMAP.md`](MIGRATION_ROADMAP.md).
