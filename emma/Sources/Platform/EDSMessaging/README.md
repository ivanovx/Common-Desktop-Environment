# EDSMessaging

The desktop's message bus is the D-Bus session bus. ToolTalk is gone.

`EDSBus` (over libdbus-1, the `CDBus` shim) carries the operations of the
action database (`TYPE TT_MSG` actions keep their syntax):

| EDS                     | D-Bus                                                        |
|-------------------------|--------------------------------------------------------------|
| request for operation OP | method `org.eds.Handler.OP` on `/org/eds/Handler`, destination `org.eds.Handler.OP` |
| notice OP               | signal `org.eds.Notice.OP` on `/org/eds/Notice`             |
| arguments               | `(s a(siay))`: file, then (vtype, mode, value) each           |
| reply                   | `a(siay)`: the arguments, outputs filled in                   |
| failed / canceled       | errors `org.eds.Error.Failed` / `org.eds.Error.Canceled`      |

A program handles OP by owning `org.eds.Handler.OP`; one that is not running
is started by D-Bus activation from `share/dbus-1/services/org.eds.Handler.OP.service`
(dtdbcache for `DtDtsCache`). dtsession handles `Display_Lock`,
`XSession_Exit`, `Resources_Reload`, `Save_Session` and also
`org.freedesktop.ScreenSaver.Lock`, and starts a session bus when the
session has none.
