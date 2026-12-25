# dtlogin: от C към Swift

Без посочена папка файлът е в `Sources/DtLoginCore/`.

| C | Swift |
|---|---|
| `dtlogin_main.c`, `dm.c`, `file.c` | `DtLogin/main.swift`, `DisplayManager.swift`, `SignalPipe.swift`, `XserversParser.swift` |
| `session.c` | `SessionController.swift`, `SessionResources.swift`, `ProcessLauncher.swift` |
| `pam_svc.c`, `sysauth.c` | `LoginAuthenticator.swift`, `SystemAuth.swift`, библиотеката `cde-swift/Sources/Platform/CDEAuth` |
| `verify.c` | `Verify.swift` |
| `vgproto.h`, `vgcallback.c` | `GreeterProtocol.swift`, `GreeterChannel.swift` (демонът), `GreeterConversation.swift` (екранът) |
| `vgmain.c`, `vgutil.c`, `vglogo.c`, `vglang.c` | `Sources/DtGreetUI/` (нов екран, без Motif/Xt) |
| `chooser.c`, `dtchooser.c` | `DtGreetUI/ChooserApp.swift` |
| `choose.c` | `Chooser.swift` |
| `xdmcp.c`, `socket.c`, `netaddr.c` | `XdmcpService.swift`, `XdmcpWire.swift`, `XdmcpSockets.swift`, `NetAddress.swift` |
| `access.c`, `policy.c` | `AccessControl.swift`, `Policy.swift` |
| `auth.c`, `mitauth.c`, `genauth.c` | `Authorization.swift`, `UserAuthorization.swift`, `XauthFile.swift`, `MitAuth.swift`, `AuthData.swift` |
| `server.c`, `reset.c`, `fontpath.c` | `XServer.swift`, `Timeout.swift`, `FontPath.swift`, `DtLoginX11/XlibConnection.swift` |
| `dpylist.c`, `protodpy.c` | `Display.swift`, `ProtoDisplay.swift` |
| `resource.c`, `error.c`, `util.c`, `daemon.c`, `qualify.c` | `ResourceDatabase.swift`, `Resources.swift`, `Logger.swift`, `Messages.swift`, `ProcessEnvironment.swift`, `ChildProcess.swift`, `Language.swift`, `Daemon.swift`, `Qualify.swift` |
| няма | `BackgroundStore.swift`, `DtGreetUI/Background.swift` (тапетът), `DtGreetUI/Users.swift` (списъкът) |

## Не се пренася

| Какво | Защо |
|---|---|
| `solaris.c`, `vgsiaform.c`, `bootxutil/`, всичко за AIX и HP-UX | тези системи не се поддържат |
| `xdmauth.c` (XDM-AUTHORIZATION-1), SUN-DES-1, MIT-KERBEROS-5 | DES и secure RPC; остава MIT-MAGIC-COOKIE-1 |
| `BYPASSLOGIN`, AFS, BLS, AUDIT, DECnet | не са били включени в нашата компилация |
| getty върху конзолата | `GETTYPATH` не е дефиниран за Linux |
| utmp/wtmp в самия демон | както и преди, ги пише `sessreg` от `Xstartup` и `Xreset` |
