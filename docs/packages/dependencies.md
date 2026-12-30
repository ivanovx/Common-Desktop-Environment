# Зависимости между модулите

[← Към съдържанието](../README.md)

Таблиците са извлечени от `cde-swift/Package.swift` за версия 0.0.209. При разминаване верен е `Package.swift`. Тестовите модули не са включени.

```mermaid
flowchart TD
    A[Apps] --> K[Kits]
    T[Tools] --> K
    K --> P[Platform]
    P --> C[Core]
    C --> S[CShim]
```

Стрелките показват позволената посока. Слой може да прескочи следващия, например програма може да ползва Core направо.

## Apps (57)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `dtcalc` | програма | `Apps/dtcalc/dtcalc` | `DtCalcCore`, `CX11`, `CCairo`, `MotifTheme`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDtSvc`, `DtwmCore`, `CDEGeometry` |
| `DtCalcCore` | библиотека | `Apps/dtcalc/DtCalcCore` | няма |
| `dtcm` | програма | `Apps/dtcm/dtcm` | `DtCmCore`, `CX11`, `CCairo`, `MotifTheme`, `MotifGraphics`, `MotifControls`, `MotifDtSvc`, `DtSvcCore`, `CDEGeometry` |
| `dtcm_delete` | програма | `Apps/dtcm/dtcm_delete` | `DtCmCore` |
| `dtcm_insert` | програма | `Apps/dtcm/dtcm_insert` | `DtCmCore` |
| `dtcm_lookup` | програма | `Apps/dtcm/dtcm_lookup` | `DtCmCore` |
| `DtCmCore` | библиотека | `Apps/dtcm/DtCmCore` | `CDEText` |
| `dtcontrol` | програма | `Apps/dtcontrol/dtcontrol` | `CDEImages`, `CDEText`, `CDEWork`, `DesktopModel`, `DtControlCore`, `DtSvcCore`, `DtPanelCore`, `CDEBus`, `CDEVersion`, `CX11`, `CCairo`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `MotifDtSvc`, `CDEGeometry` |
| `DtControlCore` | библиотека | `Apps/dtcontrol/DtControlCore` | `CDEVersion`, `DtPanelCore` |
| `dtcreate` | програма | `Apps/dtcreate/dtcreate` | `DtCreateCore`, `CCairo`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `MotifDtSvc`, `DtSvcCore`, `CDEGeometry` |
| `DtCreateCore` | библиотека | `Apps/dtcreate/DtCreateCore` | `CDEText` |
| `DtCopy` | програма | `Apps/dtfile/DtCopy` | `DtFileCore` |
| `DtFile` | програма | `Apps/dtfile/DtFile` | `CDEText`, `CDEWork`, `CDEFreedesktop`, `DtFileCore`, `DtPanelCore`, `CX11`, `CCairo`, `MotifTheme`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `DesktopModel`, `CDEGeometry` |
| `DtFileCore` | библиотека | `Apps/dtfile/DtFileCore` | `CDEText` |
| `dthello` | програма | `Apps/dthello/dthello` | `DtHelloCore`, `DtPanelCore`, `MotifDesktop`, `CX11`, `CCairo`, `MotifTheme`, `MotifX11`, `MotifGraphics`, `MotifControls`, `DtwmCore`, `CDEGeometry` |
| `DtHelloCore` | библиотека | `Apps/dthello/DtHelloCore` | няма |
| `DTIcon` | програма | `Apps/dticon/DTIcon` | `CX11`, `CCairo`, `MotifGraphics`, `MotifX11`, `SVGRendering`, `CDEGeometry`, `CDEImages` |
| `dtcheckpass` | програма | `Apps/dtlock/dtcheckpass` | `PAMCore` |
| `dtlock` | програма | `Apps/dtlock/dtlock` | `CCairo`, `CDESystemPaths`, `CDEVersion`, `CDEWork`, `CX11`, `MotifGraphics`, `MotifScreen`, `MotifX11`, `PAMCore` |
| `DtChooser` | програма | `Apps/dtlogin/DtChooser` | `DtGreetUI` |
| `DtGreet` | програма | `Apps/dtlogin/DtGreet` | `DtGreetUI` |
| `DtGreetUI` | библиотека | `Apps/dtlogin/DtGreetUI` | `CDEText`, `DtLoginCore`, `DtPanelCore`, `CCairo`, `MotifX11`, `MotifGraphics`, `MotifTheme`, `MotifDesktop`, `MotifScreen`, `DesktopModel` |
| `DtLogin` | програма | `Apps/dtlogin/DtLogin` | `DtLoginCore`, `DtLoginX11` |
| `DtLoginCore` | библиотека | `Apps/dtlogin/DtLoginCore` | `CDESystemPaths`, `CLogin`, `PAMCore`, `CDEResources`, `CDEWork` |
| `DtLoginX11` | библиотека | `Apps/dtlogin/DtLoginX11` | `DtLoginCore`, `CX11` |
| `DtPad` | програма | `Apps/dtpad/DtPad` | `DtPadCore`, `CX11`, `MotifControls`, `MotifGraphics`, `MotifX11`, `CDEGeometry`, `MotifTheme` |
| `DtPadCore` | библиотека | `Apps/dtpad/DtPadCore` | няма |
| `DtPanel` | програма | `Apps/dtpanel/DtPanel` | `CDEText`, `CDEWork`, `DtPanelCore`, `CX11`, `CCairo`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `CDEGeometry`, `MotifDtSvc`, `MotifTheme`, `CDEImages`, `CDEBus` |
| `dtpdm` | програма | `Apps/dtpdm/dtpdm` | `DtPdmCore`, `MotifGraphics`, `MotifControls`, `MotifDtSvc`, `DtSvcCore`, `CDEGeometry` |
| `DtPdmCore` | библиотека | `Apps/dtpdm/DtPdmCore` | няма |
| `DtPrintCore` | библиотека | `Apps/dtprintinfo/DtPrintCore` | `CDEText`, `DtSvcCore` |
| `dtprintinfo` | програма | `Apps/dtprintinfo/dtprintinfo` | `DtPrintCore`, `CCairo`, `MotifTheme`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `MotifDtSvc`, `DtwmCore`, `DtSvcCore`, `CDEGeometry` |
| `dtscreen` | програма | `Apps/dtscreen/dtscreen` | `DtScreenCore`, `CX11`, `DtwmCore` |
| `DtScreenCore` | библиотека | `Apps/dtscreen/DtScreenCore` | няма |
| `DtSessionSwift` | програма | `Apps/dtsession/DtSessionSwift` | `CDEText`, `DesktopModel`, `CDESystemPaths`, `CDEBus`, `CDEFreedesktop`, `CDEWork`, `DtSvcCore`, `CDEVersion`, `CICE`, `CReaper`, `CSM`, `CX11`, `MotifX11`, `CDEICE` |
| `dtshutdown` | програма | `Apps/dtshutdown/dtshutdown` | `CDEBus`, `CDESystemPaths`, `CDEVersion`, `DtPanelCore`, `DtSvcCore`, `MotifControls`, `MotifDesktop`, `MotifDtSvc` |
| `dtstyle` | програма | `Apps/dtstyle/dtstyle` | `CDEText`, `CDEWork`, `DtStyleCore`, `DtSvcCore`, `DtSvc`, `DtPanelCore`, `CX11`, `CCairo`, `MotifTheme`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `MotifDtSvc`, `DtwmCore`, `DesktopModel`, `CDEGeometry` |
| `DtStyleCore` | библиотека | `Apps/dtstyle/DtStyleCore` | `DtSvcCore` |
| `DtTaskCore` | библиотека | `Apps/dttaskman/DtTaskCore` | `DtPanelCore`, `DtSvcCore` |
| `dttaskman` | програма | `Apps/dttaskman/dttaskman` | `CDEBus`, `CDEVersion`, `CDEWork`, `CCairo`, `CX11`, `DtTaskCore`, `MotifControls`, `MotifDesktop`, `MotifGraphics`, `MotifX11`, `CDEGeometry` |
| `DtTerm` | програма | `Apps/dtterm/DtTerm` | `CMemory`, `DtTermCore`, `DtTermSystem`, `DtTermPango`, `MotifTheme`, `MotifX11`, `CDEWork` |
| `DtTermCore` | библиотека | `Apps/dtterm/DtTermCore` | `DtTermWideChar` |
| `dtaction` | програма | `Apps/dttools/dtaction` | `DtSvc`, `DtSvcCore`, `MotifDtSvc`, `MotifX11`, `MotifGraphics`, `CX11` |
| `dtappgather` | програма | `Apps/dttools/dtappgather` | `DtAppGathering` |
| `DtAppGathering` | библиотека | `Apps/dttools/DtAppGathering` | няма |
| `DtChildMonitor` | библиотека | `Apps/dttools/DtChildMonitor` | `DtSvcCore`, `CDEWork` |
| `dtdbcache` | програма | `Apps/dttools/dtdbcache` | `DtSvcCore`, `CDEBus`, `CDEWork` |
| `dtdspmsg` | програма | `Apps/dttools/dtdspmsg` | `DtMessageText`, `CNLTypes` |
| `dterror` | програма | `Apps/dttools/dterror` | `MotifControls`, `MotifDtSvc` |
| `dtexec` | програма | `Apps/dttools/dtexec` | `DtChildMonitor`, `CDEWork` |
| `DtMessageText` | библиотека | `Apps/dttools/DtMessageText` | няма |
| `dtsearchpath` | програма | `Apps/dttools/dtsearchpath` | `DtSearchPaths` |
| `DtSearchPaths` | библиотека | `Apps/dttools/DtSearchPaths` | `DtSvcCore` |
| `dttypes` | програма | `Apps/dttools/dttypes` | `DtSvcCore` |
| `dtwelcome` | програма | `Apps/dtwelcome/dtwelcome` | `CCairo`, `CDEGeometry`, `CDEVersion`, `CX11`, `DtPanelCore`, `DtWelcomeCore`, `MotifControls`, `MotifDesktop`, `MotifGraphics`, `MotifTheme`, `MotifX11` |
| `DtWelcomeCore` | библиотека | `Apps/dtwelcome/DtWelcomeCore` | няма |
| `Dtwm` | програма | `Apps/dtwm/Dtwm` | `CDESystemPaths`, `CDEText`, `CDEWork`, `DtwmCore`, `DtSvcCore`, `MotifTheme`, `MotifX11`, `MotifGraphics`, `MotifControls`, `MotifDesktop`, `CX11`, `CXext`, `CSM`, `CICE`, `CCairo`, `CXpm`, `DtPanelCore`, `CDEVersion`, `CDEBus`, `CDEGeometry`, `CDEImages`, `CDEICE` |

