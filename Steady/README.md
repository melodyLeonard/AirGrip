# AirGrip Steady

A test version of AirGrip. The files one folder up are unchanged; the copies of
Camera, Desktop, Controller, UI and Tests in this folder carry the differences.

| File | What it does |
| --- | --- |
| Steady.swift | Fills joints lost for up to 100 ms during a grip and calms tremor |
| Dial.swift | One-hand zoom: OK sign, raise to zoom in, lower to zoom out |
| DialHUD.swift | The small ring beside the pointer while zooming |
| Fist.swift | Lets a tightly closed fist grab like a pinch |

Open `AirGrip Steady.xcodeproj` and press Run. The app is built into
`~/Applications/AirGripSteady`.

Checks, each run from its own project:

- `DialCheck` tests the dial on made-up movements and saved recordings.
- `ReplayCheck` replays saved recordings: original / steady / steady + fist.
- `SteadyTests` runs the full test suite.

Results are saved in `~/Movies/AirGrip`. After adding a source file, rebuild the
projects with `mk.py`.

The hand icon in the menu bar turns the dial and the fist grab on or off, and can
save hand positions (no video) to `~/Movies/AirGrip/Live` for tuning.
