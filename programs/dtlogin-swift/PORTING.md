# План за портване на dtlogin към Swift

Само Linux и BSD. Solaris, AIX и HP-UX се махат.

## Файлове, които се изхвърлят изцяло
solaris.c, solaris.h, vgsiaform.c (SIA е Tru64/HP-UX), bootxutil/, config/0015.sun.env.src,
config/Xresources.ow.src, config/Xsession.ow*.src, config/*.ive, config/rc.bootx.src

## Готово
- daemon.c  -> Daemon.swift
- qualify.c -> Qualify.swift
- policy.c  -> Policy.swift (с тестове)
- netaddr.c -> NetAddress.swift (+IPv6, без DECnet/Chaos)
- genauth.c -> AuthData.swift (не 1:1: /dev/urandom вместо слабия генератор)
- mitauth.c -> MitAuth.swift
- file.c (само разборът на Xservers) -> XserversParser.swift
- dpylist.c -> Display.swift (+ споделена памет за езика)
- protodpy.c -> ProtoDisplay.swift
- fontpath.c -> FontPath.swift (Xlib частта е зад протокол FontPathServer)
- sysauth.c (generic/Linux) -> SystemAuth.swift: shadow + crypt, поведение 1:1
  (getspnam/crypt през dlsym, без зависимост от <shadow.h>/<crypt.h>)
- pam_svc.c + PAM клона на sysauth.c -> PamService.swift (1:1, зад протоколи; НЕ се ползва
  от твоята Linux сборка, там няма -DPAM; липсва само връзката към libpam)
- verify.c -> Verify.swift (1:1, включително lastsession с '\n')
- auth.c -> XauthFile.swift, Authorization.swift, UserAuthorization.swift
  (xdmauth.c НЕ е портнат: DES/XDM-AUTHORIZATION-1 е счупен и е махнат)
- access.c -> AccessControl.swift; choose.c -> Chooser.swift (регистър, chooser сокет, команда за RunChooser)
- socket.c, xdmcp.c -> XdmcpSockets.swift, XdmcpService.swift, XdmcpWire.swift (протоколът без libXdmcp)
- reset.c, server.c -> XServer.swift (+ Timeout.swift, XConnection.swift: Xlib е зад протоколи)
- resource.c -> ResourceDatabase.swift (Xrm на чист Swift), Resources.swift
- error.c -> Logger.swift (+ MessageFormat в Messages.swift)
- util.c -> ProcessEnvironment.swift, ChildProcess.swift, Language.swift, Messages.swift
  (SetHourGlassCursor е Motif: отива при GUI частта; SetDefaultLanguage е AIX: махнат)

## В процес
- dm.c -> wip/DisplayManager.swift.txt (чернова, без тестове; виж wip/README.md)

## Следва (по ред)
1. истински XConnection над libxcb или libX11
2. довършване на dm.c, после session.c (с тестове и ревю, работи като root)
3. dtgreet/dtchooser/vg*.c (Motif интерфейс): последно, и през C interop

## Как се проверява това, което вече е написано
Нищо от Swift кода не е компилирано (в средата, където е писан, няма Swift).
1. `swift build` и `swift test` на Linux (препоръчително в контейнер или VM:
   тестовете за сървъра правят fork() и пращат SIGUSR1).
2. Първо оправи грешките от компилатора, после провалените тестове.
3. Сравни Xrm предимството (ResourceDatabase) с реалния libX11 върху вашия Xconfig.
4. Едва след това продължи към auth/session: те работят като root.
