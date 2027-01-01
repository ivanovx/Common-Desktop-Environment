// Порт на dtlogin/sysauth.c (общият вариант `generic` за Linux) и sysauth.h
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// ПОВЕДЕНИЕТО Е 1:1 С C КОДА, включително особеностите му:
//  - паролата се сравнява с обикновено == (не в постоянно време)
//  - няма забавяне при грешна парола; на всеки 3-ти неуспех се вика само Audit()
//  - не се проверяват изтичане на акаунта, възраст на паролата (PasswordAged
//    винаги връща FALSE) и /etc/nologin
//  - след успех: chdir(home), setgid(gid), seteuid(uid), после Audit() връща seteuid(0)
//  - ако паролата не е подадена (nil) и е грешна: VF_CHALLENGE, иначе VF_INVALID
// Единствените отклонения са там, където C сривава процеса: crypt() върху празна
// или невалидна сол връща NULL и strcmp(NULL, ...) е срив; тук това е "грешна парола".
//
// AIX (_AIX), Solaris (sun, solaris_authenticate), OpenBSD (getpwnam_shadow) и
// Sun Secure RPC клоновете не са портнати. getspnam() и crypt() се зареждат с
// dlsym, така че пакетът не зависи от <shadow.h>/<crypt.h> при компилация.

/// VF_* от sysauth.h
public enum LoginResult: Int32, Equatable {
    case ok = 1, invalid, home, maxUsers, passwdAged, badUID, badGID
    case badAID, badAFlag, noLogin, badHostname, challenge, message
}
