# Mac Fan Optimizer — plan

Status: **done** (2026-12-14). Version 0.1.0 installed in /Applications, helper installed, Auto verified under AI load.

Target: MacBookPro18,4 (M1 Max), macOS 27, Swift 6.4, no Xcode project (SwiftPM + bundle script).

## Architecture (as built)
- `FanCore` (library, testable): SMC access via IOKit `AppleSMC`, sensor catalog and grouping,
  fan curves, presets, auto controller (pure logic), helper wire protocol and client.
- `fanhelper` (root LaunchDaemon `com.mingo.macfanoptimizer.helper`): Unix socket
  `/var/run/com.mingo.macfanoptimizer.sock`, accepts only root and the console user (`getpeereid`), writes
  `F<n>Md` and `F<n>Tg` (there is no `Ftst` on this machine). Releases fans to macOS on disconnect, after 15 s idle, and on SIGTERM.
- `MacFanOptimizer` (SwiftUI app): `MenuBarExtra` (slider, Default/Auto/Manual/preset, grouped
  temps) + main window (full sensor list, per-fan control with "same for all" checkbox,
  curve editor chart, custom presets, Auto settings and history). Helper installed once via admin prompt.
- `smcdump` (dev CLI): dump keys/temps/fans, watch, force/release fans; used for the benchmark.

## Modes
- Default: release control to macOS (`F<n>Md=0`).
- Manual: fixed % for all fans together or per fan.
- Auto: PI controller on the hottest chip group's average, target 65 °C, ignores noise.
- Preset: user curve temp→% applied to the chosen sensor source.

## Steps
1. [x] SMC read + key dump; identify sensors and fan keys on this machine.
2. [x] Helper + install script; verify writes and release work.
3. [x] App UI (menu bar + window).
4. [x] Curves, presets, auto mode; 13 unit tests.
5. [x] Load test with the running AI workload (docs/BENCHMARK.md); Auto verified at full fans.
6. [x] Logo (Scripts/make-icon.swift).
7. [x] Docs: README, docs/TECNICO.md, docs/BENCHMARK.md, CHANGELOG.md, AGENTS.md.

Follow-ups: `.agents/TODO.md`.
