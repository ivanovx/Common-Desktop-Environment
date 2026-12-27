// Порт на dtlogin/verify.c: Verify, setDt, userEnv, systemEnv, getGroups, groupMember
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// ПОВЕДЕНИЕТО Е 1:1. Verify() НЕ проверява паролата (това е Authenticate); само
// събира uid, групите, командата и средата на сесията.
//
// Особености, запазени от C:
//  - файлът lastsession се чете с fgets(), т.е. РЕДЪТ ВКЛЮЧВА завършващия '\n'.
//    access("/път\n", X_OK) пропада, така че запис с нов ред на края никога не се
//    ползва и се пада към altDtStart. Работи само файл БЕЗ завършващ нов ред.
//  - setDt() ползва фиксирано име на приложение "Dtlogin" (не "DisplayManager")
//  - userEnv() променя d.sessionType (dtlite -> NOTIFY_DTLITE, xdmMode -> NOTIFY_XDM)
//    СЛЕД като командата е вече избрана
//  - групите са тези от getgrent() по членство в gr_mem (не getgrouplist), първата е gid
// Махнати: BYPASSLOGIN, AthenaWidgets (crypt във Verify), __AFS, AUDIT, AIX и
// Solaris (login_defaults, OPENWINHOME).

/// NOTIFY_* от vgproto.h
public enum Notify {
    public static let ok = 0
    public static let abort = 1
    public static let restart = 2
    public static let abortDisplay = 3
    public static let noWindows = 4
    public static let langChange = 5
    public static let failsafe = 6
    public static let passwdExpired = 7
    public static let dtlite = 8
    public static let dt = 9
    public static let xdm = 10
    public static let badSecLevel = 11
    public static let lastDt = 12
    // Нови: бутонът Shutdown... на екрана за вход
    public static let shutdown = 13
    public static let reboot = 14
    public static let altDts = 20
}
