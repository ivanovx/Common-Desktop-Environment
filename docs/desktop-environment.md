# Графичната среда

Този документ показва кои процеси образуват средата, кой ги пуска и какво прави всеки. Подробностите са в [Вход](login.md), [Сесия](session.md) и [Прозоречен мениджър](window-manager.md).

## Дърво на процесите

```mermaid
flowchart TB
    init["systemd или rc"] --> dtlogin["<b>dtlogin</b><br/>главен процес, root"]
    dtlogin --> X["X сървър :0"]
    dtlogin --> child["<b>dtlogin</b><br/>процес за дисплея, root"]
    child -->|"преди входа"| dtgreet["<b>dtgreet</b><br/>екран за вход, без права"]
    child -->|"след входа"| Xsession["<b>Xsession</b><br/>скрипт, потребителят"]
    Xsession -.->|"поздрав до готовност"| dthello["dthello"]
    Xsession --> dtsession["<b>dtsession</b><br/>мениджър на сесията"]
    dtsession -->|"ако няма шина"| dbus["dbus-daemon"]
    dtsession --> dtwm["<b>dtwm</b><br/>прозорци и панел"]
    dtsession --> desktop["<b>dtfile -desktop</b><br/>тапет и икони"]
    dtsession --> restored["възстановени програми"]
    dtsession --> autostart["XDG autostart"]
    dtwm --> launched["програми от менюто и панела"]
```

`dtlogin` не е задължителен. Средата може да се пусне и с друг екран за вход чрез `cde.desktop`, който `cdeinstall` приготвя в `cde-swift/build/contrib/`.

## Какво вижда потребителят

```mermaid
flowchart TB
    subgraph screen["Екранът"]
        root["Работен плот: тапет, икони, меню<br/><b>dtfile -desktop</b>"]
        windows["Прозорци на програмите<br/>рамки от <b>dtwm</b>"]
        notes["Известия горе вдясно<br/><b>dtwm</b>"]
        subgraph panel["Преден панел: <b>dtwm</b>"]
            launch["Launch меню"]
            controls["Бутони и подпанели"]
            spaces["Работни пространства"]
            tray["Системна лента"]
            applets["Аплети и часовник"]
        end
    end
```

## Ролите на основните процеси

| Процес | Отговаря за | Ако спре |
|---|---|---|
| `dtlogin` | X сървъра, проверката на паролата, правата на сесията | Няма екран за вход; приложеният systemd файл не го пуска автоматично отново |
| `dtgreet` | Рисуване на екрана за вход и въпросите към потребителя | `dtlogin` пуска нов екран |
| `dtsession` | Пускане, запазване и край на сесията, цветовете на палитрата | Сесията приключва |
| `dtlock` | Заключения екран и проверката на паролата. Работи само докато екранът е заключен. | `dtsession` го пуска отново веднага |
| `dtwm` | Рамки, фокус, работни пространства, панел, известия, системна лента | `dtsession` го пуска до 2 пъти, после сесията приключва |
| `dtfile -desktop` | Тапет, икони и меню на работния плот | Сесията продължава без работен плот |
| `dbus-daemon` | Съобщенията между програмите | Прозорците работят, но заявките между програмите не минават |

## Жизнен цикъл

```mermaid
stateDiagram-v2
    [*] --> Greeter: dtlogin пуска X и екрана
    Greeter --> Greeter: грешна парола
    Greeter --> Starting: успешен вход
    Starting --> Running: dtwm праща _DT_WM_READY
    Running --> Saving: изход от сесията
    Saving --> Running: програма отказва изхода
    Saving --> Greeter: всичко е запазено и спряно
    Greeter --> [*]: изключване или рестартиране

    Greeter: Екран за вход
    Starting: Стартиране на сесията
    Running: Работа
    Saving: Запазване
```

## От натиснат бутон до пусната програма

```mermaid
sequenceDiagram
    actor U as Потребител
    participant X as X сървър
    participant W as dtwm
    participant P as Нова програма

    U->>X: щракване върху бутон в панела
    X->>W: ButtonPress и ButtonRelease
    W->>W: намира действието в .dt файловете
    W->>P: пуска командата му
    P->>X: създава прозорец, MapWindow
    X->>W: MapRequest
    W->>X: слага прозореца в рамка и го показва
    W->>X: обновява _NET_CLIENT_LIST
    W->>W: добавя прозореца в панела
```

Действията се четат от диска при първото щракване, а не при старта, за да тръгва панелът бързо.

## Програмите

| Група | Програми |
|---|---|
| Вход | `dtlogin`, `dtgreet`, `dtchooser` |
| Ядро на сесията | `dtsession`, `dtwm` (и `mwm`), `dthello`, `dtwelcome`, `dtscreen`, `dtlock`, `dtshutdown` |
| Панел | вграденият в `dtwm`, отделният `dtpanel` |
| Файлове и текст | `dtfile`, `dtfile_copy`, `dtpad`, `dtterm`, `dticon` |
| Настройки | `dtcontrol`, `dtstyle`, `dtcreate` |
| Система | `dttaskman`, `dtprintinfo`, `dtpdm` |
| Ежедневни | `dtcm`, `dtcalc` |
| За скриптове | `dtaction`, `dtexec`, `dttypes`, `dtdbcache`, `dtappgather`, `dtsearchpath`, `dtdspmsg`, `dterror`, `dtcm_insert`, `dtcm_delete`, `dtcm_lookup` |

Всяка е описана в [Програми](packages/apps.md).
