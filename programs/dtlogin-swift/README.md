# dtlogin-swift

Постепенен порт на CDE `dtlogin` от C към Swift (само Linux и BSD).

- Състояние и план: `PORTING.md`
- Код: `Sources/DtLoginCore/`, тестове: `Tests/DtLoginCoreTests/`
- Изисква Swift 5.9+. Проверка: `swift build && swift test`
- ВАЖНО: кодът е писан без компилатор и още не е компилиран.
  Тестовете за сървъра правят fork() и пращат SIGUSR1: пускай ги в контейнер или VM.

## Лиценз
Оригиналният dtlogin е LGPL-2.0-or-later (MIT X Consortium / The Open Group / CDE).
Този порт е производно произведение и остава под LGPL-2.0-or-later.
Запазете авторските бележки от оригиналните файлове.

## Какво има
- `Sources/DtLoginCore/`, `Tests/DtLoginCoreTests/`: завършените и тествани (на хартия) модули
- `wip/`: недовършена работа (dm.c), извън пакета
- `PORTING.md`: пълен списък на портнатото и на остатъка
