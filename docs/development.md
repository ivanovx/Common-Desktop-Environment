# Разработка и тестове

[← Към съдържанието](README.md)

## Една програма

```sh
swift build --package-path cde-swift --product dtcalc
swift test  --package-path cde-swift
swift test  --package-path cde-swift --filter DtCalcCoreTests
```

Кодът ползва X11 и PAM, затова се компилира само на Linux и FreeBSD. От Windows работи през WSL.

## Къде да сложа новия код

```mermaid
flowchart TD
    A{"Трябва ли прозорец<br/>или X11?"} -- не --> B{"За една програма ли е?"}
    B -- да --> C["…Core модулът<br/>на програмата"]
    B -- не --> D["Core"]
    A -- да --> E{"За една програма ли е?"}
    E -- да --> F["модулът на програмата"]
    E -- не --> G{"Обща контрола или<br/>обвивка на библиотека?"}
    G -- да --> H["Platform"]
    G -- не --> I["Kits"]
```

## Правила

Първите четири се проверяват от `cde-swift/Tests/ArchitectureTests/LayerTests.swift`:

1. **Зависимостите вървят надолу:** Apps и Tools → Kits → Platform → Core → CShim.
2. **Програма не ползва кода на друга програма.** Общото отива в Kits или по-надолу.
3. **Всеки `import` е деклариран** като зависимост в `Package.swift`.
4. **Един тип на файл**, с името на файла. Само вложените типове го делят.
5. **Всеки модул е на един ред в `Package.swift`**, защото тестът го чете ред по ред.
6. **X11 се ползва само от X нишката.** Бавната работа минава през `CDEWork` и се връща с `MainThreadMailbox`.
7. **Без глобални опашки на GCD и без `Task`** в програмите, които работят постоянно.
8. **Ново видимо състояние влиза в `Look` типовете.** Иначе частичното прерисуване не го забелязва и екранът остава стар.

Причините за последните три са в [Рисуване, събития и нишки](rendering.md). Целта е средата да работи добре и на слаб процесор с 512 MB памет.

## Нова програма

1. Направи `Sources/Apps/<име>/<Име>Core` за логиката и `Sources/Apps/<име>/<име>` за прозореца.
2. Добави двата модула, продукта и тестовия модул в `Package.swift`.
3. За програма с прозорец наследи `DesktopProgram` от [MotifDtSvc](packages/kits.md#motifdtsvc).
4. Добави я в списъците `desktopPrograms` или `binaries` в `Sources/Tools/dtbuild/cdeinstall/Contents.swift`, иначе няма да се инсталира.
5. При нужда добави действие `.dt`.
6. Пусни `swift test`, за да провериш и правилата за слоевете.

## Тестове

33 тестови модула с 719 теста. Нито един не изисква работеща графична среда.

| Област | Тестови модул | Тестове |
|---|---|---|
| Архитектура | `ArchitectureTests` | 5 |
| Core | `DtwmCoreTests` | 45 |
| | `DtSvcCoreTests` | 20 |
| | `CDEWorkTests` | 13 |
| | `CDEFreedesktopTests` | 5 |
| | `CDETextTests` | 6 |
| | `CDESystemPathsTests` | 4 |
| Platform | `MotifControlsTests` | 55 |
| | `PAMCoreTests` | 36 |
| | `CDEBusTests` | 3 |
| Kits | `DtPanelCoreTests` | 48 |
| | `DtSvcTests` | 8 |
| Вход и сесия | `DtLoginCoreTests` | 200 |
| | `DtGreetUITests` | 19 |
| | `DtLockTests` | 11 |
| | `DtSessionSwiftTests` | 21 |
| Програми | `DtFileCoreTests` | 32 |
| | `DtCalcCoreTests` | 21 |
| | `DtTermCoreTests` | 31 |
| | `DtPadCoreTests` | 16 |
| | `DtTaskCoreTests` | 15 |
| | `DtCreateCoreTests` | 15 |
| | `DtStyleCoreTests` | 12 |
| | `DtCmCoreTests` | 11 |
| | `DtPrintCoreTests` | 11 |
| | `DtScreenCoreTests` | 9 |
| | `DtToolsTests` | 9 |
| | `DtControlCoreTests` | 8 |
| | `DtHelloCoreTests` | 4 |
| | `DtPdmCoreTests` | 3 |
| | `DtWelcomeCoreTests` | 2 |
| Tools | `DtBuildCoreTests` | 18 |
| | `DtPerfCoreTests` | 3 |

Интерфейсът на средата е само на английски: надписи, съобщения и имена на дни и месеци. Други езици има само клавиатурата. `LanguageTests` спира надпис на кирилица в `Sources`.

Тестовете не покриват рисуването и поведението на живия екран. За тях има [отделни инструменти](packages/tools.md):

| Промяна в… | Провери с |
|---|---|
| `dtwm` | `ewmhcheck`, `wmstress 60 5`, `wmclose` |
| рисуването | `xshot` и сравнение на картините |
| нещо, което работи постоянно | `dtperf --compare` преди и след промяната |

За проба без да се сменя сесията пусни `dtwm` в `Xephyr` или `Xvfb`.