## Tools (11)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `cdeinstall` | програма | `Tools/dtbuild/cdeinstall` | `CDEImages`, `DtBuildCore`, `CDEVersion`, `SVGRendering` |
| `DtBuildCore` | библиотека | `Tools/dtbuild/DtBuildCore` | `CDEVersion` |
| `dtcpp` | програма | `Tools/dtbuild/dtcpp` | `DtBuildCore` |
| `dtmerge` | програма | `Tools/dtbuild/dtmerge` | `DtBuildCore` |
| `dtperf` | програма | `Tools/dtperf/dtperf` | `DtPerfCore` |
| `DtPerfCore` | библиотека | `Tools/dtperf/DtPerfCore` | няма |
| `ewmhcheck` | програма | `Tools/ewmhcheck` | `WMToolSupport`, `CX11`, `CXext` |
| `wmclose` | програма | `Tools/wmclose` | `WMToolSupport`, `CX11` |
| `wmstress` | програма | `Tools/wmstress` | `WMToolSupport`, `CX11` |
| `WMToolSupport` | библиотека | `Tools/WMToolSupport` | `CX11` |
| `xshot` | програма | `Tools/xshot` | `WMToolSupport`, `CX11`, `CCairo` |

## Kits (6)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `DesktopModel` | библиотека | `Kits/DesktopModel` | няма |
| `DtPanelCore` | библиотека | `Kits/DtPanelCore` | `CDEWork`, `CDEText`, `CDEFreedesktop`, `SVGRendering`, `CDEGeometry`, `CDEImages` |
| `DtSvc` | библиотека | `Kits/DtSvc` | `DtSvcCore`, `CDEBus` |
| `MotifDesktop` | библиотека | `Kits/MotifDesktop` | `CDESystemPaths`, `CDEWork`, `MotifControls`, `CCairo`, `DtPanelCore`, `MotifGraphics`, `MotifTheme`, `MotifX11`, `CDEImages` |
| `MotifDtSvc` | библиотека | `Kits/MotifDtSvc` | `MotifControls`, `DtwmCore`, `MotifGraphics`, `MotifX11`, `CX11`, `CCairo`, `DtSvc`, `DtSvcCore`, `CDEGeometry` |
| `MotifScreen` | библиотека | `Kits/MotifScreen` | `CCairo`, `CDEGeometry`, `CLogin`, `CX11`, `DesktopModel`, `DtPanelCore`, `MotifDesktop`, `MotifGraphics`, `MotifTheme`, `MotifX11` |

