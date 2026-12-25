# dtwm

The window manager of the desktop, with the front panel built in.

## Panel applets

At the right end of the panel are applets, each on its own; the clock is
one of them. The left button acts, the wheel scrolls, and the right button
opens the applet's settings menu: its own options, then *Move left*,
*Move right*, *Remove from panel* and *Panel applets* (show or hide any of
them). The right button on an empty part of the panel opens *Panel
applets* too, to bring back a removed one.

| Applet | Left button | Settings |
|---|---|---|
| Keyboard | next language (the wheel too) | the languages, *Add language* (all XKB layouts and variants), *Remove language*, *Order*, *Switch languages with* (Alt+Shift, Ctrl+Shift, Win+Space, Caps Lock, ...) |
| Wi-Fi | network settings | Wi-Fi on/off, network name, signal strength |
| Bluetooth | Bluetooth devices | Bluetooth on/off |
| Sound | mute (the wheel changes the volume) | mute, volume, percentage, sound mixer |
| Battery | | percentage |
| Clock | the calendar (dtcm) | 24-hour clock, seconds, date, date format |

The settings are in `~/.dt/panel-applets`. The keyboard languages and switch
keys are set with `setxkbmap` and come back at the next login.

The state is read from `/sys` and `/proc` without starting programs: Wi-Fi
and Bluetooth every 10 seconds, the battery every 30. The keyboard follows
XKB events and needs no timer. The clock wakes once a minute, or every
second when it shows seconds. The volume is read every 30 seconds with
`pactl` (PulseAudio, PipeWire) or `amixer` (ALSA). Applets for hardware
the computer lacks are not shown.

Turning Wi-Fi and Bluetooth on and off uses `nmcli`, `bluetoothctl` or
`rfkill`. The settings programs used are the first installed of:
nm-connection-editor, nmtui or iwctl for the network; blueman-manager or
bluetoothctl for Bluetooth; pavucontrol or alsamixer for sound.

`CDE_SYSFS_ROOT=dir` reads a fake `/sys` and `/proc` under `dir`, to try
the applets on a machine without the hardware.
