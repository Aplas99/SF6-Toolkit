# SF6Toolkit

A pure in-game **REFramework Lua** learning toolkit for **Street Fighter 6** Training Mode.

Its first module is a **Combo Timing Trainer** built around real-time 60Hz `gBattle` frame inspection — giving you rhythm-game style visual timing feedback and exact frame deltas (`-2f EARLY`, `ON BEAT (0f)`, `+3f LATE`) plus clear drop reasons so you know *why* a link, target combo, special cancel, or Drive Rush Cancel dropped.

## Features (v0.1 — Ken Classic Starter Pack)

- **Rhythm-Game Visual Timing Bar (`-10f` to `+10f`)**
  - Dynamic green window showing the real cancel or link window width (including SF6's **4-frame input buffer** highlighted in cyan-teal on links).
  - Live sweeping gold playhead cursor while executing a transition so you can internalize the beat visually.
  - Landed input pin with exact signed frame delta + **last-5 ghost markers** so you can spot early/late habits immediately.
- **Frame Delta Callout & Drop Diagnostics**
  - Exact callouts like `ON BEAT! (0f)`, `ON BEAT! (Buffered -2f)`, `HIT (+1f LATE)`, `-3f EARLY (DROPPED)`, `+4f LATE (DROPPED)`, `BLOCKED (TOO LATE)`, or `WRONG FOLLOW-UP`.
  - Compact Combo Trial–style step pills (`Done` / `Active` / `Dropped` / `Upcoming`) and per-step delta strip.
- **1-Click In-Game Move Calibration**
  - Because SF6 patches can shift internal `mActionId` values, click **Learn** next to any move in the REFramework menu, perform that move once in Training Mode, and SF6Toolkit captures and saves the exact ActionID permanently to `reframework/data/sf6_toolkit/moves_ken.json`.
- **Implemented Ken (Classic) Starter Combos**
  1. **BnB #1: `ST.MP > ST.HP XX H.DP`** — Chin Buster Target Combo into Heavy Shoryuken *(Target Combo + Special Cancel)*.
  2. **BnB #2: `CR.MK XX DRC , ST.MP > ST.HP XX H.DP`** — Low Poke Drive Rush Cancel BnB *(DRC + DR Link + Target Combo + Special Cancel)*.
- **Full Extensible Scaffolding**
  - Complete Ken Classic move catalog (`moves.lua`) using `ST.` / `CR.` ALL-CAPS shorthand, including normals, Target Combos, Shoryuken, Jinrai Kick + follow-ups, Tatsumaki, Dragonlash, Quick Dash, DRC, and Super Arts, plus commented combo templates in `combos.lua`.

## Quick Start in Street Fighter 6

1. **Launch Street Fighter 6** with REFramework installed (`reframework/autorun/sf6_toolkit.lua` is already wired up).
2. Enter **Training Mode** as **Ken (Classic)**.
3. Press **`Insert`** to open REFramework -> **Script Generated UI** -> **SF6Toolkit — Combo Timing Trainer**.
4. **First-time Calibration (takes ~15 seconds):**
   - Expand **Calibrate Moves (1-Click ActionID Binding)**.
   - Click **Learn** next to `ST.MP`, then press `ST.MP` in Training Mode. Repeat for `ST.HP` (do `ST.MP > ST.HP`), `H.DP`, and `CR.MK`. *(DRC is auto-detected automatically via Drive spend + Rush state, or you can bind it too.)*
   - Calibrated IDs are saved automatically to `reframework/data/sf6_toolkit/moves_ken.json` and persist across restarts.
5. Close the REFramework menu (`Insert`) and start practicing! The timing HUD sits cleanly at the top-center of your screen (adjustable via **HUD & Rhythm Bar Settings**).

## Project Architecture

```
SF6Toolkit/
├── src/sf6_toolkit/
│   ├── init.lua                    # Bootstrapper & REFramework hooks
│   ├── core/
│   │   ├── constants.lua           # SF6 ACT_ST, KeyFlag, transition & grade enums
│   │   ├── config.lua              # Persistent settings & per-character calibrated IDs
│   │   ├── json.lua                # Pure-Lua JSON encoder/decoder
│   │   └── game_bridge.lua         # Defensive gBattle / cPlayer / input reader
│   ├── combo/
│   │   ├── schema.lua              # Declarative move/step/combo constructors
│   │   ├── registry.lua            # Character & combo registry
│   │   ├── timing_math.lua         # Pure frame-window & delta math (links/cancels/DRC/supers)
│   │   └── tracker.lua             # 60Hz combo state machine, drop reasons & calibration
│   ├── ui/
│   │   ├── hud_overlay.lua         # On-screen rhythm bar, step pills & delta callout
│   │   └── control_panel.lua       # ImGui selector, 1-click calibrator & live telemetry
│   └── characters/
│       └── ken/
│           ├── init.lua            # Registers Ken Classic
│           ├── moves.lua           # Ken Classic move catalog
│           └── combos.lua          # Active combos + ready-to-enable route templates
└── tests/
    └── run_tests.lua               # Automated unit & 60Hz combo simulation test suite
```

## Adding More Ken Combos or New Characters

- **Add a Ken combo:** Open `src/sf6_toolkit/characters/ken/combos.lua` and uncomment or copy one of the `schema.combo({ ... })` blocks (e.g., Light Link, Jinrai Route, or SA3 Cancel).
- **Add a new character:** Copy `src/sf6_toolkit/characters/ken/` to `src/sf6_toolkit/characters/<name>/` and add `"sf6_toolkit.characters.<name>.init"` to `CHARACTER_MODULES` in `src/sf6_toolkit/init.lua`.
