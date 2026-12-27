// Порт на dtlogin/choose.c
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Съдържа: регистър на индиректните клиенти и изборите от chooser
// (RememberIndirectClient, ForgetIndirectClient, IsIndirectClient, IndirectChoice,
// RegisterIndirectChoice), ProcessChooserSocket, FormatChooserArgument и
// сглобяването на командата от RunChooser. Самото execve() и systemEnv() са в
// session.c (още не е портнат): тук се връщат готови argv и среда.
//
// РАЗЛИКИ ОТ C (всички са умишлени):
//  1. ПОПРАВКА НА ГРЕШКА: в CDE RegisterIndirectChoice връща 0, ако клиентът
//     вече не е в списъка с избори, но този списък никога не се пълни. Затова
//     изборът на chooser никога не се записваше и IndirectChoice() винаги
//     връщаше NULL. Тук е поведението на оригиналния XDM: нов запис, ако няма
//     такъв за клиента, иначе обновяване.
//     (Изборът важи 15 секунди и идва от процес на същия хост по TCP;
//     хост, който може да се свърже с chooser порта, може да подмени избора.)
//  2. ProcessChooserSocket чака клиента най-много 5 секунди (poll) вместо
//     да блокира главния цикъл безкрайно при връзка, която не праща нищо.
//  3. Няма буфер от 1024 байта за отговора на chooser: четем най-много 1024
//     със същата граница, но без препълване при ARRAY8.

/// FormatBytes: малки шестнадесетични цифри.
public func hexString(_ bytes: [UInt8]) -> String {
    let digits = Array("0123456789abcdef")
    var out = ""
    out.reserveCapacity(bytes.count * 2)
    for b in bytes {
        out.append(digits[Int(b >> 4)])
        out.append(digits[Int(b & 0xF)])
    }
    return out
}
