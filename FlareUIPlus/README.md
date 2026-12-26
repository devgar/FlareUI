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

## Range bar

A bar under FlareUI's target frame (`FlareUI_UnitFramesAPI:GetFrame("target")`) showing how far a hostile
target is, from 0 to 50 yards. Without FlareUI's unit frames it sits where you drag it (`/frz unlock`).

- The game only answers "within this range or not", for your spells, two of Forever's items (8 and 10 yd) and,
  out of a fight, the duel (~9.9) and follow (~28) distances. The bar shows the stretch between two of those
  (a light band) with a pointer in its middle, and the stretch as text: never a guessed number of yards.
- Sections for the first zone: orange too close (its minimum range), green safe, amber warning, red out of range.
  Warning: within reach but not provably within reach minus the margin, measured with the nearest check at or
  below that (`/frz debug` says which). A target moving away fast enough to leave within 1.5 s warns early (`+`).
  A new state shows once it has lasted 0.25 s. Entering warning flashes the bar (and plays a sound with `/frz sound on`).
- Zones are saved per class: `{ spell = ID or name | yards = N, warn = margin }`. Presets PvE and PvP per class.
- **Commands:** `/frz preset <name>`, `/frz presets`, `/frz save <name>`, `/frz add <spell or N yd> [margin]`,
  `/frz remove <zone>`, `/frz margin <zone> <yards>`, `/frz zones`, `/frz lock|unlock`, `/frz anchor target|free`,
  `/frz gap N`, `/frz lead <seconds>`, `/frz sound|flash on|off`, `/frz on|off`, `/frz debug`.
- It measures ten times a second only while a hostile, living target is selected.

## Mana only

In Bear and Cat Form, FlareUI's Power Bar (rage, energy) hides while its Druid Mana bar shows, so only the mana
is up. The Power Bar returns in caster form; both show in Edit Mode. Needs both bars on in FlareUI's resource bars.

- **Commands:** `/fup mana on | off`

## Install

Copy the `FlareUIPlus` folder into `Interface/AddOns/`. It works with FlareUI or FlareUIDev loaded (optional
dependency); without either it still runs and is placed by command.

## Tests

`luajit tests/targetportrait.lua`, `tests/rangelogic.lua`, `tests/rangebar.lua` and `tests/manaonly.lua` stub the client API and drive
the modules with events.
`./build.sh` writes `dist/FlareUIPlus.zip` (the addon only).

## Status

Untested in game (the range bar too: only the LuaJIT tests). Interface 16001, as FlareUI.
