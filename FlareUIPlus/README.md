# FlareUI Plus

Extras for [FlareUI](https://github.com/malkkav/FlareUI), kept in an addon of their own so FlareUI stays untouched.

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

## Mirror Bars on the Player frame

FlareUI offers Mirror Bars on the target and focus frames; this adds the same switch (and Mirror Portrait) to the
Player frame, at the end of its Edit Mode dialog. The choice is saved in FlareUI's own profile, so it stays with
or without this addon. It uses FlareUI's global table, not its public API: an update of FlareUI can break it.

- **Commands:** `/fup mirror on | off`

## Install

Copy the `FlareUIPlus` folder into `Interface/AddOns/`. It works with FlareUI or FlareUIDev loaded (optional
dependency); without either it still runs and is placed by command.

## Tests

`luajit tests/core.lua`, `tests/rangelogic.lua`, `tests/rangebar.lua` and `tests/manaonly.lua` stub the client API and drive
the modules with events. Mirror Bars is tested against FlareUI's real unit frames:
`tools/tests/unitframes-player-mirror.lua`, run from the root of FlareUI's repository.
`./build.sh` writes `dist/FlareUIPlus.zip` (the addon only).

## Status

The range bar works in game with a druid; other classes and the rest are only covered by the LuaJIT tests. Interface 16001, as FlareUI.
