# CDEMessaging

The desktop's message bus is the D-Bus session bus. ToolTalk is gone.

`CDEBus` (over libdbus-1, the `CDBus` shim) carries the operations of the
action database (`TYPE TT_MSG` actions keep their syntax):

| CDE                     | D-Bus                                                        |
|-------------------------|--------------------------------------------------------------|
| request for operation OP | method `org.cde.Handler.OP` on `/org/cde/Handler`, destination `org.cde.Handler.OP` |
| notice OP               | signal `org.cde.Notice.OP` on `/org/cde/Notice`             |
| arguments               | `(s a(siay))`: file, then (vtype, mode, value) each           |
| reply                   | `a(siay)`: the arguments, outputs filled in                   |
| failed / canceled       | errors `org.cde.Error.Failed` / `org.cde.Error.Canceled`      |

A program handles OP by owning `org.cde.Handler.OP`; one that is not running
is started by D-Bus activation from `share/dbus-1/services/org.cde.Handler.OP.service`
(dtdbcache for `DtDtsCache`). dtsession handles `Display_Lock`,
`XSession_Exit`, `Resources_Reload`, `Save_Session` and also
`org.freedesktop.ScreenSaver.Lock`, and starts a session bus when the
session has none.
