# Kits: общ код за няколко програми

[← Към съдържанието](../README.md)

Шест модула в `cde-swift/Sources/Kits`. Програма не може да ползва кода на друга програма. Щом две имат нужда от едно и също, то идва тук.

```mermaid
flowchart BT
    subgraph kits["Kits"]
        DM[DesktopModel]
        PC[DtPanelCore]
        SVC[DtSvc]
        MD[MotifDesktop] --> PC
        MS[MotifDtSvc] --> SVC
        SCR[MotifScreen] --> MD
    end
    PC --> FD[CDEFreedesktop]
    PC --> SVG[SVGRendering]
    SVC --> SC[DtSvcCore]
    SVC --> BUS[CDEBus]
    MD --> CTL[MotifControls]
    MS --> CTL
    MS --> WC[DtwmCore]
```

Показани са основните зависимости; всички са в [таблицата](dependencies.md).

| Kit | Кой го използва |
|---|---|
| `DesktopModel` | `dtfile`, `dtgreet`, `dtstyle`, `dtcontrol`, `dtsession` |
| `DtPanelCore` | `dtwm`, `dtpanel`, `dtfile`, `dtstyle`, `dtcontrol`, `dttaskman`, `dtwelcome`, `dthello`, `dtgreet`, `MotifDesktop` |
| `DtSvc` | `dtstyle`, `dtaction`, `MotifDtSvc` |
| `MotifDesktop` | `dtwm`, `dtpanel`, `dtfile`, `dtstyle`, `dtcontrol`, `dttaskman`, `dtwelcome`, `dthello`, `dtcreate`, `dtprintinfo`, `dtgreet` |
| `MotifScreen` | `dtgreet`, `dtchooser`, `dtlock` |
| `MotifDtSvc` | `dtcalc`, `dtcm`, `dtcreate`, `dtpanel`, `dtpdm`, `dtprintinfo`, `dtstyle`, `dtcontrol`, `dtaction`, `dterror` |

## DesktopModel
Работният плот като данни: `DesktopFolder` (файловете на плота), `DesktopLayout` (местата на иконите), `DesktopSettings` (`desktop.json`). `dtstyle` променя настройките, а `dtfile -desktop` ги показва. Тук е и `SessionLocale` (`~/.dt/locale`): `dtcontrol` го записва, `dtsession` го прилага.

## DtPanelCore
Предният панел без прозорци:

- четене на `.fp` и `.dt` (`FpResolver`) и подреждане (`PanelLayout`);
- намиране на икони (`IconLocator`, `IconNames`, `ApplicationIcons`, `SVGCache`);
- каталог на инсталираните програми (`DesktopApplicationCatalog`);
- данните за аплетите (мрежа, батерия, звук) и настройките им (`AppletSettings`);
- `ActionRegistry`: кое действие стои зад бутона.

## DtSvc
Изпълнява действията и праща съобщения: `ActionInvoker`, `CommandLauncher`, `MessageSender`, `BufferFile`, `ActionInterface`. Решението какво да се пусне идва от [DtSvcCore](core.md#dtsvccore).

```mermaid
sequenceDiagram
    participant P as Програма
    participant I as ActionInvoker (DtSvc)
    participant A as ActionPlanner (DtSvcCore)
    participant L as CommandLauncher
    participant M as MessageSender
    P->>I: действие и файлове
    I->>A: какво да се изпълни
    A-->>I: план
    alt команда
        I->>L: пусни процес
    else съобщение
        I->>M: прати по D-Bus
    end
```

## MotifDesktop
Видимата страна на `DtPanelCore`: икони (`DesktopIconCache`, `DesktopImage`), тапети (`WallpaperCache`), меню с програмите (`LaunchMenuModel`, `InstalledApplications`), пускане на програма (`DesktopLauncher`) и логото.

## MotifDtSvc
Основа за програмите с прозорец: базовият клас `DesktopProgram`, въпросите към потребителя при действие (`ActionDialogs`) разговорът с dtwm за работните пространства (`WorkspaceClient`) и записът на X ресурси за сесията (`SessionPreferences`).

## MotifScreen
Прозорец върху целия екран с един диалог: екранът за вход и заключеният екран. `ScreenWindow` държи прозореца, клавиатурата и мишката, `ScreenDialog` е договорът на диалога, `Painter` и `DialogFrame` рисуват, `TextField` е полето за парола, `PasswordMemory` пази паролата от чужди очи. От тапета в паметта стои само частта под диалога.
