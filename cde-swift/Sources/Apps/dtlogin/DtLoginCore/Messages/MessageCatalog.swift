// Замества ReadCatalog() и localHostname() от dtlogin/util.c
//
// ReadCatalog() чете каталози (catopen/catgets) и пренасочва NLSPATH към
// директории, зададени при компилация (CDE_INSTALLATION_TOP, CDE_DATA_TOP).
// За Swift е по-чист интерфейс. Истинската реализация (C shim към nl_types.h
// или собствени таблици) идва с vgmsg.h; дотогава се връщат текстовете по
// подразбиране, които всички извиквания в C вече подават.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public protocol MessageCatalog {
    func message(set: Int, number: Int, default defaultText: String) -> String
}
