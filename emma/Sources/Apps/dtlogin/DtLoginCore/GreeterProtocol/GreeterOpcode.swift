// Порт на dtlogin/vgproto.h: съобщенията между dtlogin и dtgreet.
// Оригинал: (c) 1987-1989 Hewlett-Packard, LGPL-2.0-or-later (производно произведение).
//
// Форматът е двоично същият като C структурите (редът на байтовете и
// подравняването са на машината), така че C и Swift страните са взаимозаменяеми:
//   заглавие   : u8 код, u8 резерв, u16 обща дължина
//   Message    : u16 каталожен номер, u16 отместване на текста
//   Challenge  : i32 echo, u16 номер, u16 отместване на текста, u16 отместване
//                на името, 2 байта подравняване
//   отговорите : u16 отместване (само Challenge и Lang)
// SIA (REQUEST_OP_FORM), CHPASS и DEBUG не се ползват.
//
// Дължините и отместванията идват от другия процес и се проверяват.

public enum GreeterOpcode: UInt8 {
    case exit = 2, message = 3, challenge = 5, language = 6, hostname = 7
    case expiredPassword = 8, clear = 9
}
