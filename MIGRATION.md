# Да се направи

* Обновяване на икони
* Поздравителен екран
* Контролен панел
* Wifi, bluetoth, keyboard и т.н аплети в panel
* локални настройки за език, клавиатура, час, дата, валута

# Етап 1. Нов пакет libs/dtsvc-swift (замества нужното от DtSvc)

База с действия и типове: четене на .dt, ACTION, DATA_CRITERIA и DATA_ATTRIBUTES. Основата вече е в ActionRegistry.swift, но тя не разпознава типове файлове и не избира действие според аргументите.
Изпълнение: COMMAND, MAP и TT_MSG през tt-swift, прозорец за въвеждане на аргументи, терминал.

Общи услуги: пътища и среда, работни плотове, сесия, лог. Част от тях вече ги има в dtwm, dtpanel и dtsession и трябва само да се съберат.

# Етап 2. Малките програми върху него
* dtaction
* dtexec
* dtsearchpath 
* dtdbcache
* dtdspmsg
* Панелът още вика C dtaction, така че това маха реална зависимост.

# Етап 3. 
* dtstyle и dtscreen, с липсващите контроли в MotifControls.

# Етап 4. 
* dtcalc
* dtcreate и прегледът на помощ. 
* dtprintinfo
* dtpdm
* dtpdmd
* dtimsstart 
* dthello
* dtcm с iCalendar файлове и внос на старите календари. 
* После се махат csa и rpc.cmsd.

# Етап 5. Край на C билда: отпадат останалите библиотеки, include, m4 и tradcpp. Autotools се заменя със SwiftPM и кратък инсталационен скрипт.