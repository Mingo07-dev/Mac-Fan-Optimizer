# AGENTS.md

Fan control app for Apple Silicon Macs (SwiftPM, no Xcode project). UI and docs are in Italian.

## Commands
- Test: `swift test --scratch-path .build-test`
- Build and install the app: `Scripts/build-app.sh [--install]`
- SMC CLI: `swift run smcdump fans|temps|keys|watch|set <pct> [s]|release`

## Rules
- Fan writes go only through the root helper (`fanhelper`); reads need no root.
- If you change the helper wire protocol, bump `HelperConstants.version` so the app offers to reinstall the helper.
- Never leave fans forced: every write path must have a release (the helper also releases on disconnect or after 15 s idle).
- `sudo` needs a password: install the helper via the app's admin prompt or `osascript … with administrator privileges`,
  after copying the files out of `~/Documents` (TCC blocks running them from there).
- Keep `FanCore` free of UI code; put logic there with tests.

## Docs
- `README.md`: user overview.
- `docs/TECNICO.md`: SMC keys, sensors, helper, controller.
- `docs/BENCHMARK.md`: load test results.
- Plans live in `.agents/plans/`; open issues in `.agents/TODO.md`.
