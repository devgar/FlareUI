# FlareUI Plus

Extras for [FlareUI](https://github.com/malkkav/FlareUI), kept in an addon of their own so FlareUI stays untouched.

## Target portrait

A frame with only the target's portrait, and, for rogues and druids in cat form, the combo points round it.
No health bar. Round or square, any size, anywhere. Shown while you have a target.

- **Place it** in FlareUI's Edit Mode (one position per layout). Without FlareUI: `/fup portrait pos X Y`.
- **Edit Mode rows:** Size, Shape, Combo Points, Flip Portrait.
- **Commands:** `/fup portrait on | off | size N | shape round|square | combo on|off | flip on|off | pos X Y | preview`

Not done yet: fading with FlareUI's groups (FlareUI has no public API for it), clicking the portrait to
target, other combo-like resources.

## Install

Copy the `FlareUIPlus` folder into `Interface/AddOns/`. It works with FlareUI or FlareUIDev loaded (optional
dependency); without either it still runs and is placed by command.

## Tests

`luajit tests/targetportrait.lua` stubs the client API and drives the module with events.
`./build.sh` writes `dist/FlareUIPlus.zip` (the addon only).

## Status

Untested in game. Interface 16001, as FlareUI.
