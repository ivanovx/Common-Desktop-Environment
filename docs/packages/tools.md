# Tools: инсталатор и инструменти за проверка

[← Към съдържанието](../README.md)

11 модула в `cde-swift/Sources/Tools`: 8 програми и 3 библиотеки. Не са част от работещата среда.

```mermaid
flowchart BT
    CI[cdeinstall] --> BC[DtBuildCore]
    CPP[dtcpp] --> BC
    MRG[dtmerge] --> BC
    EW[ewmhcheck] --> WS[WMToolSupport]
    ST[wmstress] --> WS
    CL[wmclose] --> WS
    XS[xshot] --> WS
    PF[dtperf] --> PC[DtPerfCore]
```

## Компилиране и инсталиране

| Програма | Какво прави |
|---|---|
| `cdeinstall` | Компилира, подготвя дървото с файлове и го инсталира. Пуска се през `make.sh`. |
| `dtcpp` | Обработва шаблоните `.src` (замества `tradcpp`) |
| `dtmerge` | Слива преводите `.tmsg` с основните съобщения |

`DtBuildCore` съдържа общата логика: `Preprocessor`, `MessageMerge`, `MessageSource`, `InstallLayout`, `SwiftRuntime`, `ELFDynamic`. Описание стъпка по стъпка: [Компилиране и инсталиране](../build-and-install.md).

## Проверка на прозоречния мениджър

Всички говорят с работещ прозоречен мениджър през `$DISPLAY`.

| Програма | Какво прави |
|---|---|
| `ewmhcheck` | Проверява правилата ICCCM и EWMH |
| `wmstress [прозорци] [кръгове]` | Отваря, мести и затваря много прозорци |
| `wmclose [забавяне-ms]` | Проверява затварянето на прозорец |
| `xshot файл.png` | Снима екрана |

## dtperf

Мери паметта и процесорното време на средата в покой. Пуска собствен Xvfb, D-Bus, dtwm и програми с празна домашна папка, така че резултатът не зависи от настройките на потребителя.

```sh
dtperf --bin=/usr/dt/bin --seconds=10 --settle=5 --save=before.json
dtperf --bin=/usr/dt/bin --compare=before.json --tolerance=15
```

| Опция | Значение |
|---|---|
| `--bin` | Папката с програмите |
| `--seconds` | Колко да мери (10) |
| `--settle` | Колко да изчака преди това (5) |
| `--save` | Записва резултата |
| `--compare` | Сравнява със записан резултат |
| `--tolerance` | Допустимо влошаване (15%) |
| `--attach` | Мери вече работеща среда |

При влошаване над допустимото `dtperf` завършва с код 1.
