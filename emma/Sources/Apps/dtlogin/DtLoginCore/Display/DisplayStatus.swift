// Порт на dtlogin/dpylist.c и на struct display / enum-ите от dm.h
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Свързаният списък с глобален указател `displays` е клас DisplayList.
// Ръчното free() на десетките полета отпада: освобождава ги ARC.
// Остава само това, което има странични ефекти: unlink на authFile и
// munmap на езиковия буфер.
//
// ВАЖНО: езикът на дисплея е в споделена памет (MAP_SHARED|MAP_ANONYMOUS), както
// в C. Дъщерният процес, който показва екрана за вход, записва избрания език
// там, а родителят го чете след fork(). Обикновен String това не може.
// Не го заменяй с поле от структура.
// BYPASSLOGIN не е портнат (не е включен в сборката).

public enum DisplayStatus: Equatable { case running, notRunning, zombie, phoenix, suspended }