## Platform (7)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `PAMCore` | библиотека | `Platform/CDEAuth/PAMCore` | `CLogin`, `CPAM` |
| `CDEICE` | библиотека | `Platform/CDEICE` | `CICE` |
| `CDEBus` | библиотека | `Platform/CDEMessaging/CDEBus` | `CDBus`, `CDEWork` |
| `MotifControls` | библиотека | `Platform/CDEMotifBridge/MotifControls` | `MotifX11`, `MotifGraphics`, `MotifTheme`, `CX11`, `CCairo`, `CDEGeometry` |
| `MotifGraphics` | библиотека | `Platform/CDEMotifBridge/MotifGraphics` | `CMemory`, `CDEWork`, `MotifTheme`, `MotifX11`, `CX11`, `CXext`, `CCairo`, `CDEGeometry`, `CDEImages` |
| `MotifX11` | библиотека | `Platform/CDEMotifBridge/MotifX11` | `CX11`, `CDEWork` |
| `SVGRendering` | библиотека | `Platform/SVGRendering` | `CCairo` |

## Core (11)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `DtSvcCore` | библиотека | `Core/CDECore/DtSvcCore` | няма |
| `CDEFreedesktop` | библиотека | `Core/CDEFreedesktop` | `CDESystemPaths` |
| `CDEGeometry` | библиотека | `Core/CDEGeometry` | няма |
| `CDEImages` | библиотека | `Core/CDEImages` | `CDESystemPaths` |
| `CDEResources` | библиотека | `Core/CDEResources` | няма |
| `CDESystemPaths` | библиотека | `Core/CDESystemPaths` | няма |
| `CDEText` | библиотека | `Core/CDEText` | няма |
| `MotifTheme` | библиотека | `Core/CDETheme/MotifTheme` | няма |
| `CDEVersion` | библиотека | `Core/CDEVersion` | няма |
| `CDEWork` | библиотека | `Core/CDEWork` | няма |
| `DtwmCore` | библиотека | `Core/DtwmCore` | `CDESystemPaths`, `CDEResources` |

## CShim (15)

| Модул | Вид | Път в `Sources/` | Зависи от |
|---|---|---|---|
| `CCairo` | C библиотека | `CShim/CCairo` | няма |
| `CDBus` | C библиотека | `CShim/CDBus` | няма |
| `CICE` | C библиотека | `CShim/CICE` | няма |
| `CLogin` | C библиотека | `CShim/CLogin` | няма |
| `CMemory` | C библиотека | `CShim/CMemory` | няма |
| `CNLTypes` | C библиотека | `CShim/CNLTypes` | няма |
| `CPAM` | библиотека | `CShim/CPAM` | няма |
| `CReaper` | C библиотека | `CShim/CReaper` | няма |
| `CSM` | C библиотека | `CShim/CSM` | няма |
| `CX11` | C библиотека | `CShim/CX11` | няма |
| `CXext` | C библиотека | `CShim/CXext` | няма |
| `CXpm` | C библиотека | `CShim/CXpm` | няма |
| `DtTermPango` | C библиотека | `CShim/DtTermPango` | няма |
| `DtTermSystem` | C библиотека | `CShim/DtTermSystem` | няма |
| `DtTermWideChar` | C библиотека | `CShim/DtTermWideChar` | няма |
