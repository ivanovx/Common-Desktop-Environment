# dtwelcome

The welcome window: the logo, what the desktop is, tiles that open its main
programs, Swift, which it is written in, the copyright and the thanks to the
creators of CDE.

`dtsession` starts it at login (`/etc/xdg/autostart/dtwelcome.desktop`, with
`-login`). It shows at the first login only, unless "Show this window at every
login" is on; `~/.dt/welcome` remembers that. It is also in the Launch menu
and on the About page of the Control Panel.

`DtWelcomeCore` has the words, the topics and the state; `dtwelcome` has the
window. The Swift logo comes from swift.org; Swift and the Swift logo are
trademarks of Apple Inc.
