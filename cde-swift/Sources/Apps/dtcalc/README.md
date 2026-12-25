# dtcalc-swift

The calculator of the desktop. It replaces `cde/programs/dtcalc`.

```sh
swift build
swift test
.build/debug/dtcalc -m financial -a 4
```

`DtCalcCore` knows no X11:

- `BigNumber`: numbers with 72 digits (limbs of base 10^9, so 0.1 is
  exact), and the functions of the old MP package: roots, powers, e^x, ln,
  log, the trigonometric and hyperbolic functions and their inverses, x!.
- `CalcFormat`: the display in bases 2, 8, 10 and 16, as FIX, ENG or SCI,
  with 0-9 digits after the point; and reading numbers back.
- `CalcEngine`: the keys. Every key is the character that types it, as in
  `.dtcalcrc` functions (`\s` is Ctrl+S). Arithmetic goes from left to
  right; parentheses are collected and computed when they close.
- `CalcDefinitions`: `.dtcalcrc` (constants, functions, registers).
- `CalcOptions`, `CalcSession`: the command line, resources and sessions.

`dtcalc` is the window: menus, option menus for mode, base, notation and
angle unit, the display and the keys, the register windows, and the dialogs
for constants, functions and ASCII conversion.

## Different from C

| C | here |
|---|---|
| MP numbers of base 10000, converted to double for every display | 72 digits; a double is used only to see whether the number fits |
| `2 + 30 sin =` forgot the `2 +` | the operator before a function stays |
| `=` inside open parentheses was typed into the expression | it closes them and computes |
| a session kept the registers as they were shown (2 digits) | every digit is kept |
| the rate (i%/YR) by Newton steps, which could fail | by halving an interval that holds the one root |
| Ctrl+C and Ctrl+V are Cos and Pmt | copy and paste are Ctrl+Shift+C and Ctrl+Shift+V |
| Help opened the help volume | an About message |
