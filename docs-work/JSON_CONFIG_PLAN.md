# План: настройките на средата в JSON файлове

Състояние към 28.12.2026: само план, по кода няма промени.

Решено:

- всички настройки са в `.json` файлове, навсякъде, където форматът е наш: и за действията, типовете файлове, панела, палитрите и екрана за вход
- програмите четат само JSON; четците на `.dt`, `.fp`, `.dp`, `dtwmrc` и `~/.Xdefaults` се махат
- старите файлове на потребителите се превръщат веднъж, от отделен инструмент

## Къде ще стоят

| Ниво | Път |
|---|---|
| Потребител | `~/.dt/config/*.json` |
| Администратор | `/etc/dt/config/<LANG или C>/*.json` |
| Инсталация | `/usr/dt/config/<LANG или C>/*.json` |

По-горното ниво има предимство ключ по ключ, така че потребителят записва само разликите. Действията и типовете остават в папките `types`. Папката `~/.dt` запазва името си.

## Кое къде отива

| Сега | Става |
|---|---|
| `~/.dt/dtfile/desktop.json` | `config/desktop.json` |
| `~/.dt/panel-applets` | `config/panel.json` |
| `~/.mwmrc`, `sys.dtwmrc` | `config/dtwm.json` |
| `~/.Xdefaults`, `~/.Xresources`, `sys.resources`, `dtsession-swift.resources` | `config/resources.json` |
| `sys.session`, `sys.font` | `session.json`, `fonts.json` (системни) |
| `dt.settings`, `dt.resources`, `dtsession.db` | `settings.json`, `resources.json`, `clients.json` в `~/.dt/sessions/<сесия>/` |
| `~/.dtwm-swift/session*.json` | `windows*.json` в `~/.dt/sessions/` |
| `types/*.dt` (`ACTION`, `DATA_ATTRIBUTES`, `DATA_CRITERIA`) | `types/*.json` |
| `types/*.fp` (панелът) | `types/*.json` |
| `palettes/*.dp` | `palettes/*.json` |
| `app-defaults/Dt*` | `app-defaults/Dt*.json` |
| `~/.dtcalcrc` | `config/dtcalc.json` |
| `Xconfig`, `Xservers`, `Xaccess`, `Xresources`, `Xresources.d/*.session` | `login.json`, `greeter.json` (само системни) |
| `background.conf` (фонът на екрана за вход) | `background.json` |

Пример за `dtwm.json`:

```json
{
  "version": 1,
  "menus": {
    "DtRootMenu": [
      { "label": "Terminal", "action": "f.exec", "argument": "dtterm" }
    ]
  },
  "keys": {
    "DtKeyBindings": [
      { "key": "Alt<Key>Tab", "context": "root|icon|window", "action": "f.next_key" }
    ]
  }
}
```

Пример за `resources.json`; `when` е условие, което се подава на `xrdb`:

```json
{
  "version": 1,
  "sections": [
    { "resources": { "*multiClickTime": "500" } },
    { "when": "WIDTH > 1175", "resources": { "Dtfile*view": "large_icon" } }
  ]
}
```

## Етапи

Пътищата са спрямо `cde-swift/Sources/`. Всеки етап завършва с тестове и може да се пусне самостоятелно.

- [ ] **1. Общ модул `CDEConfiguration` в `Core`.** Пътища, сливане на нивата, атомарен запис, `version` и грешки с име на файла и ключ. Непознатите ключове се пазят при запис. При счупен JSON се ползват системните стойности, а файлът не се презаписва.
- [ ] **2. Инструмент `dtconvert`.** Превръща старите формати в JSON. Старите четци се местят в него и растат с всеки следващ етап; програмите нямат достъп до тях.
- [ ] **3. Работен плот и панел.** `Kits/DesktopModel/DesktopSettings.swift` и `Kits/DtPanelCore/Applets/AppletSettings.swift`. Най-малък риск, проверява модула на практика.
- [ ] **4. dtwm.** JSON вход към `Core/DtwmCore/Mwm/MwmConfiguration.swift`. Проверките на менюта и клавиши остават общи.
- [ ] **5. X resources.** `dtsession` чете `resources.json` и подава текст на `xrdb`, за да работят външните X програми. Условията (`#if WIDTH > 1175`) стават секции с поле `when`. `dtterm` и `dtwm` също спират да четат `~/.Xdefaults`.
- [ ] **6. Сесия.** `SessionDatabase.swift`, `SessionSettings/SessionSettings.swift` и `SessionPaths.swift` в `Apps/dtsession/DtSessionSwift/`.
- [ ] **7. Действия, типове файлове и панел.** `Core/CDECore/DtSvcCore/DatabaseReader`, `Kits/DtPanelCore/FpDatabase` и `FpLoader.swift` четат само JSON. Файловете в `cde/programs/types` се превръщат наведнъж с `dtconvert`. `dtcreate` и `dtprintinfo` записват JSON.
- [ ] **8. Програмите.** `app-defaults`, палитрите (`dtstyle`, `dtsession`) и `.dtcalcrc`.
- [ ] **9. Екран за вход.** `Apps/dtlogin/DtLoginCore`. Последен, защото грешка тук спира входа: първо се пробва във виртуална машина.
- [ ] **10. Инсталатор и почистване.** `cdeinstall` слага системните `.json` файлове за всеки език, старите `.src` шаблони отпадат, документацията се обновява.

## Превръщане на старите файлове

- `dtconvert` се пуска от `dtsession` при вход: превръща всеки стар файл, за който още няма нов. Така работи и когато етапите се пускат един по един. Може да се пусне и ръчно.
- Старият файл остава непроменен като резервно копие, но никоя програма не го чете.
- Каквото не може да се преведе, се записва в `~/.dt/errorlog`, без да се губи мълчаливо.
- `dtconvert` е единственото място, което разбира старите формати, и може да се махне в по-късна версия.

## Рискове

- **JSON няма коментари.** Обясненията в `sys.dtwmrc` трябва да минат в документацията.
- **`include` в `dtwmrc` и `#define`/`#include` в `.Xdefaults`** нямат пряк еквивалент. При прехвърляне `include` се разгръща, а макросите се докладват.
- **Едновременен запис.** `desktop.json` се пише от `dtfile` и `dtstyle`, `panel.json` от `dtwm` и `dtcontrol`. Преди запис файлът трябва да се препрочете под заключване.
- **Счупен `clients.json` или `resources.json`** не бива да пречи на входа: сесията тръгва със стандартните стойности.
- **Стари действия от други програми.** Чужди `.dt` файлове с действия няма да се виждат, докато не се превърнат с `dtconvert`.
- **`~/.Xdefaults`.** Промени в него след превръщането няма да важат в CDE; правят се в `resources.json`.
- **Скорост при вход.** Действията са десетки файлове и се четат от много програми. Времето и паметта да се измерят с `dtperf` преди и след етап 7, заради слабите машини.
- **Счупен `login.json`.** `dtlogin` тръгва с вградените стойности и записва грешката в дневника си.

## Какво не става JSON

- **Чужди формати**, които четат и други програми: PAM, `.desktop`, `mimeapps.list`, systemd и rc файловете, календарите `.ics`.
- **Скриптове:** `Xsession`, `Xsetup`, `Xstartup`, `Xreset`, `Xfailsafe`, `sessionetc`, `sessionexit`, `~/.dtprofile`.
- **Преводите** (`.msg`): те са текстове, не настройки.
- **X resources към външните програми:** настройката е в JSON, но на X сървъра се подава текст през `xrdb`.
