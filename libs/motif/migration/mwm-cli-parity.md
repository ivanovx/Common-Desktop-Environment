# MWM Swift command-line parity

## Implemented behavior

`WMCommandLineOptions.parse` in `Sources/DtwmCore/WMCommandLineOptions.swift`
handles Xt's standard MWM options and their short aliases. Unambiguous leading
abbreviations resolve to the same option. Ambiguous and unknown arguments are
left alone, matching Xt's behavior of leaving unparsed arguments in `argv` and
the C MWM `ProcessCommandLine` loop, which only consumes `-multiscreen` and
`-screens`.

Values from Xt options are appended to the command-line resource layer, after
app-defaults, `.Xdefaults`, the screen database, `RESOURCE_MANAGER`, and
`XENVIRONMENT`. `-name` scopes the generated entries to that instance name.
`-synchronous` and `+synchronous` also control `XSynchronize`; `-xnllanguage`
sets the process locale before resource lookup and chooses locale app-defaults.
`-display` opens the requested display before screen selection. `-screens`
keeps C MWM's ordered screen-name behavior; `--screens` remains a Swift-only
numeric selection extension.

`-help` and `-version` exit before Xlib initialization. Version output remains
`Motif mwm 2.3.4 Release.`. Fatal startup errors return status 1 and are
prefixed by the invoked executable name.

## Test fixtures and coverage

`Tests/DtwmCoreTests/WMCommandLineOptionsTests.swift` uses the real
`clients/mwm/system.mwmrc` and `clients/mwm/Mwm.ad`, plus local user `.mwmrc`
and `RESOURCE_MANAGER` fixtures. Tests cover option aliases/abbreviations,
resource values and precedence, menu parse tree/action selection, typed focus
policy conversion, and malformed command-line arguments. Existing tests cover
Xrm matching against `XrmGetResource`, frame geometry, resize rules, and window
lifecycle transitions.

The runtime root/client X property and focus/stacking checks still require an
X server and a paired C-vs-Swift launch harness. They are not represented as
offline differential tests here; run them under a dedicated Xephyr/Xvfb
display before claiming complete runtime parity.
