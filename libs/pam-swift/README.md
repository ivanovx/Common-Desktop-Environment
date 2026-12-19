# pam-swift

PAM на Swift: заменя `libs/pam` (C библиотеката на CDE) и се ползва от
`dtlogin-swift`. Спазва интерфейса на Linux-PAM, затова работи със същите файлове
в `/etc/pam.d` и със същите модули (`pam_unix.so`, `pam_systemd.so`...) като
системната libpam. Системната `libpam.so` не се пипа и не се заменя.

## Два начина за ползване

**От Swift**: продуктът `PAMCore`, свързан статично.

```swift
import PAMCore

let pam = try PAMTransaction(service: "dtlogin", user: "niels")
pam.setConversation { messages in messages.map { _ in PAMResponse(text: askUser()) } }
guard pam.authenticate() == .success, pam.accountManagement() == .success else { return }
pam.setCredentials()
pam.openSession()
```

Програмата трябва да изнася символите си (`-Xlinker --export-dynamic`, виж
`programs/dtlogin-swift/Package.swift`). Системните модули са свързани с libpam и
викат `pam_get_item` и другите; те трябва да попаднат на нашите функции. Ако не
попадат, pam-swift отказва да зареди модула, вместо да му даде чужд
`pam_handle_t`.

**От C**: `libpam-swift.so` и заглавията в `include/pam-swift/security`. Останалите
C програми на CDE се свързват с нея при `./configure --with-pam-library=swift`
(след един `make install`). Без тази опция ползват системната libpam.

## Конфигурация

Търси се първо файл на услугата в `/etc/pam.d`, `/usr/etc/pam.d`,
`/usr/lib/pam.d` и `<CDE>/etc/pam.d`, после ред в `/etc/pam.conf` и
`<CDE>/lib/security/pam.conf`. Липсващ вид (auth, account...) се взима от `other`.

- Поддържат се `include`, `substack`, `@include`, `-` пред вида, скобите
  `[success=1 default=ignore]` и редовете, продължени с `\`.
- Файловете и модулите трябва да са на root и никой друг да не може да ги
  променя. Иначе услугата се отказва.
- `CDE_PAM_CONFIG` сочи друга папка или файл за проби. В setuid програма не важи.

## Модули

Файл от диска има предимство. Ако го няма, или редът е `swift:име`, се ползва
вграденият модул: `unix` (парола, срок и смяна по `/etc/shadow`), `nologin`,
`rootok`, `permit`, `deny`, `rhosts_auth` и `dial_auth`.

## Разлики

От Linux-PAM:

- Грешен ред в конфигурацията спира цялата услуга, а не само един стек. Причината
  е в системния журнал.
- `PAM_INCOMPLETE` не се подновява: прекъснат разговор започва отначало.
- Няма запис в подсистемата audit на ядрото.
- Съобщенията са само на английски.

От `libs/pam`:

- Модулът за DCE е махнат.
- Потребителите от NIS и NIS+ влизат, ако NSS ги вижда, но паролата им не се
  сменя оттук.

## Компилация и проверка

```sh
swift build
swift test
```

Тестовете компилират истински C модул и C програма със заглавията на пакета,
затова искат и C компилатор. Пробван е на Debian с glibc; на BSD и musl не е
пускан.
