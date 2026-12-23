# Practice, recording and tuning

Notes for working on the recognizer. For everyday use, see the [README](../README.md).

## Sweep distance and browser returns

Keep **Works with** on **Windows, web pages and Figma** in Settings. A recognized Figma tab uses the canvas controls. For long moves pinch and sweep quickly. For fine control hold the pinch steady for half a second, then move slowly. **Figma sweep distance** controls the fast end of the response. Long is the default. For precise placement, slow down briefly before opening your hand. A fast throw followed by opening the hand sends a window to the matching edge or corner within the current display’s visible work area. Figma glides farther in the direction of a fast throw. A hard scroll swipe can coast on release or a quick browser return. New actions, Esc and focus changes cancel momentum. Turn off **Fling windows and coast on swipes** in the hand menu to disable throws and shorten swipe travel.

On regular browser pages park the pointer over the content. Use a vertical index or flat-hand stroke, then move back promptly and repeat. Quick returns are ignored and update the hand position for the next stroke. Flick upward to move the page up and reveal lower content. Flick downward for the reverse. To switch direction use a clear opposite flick, or rest for about two seconds before a slow stroke. **Browser scroll distance** changes the travel of each stroke. The forced Figma profile overrides normal browser scrolling.

Replay the self-paced session offline with `swiftc Gesture.swift Natural.swift Express.swift Training/MotionBench.swift -o /tmp/airgrip-motion` followed by `/tmp/airgrip-motion /path/to/session.jsonl`. It runs the index case through the page controls and the remaining cases through the Figma recognizer. The median columns compare raw and scaled output of that recognizer on the same track. The figures describe commands sent to applications, not actual document distances.

A hand-only controller for macOS 14 or later. Open **AirGrip.app** and choose **Settings → Advanced → Watch a demo** for a ten-second walkthrough without camera access. The demo uses simulated hand joints. Starting the camera clears its results.

## Self-paced gesture test

Open **Settings → Advanced** with the camera stopped and choose **Gesture test**, or launch the closed app with `open AirGrip.app --args --transitions`. The practice test uses the selected camera, your widest display and the Natural recognizer. It leaves desktop control off.

Repeat each movement as often as you like. **Next** or Return accepts the case. **Retry** keeps the previous attempt and starts a fresh one. **Finish** saves the eighth case and stops the camera. Esc stops early. There is no countdown or automatic advancement. Accept a case even if the detector missed a gesture so the miss can be studied.

Each session writes hand landmarks, frame times, case and attempt numbers, recognition events and device details to a private `~/Library/Caches/AirGrip-*.jsonl` file. No video or audio is saved by this test. macOS can clear caches. Use the following commands from the project folder to replay each attempt separately at default gain.

```sh
work=$(mktemp -d)
swiftc Gesture.swift Natural.swift Express.swift Evaluate.swift -o "$work/evaluate"
"$work/evaluate" "/path/to/the/session.jsonl"
```

## Natural gestures

**Natural** is selected by default for live practice. Select **Classic** for the original gestures. The camera-free demo and guided diagnostic use Classic.

- **Pinch and sweep** by gathering the fingertips and moving your wrist and knuckles together. Horizontal, vertical and diagonal sweeps work. Separate thumb and index to release even while moving. The display mirrors your motion. In Windows mode this moves the focused window. Figma pans and the 3D profiles orbit.
- **Index scroll** by curling the other fingers and moving the tip of your index finger up or down. The page follows your finger. Your other hand can rest on the desk.
- **Flat palm pan** works in Figma. Keep your fingers together and sweep sideways, then return promptly to repeat. Pause for about 1.4 seconds to change flat-palm direction. You can also pinch to drag precisely.
- **Two-hand zoom** by pinching thumb and index on both hands. While holding the pinches, move your hands apart to zoom in or together to zoom out. Open either pinch to release. Returning while still pinched prepares another stroke in the same direction. For Figma, pause with both pinches steady for about half a second before moving both hands the other way. You can also open both hands and pinch again.
- **Grab** by showing a spread palm, closing your fist and moving it. Open to release. Keep your wrist in view. Hold your grip while moving, then open to release even if your hand stays in view.
- **Release** by opening the hand. Opening a moving grip does not trigger zoom. Stop pointing or spread your fingers to end a scroll. The panel briefly says **Released**.
- **One-hand zoom** requires a stationary hold for 0.7 seconds. Wait for the magnifying glass or **Zoom ready**. Hold gathered fingertips then fan out to zoom in. Hold a spread palm then gather to zoom out. Complete the change promptly and keep the new pose briefly. In Figma a gradual fan can send several small updates within one hold. Closing requires a settled endpoint. A brief uncertain finger reading pauses the hold for up to 100 ms. Keep the wrist still during the change.
- **Scroll** with fingers together and a flat palm. Move down to pull the page down or up to push it up. Spread your fingers to release. This gesture pans vertically in the 3D profiles.
- If movement cuts out, start a little higher and keep the sweep within the webcam frame. A short partial occlusion can be bridged with measured knuckle motion. A complete loss usually freezes movement until the grip returns. A fast stroke with partial evidence can keep the drag active for up to 410 ms, then releases. Natural mode was tuned from recorded examples. It does not automatically retrain on new clips.

## Classic gestures

1. Select the C922 or your built-in camera. Click **Start camera** and allow Camera access. Practice mode only changes the scene inside AirGrip.
2. Keep one hand facing the lens, with the wrist and fingertips visible. Show an open palm until **Ready** appears. Form a gesture, hold briefly, then move. Open your hand to let go and hold it open again before the next gesture.
3. Try these four actions. Each recognized action gets a checkmark. Reset clears the scene. Choose a different profile to practice a different mapping.

| Gesture | Windows | Figma | 3D · Blender | 3D · Option |
| --- | --- | --- | --- | --- |
| Close a fist and move | Move focused window | Pan | Orbit | Orbit |
| Spread thumb and index | Zoom in | Zoom in | Zoom in | Zoom in |
| Bring thumb and index together | Zoom out | Zoom out | Zoom out | Zoom out |
| Move a V formed by index and middle fingers | Scroll | Scroll | Pan | Pan |

For zoom, curl the other three fingers and keep your index visible. Start with a small gap to zoom in or a wide gap to zoom out. Hold that starting pose briefly. Zoom changes in steps. For more travel, open your palm, reposition, then grab again.

## Controlling other apps

Use **Control–Option–Command–G** anywhere or the hand in the menu bar to toggle control. A filled hand means on. If the shortcut is unavailable, the app hides its key hint and the menu still works. Turning off releases the current gesture and stops capture. **Esc** pauses control and keeps the camera in practice mode. The menu also offers **Stop camera** in practice. Sleep and quit stop the camera. Closing the panel while enabled leaves control on.

Allow AirGrip in System Settings → Privacy & Security → Accessibility and Camera. If macOS retains a stale entry after rebuilding, remove that AirGrip entry in Accessibility and add the current AirGrip.app. On a normal launch choose **Turn on**. Control stays on between gestures until paused, stopped or interrupted. Focus the target app and park the pointer over the canvas for scrolling or 3D navigation. Pause before switching profiles. AirGrip skips its own windows and System Settings.

Windows mode moves the front app’s focused movable window, including on external displays. Full-screen or fixed windows may refuse movement. Focus a background window first to select it. Windows zoom uses Command–equals and Command–minus. Figma zoom sends Command–scroll at the visible canvas center. The hand menu offers Fine, Standard, Fast and Keyboard steps under Figma zoom. Use Keyboard steps if Command–scroll changes browser zoom on your setup. Some apps and keyboard layouts use different bindings. In Windows mode AirGrip recognizes focused Figma editor tabs from the browser's Accessibility document URL or window title. Keep the middle of the canvas visible. Pinch and sweep sideways, vertically or diagonally. Release, return your hand and grab again to continue across a large file. A grab sends two-axis pixel scroll events inside the window, so the pointer can stay put. If the browser hides tab information, select **Figma • Always pan** from the hand menu. This manual profile applies to the focused window even after switching tabs, so switch back to **Windows + automatic Figma** when done. The last profile is remembered. Blender uses middle drag for orbit and Shift–middle drag for pan. Option mode uses Option–left drag and Option–middle drag. Both 3D profiles use wheel zoom. Check the target app's bindings before using a real project.

## Distance and stability

AirGrip measures movement relative to palm size. If tracking disappears, improve lighting and aim the camera so your hand occupies more of the frame. The recognizer needs at least 32 pixels of palm span. Reduce sensitivity if movement is too fast. A median filter, smoothing and a small movement threshold suppress noise. Losing the hand releases the gesture. Show an open palm again to resume.

Apple Vision processes camera frames locally. AirGrip saves the camera choice, without eye calibration. Video recording requires a separate recording session. During live control the C922 supplies mirrored X and Y positions. **MacBook camera grip assist** uses the built-in camera to confirm a recently matched grip during brief fingertip occlusions. After both views agree on a moving grip, the built-in camera can supply a short displacement along the existing direction for up to 115 ms if the primary loses the hand. It cannot start a drag or override a clear primary release. These views are not calibrated for depth. Practice and recording use the selected camera only.

## Develop

Run `./test.sh` for simulated recognition and display-boundary tests. Quit AirGrip before running `./build.sh` to rebuild and locally sign the app with the installed Swift toolchain. macOS may ask for permissions again after rebuilding. Simulations exercise the recognizer downstream of Vision. They cannot measure webcam accuracy or verify another app's shortcuts.

## Guided C922 practice and replay

From the AirGrip project folder, with the app closed, run `open AirGrip.app --args --coach` for a practice-only session on the LG. Raise one open palm when ready. Follow the large prompts. Keep the wrist near chest height and move a few centimeters to either side. Hold the thumb and index in the starting position for about a quarter second before changing their separation. Press Esc to stop the guided session. The camera also stops after the session finishes or times out.

Only guided mode writes a local diagnostic file in `~/Library/Caches/AirGrip-*.jsonl`. Each file contains timing, device names, recognized poses and joint coordinates for replay. It contains no camera images. Delete these files when no longer needed. Ordinary practice and desktop control do not log samples.

Build a local replay tool with `swiftc Gesture.swift Replay.swift -o /tmp/airgrip-replay`. Pass the path of a single log followed by optional pairs of quiet interval start and end times in seconds relative to the first guided frame. The reported travel is cumulative movement in unscaled desktop points. It measures motion during a hold, including any actual hand drift. It does not measure accuracy against a known physical target.

## Record natural gestures

Open **Settings → Advanced** with the camera off and choose **Record…**. **Record 60 seconds** starts two timed rounds on your widest display using the selected camera. Each cue lasts 2.5 seconds and advances even when no pose is recognized. Demonstrate your usual movements. The first round can be used for tuning and the second for checking the result. Escape stops capture early. Wait for the save confirmation before quitting.

Only this recording mode stores full-frame video. Each session creates a private folder under `~/Movies/AirGrip` containing a silent H.264 movie and `gestures.jsonl`. The log includes the intended cue, the current model’s prediction, video time, whether the frame was encoded, and detected hand joints. The cue is an instruction, not a guarantee of the action performed. The video shows everything visible to the webcam. AirGrip does not upload it or automatically delete it. Remove the session folder when no longer needed.

For a local report run `swiftc Gesture.swift Natural.swift Express.swift Evaluate.swift -o /tmp/ageval` and then `/tmp/ageval /path/to/gestures.jsonl 1`. Use 2 for the second round. The report uses the Natural recognizer and shows active gesture frames, horizontal and vertical output in points, total travel and zoom steps per cue. Ordinary practice and desktop control never read recordings.

## Replay a landscape video

The following local tools use Apple Vision and the same Natural gesture logic as the camera. They accept upright and upside-down landscape videos. The timestamp at the start of each line is the video time when AirGrip would emit the action. It excludes webcam, display and app delays. No desktop events are sent.

```sh
work=$(mktemp -d)
swiftc -O ExtractHands.swift -o "$work/extract"
swiftc -O Gesture.swift Natural.swift Express.swift CheckClip.swift -o "$work/check"
"$work/extract" "$HOME/Downloads/IMG_0017.MOV" > "$work/joints.jsonl"
"$work/check" "$work/joints.jsonl"
```

The temporary folder contains hand coordinates. The original clip stays unchanged. For a sweep the trace lists the first output and final relative displacement. Finger scrolling also reports total upward and downward travel. During a sweep, an unclear grip pauses movement. Continued loss ends it. To compare command steps at a simulated 60 Hz before optional flings, compile `swiftc -O Gesture.swift Natural.swift Express.swift Training/SmoothBench.swift -o "$work/smooth"` and run `"$work/smooth" "$work/joints.jsonl"`. The benchmark measures changes between successive command displacements, excluding application and display latency.

## Offline fitting and review

The tools in `Training` work from time-ordered hand landmarks. They need a finished self-paced session with all eight accepted cases. All commands below run without camera or Accessibility access.

```sh
work=$(mktemp -d)
session="/path/to/session.jsonl"
swiftc -O -whole-module-optimization Gesture.swift Natural.swift Express.swift Training/ReplayFit.swift -o "$work/fit"
swiftc -O Gesture.swift Natural.swift Express.swift Training/Review.swift -o "$work/review"
"$work/review" "$session" Training/Review.html "$work/replay.html"
nice -n 15 "$work/fit" "$session" 3600 "$work/candidate.json" 256 > "$work/run.log"
"$work/fit" "$session" 0 "$work/selected.json" 256 "$work/run.log" > "$work/selection.log"
```

Optional arguments after the log are prior hand tracks in the format produced by ExtractHands.swift. The second pass checks these for lost, delayed or extra command starts. To evaluate an existing profile, pass zero seconds, its JSON file and a trial count, omitting the log and tracks. The tools never install profiles. The app uses `MotionProfile.tuned` in Express.swift. The replay page compares that compiled profile with recorded live events.

The search mutates palm-relative distances and time thresholds. It fits on still, sweep, index, two-hand zoom and release cases. It holds switching cases back for a later regression check. Input variants include speed, distance, handedness, detection order, noise, missing joints and dropped frames. A clean replay with the untuned MotionProfile provides reference starts and travel. Prompts constrain the allowed gesture type on single-purpose cases. A command matches a reference of the same type within 230 ms and can be counted only once. This measures repeatability under perturbation. Exact gesture onset, intent, perceived delay and application behavior need separate observation. Any missed gestures in the reference may also be missed by fitting.

The replay HTML contains landmark data. Keep it local if you want those measurements to stay private. The report plots starts and zoom steps. It does not send input or reconstruct photographic footage.


## Checking fast switches

Run this benchmark with the accepted self-paced trace. The program replays prefixes ending in an actual gesture, joins wrist-aligned poses from a different gesture, and counts a matching start in the first 250 ms. Each target has up to four lead-in lengths at three speeds. Cases with multiple hands at the splice or a missing anchor wrist are excluded. Joins are artificial and reuse frames. They test recognition logic without measuring physical latency or inferring the user's intent.

```sh
swiftc -O Gesture.swift Natural.swift Express.swift Training/SwitchBench.swift -o "$work/switch-bench"
"$work/switch-bench" "$session"
```


## Release checks

```sh
swiftc Gesture.swift Natural.swift Express.swift Training/ReleaseBench.swift -o /tmp/airgrip-release
/tmp/airgrip-release "$session"
```

The benchmark takes active states from the saved hand tracks, inserts measured open palms at the tracked wrist positions and moves them for ten more frames. For a continuous action it checks for an immediate end. Zoom steps are discrete, so the check looks for any further zoom steps or other input. These simulations reuse hand positions and cannot establish real-world accuracy.

## Motion 5 replay

Extract each movie with the landscape tool above. Compile each check in the project directory. All benchmarks are offline. The camera and desktop event delivery are excluded.

```sh
for bench in ThrowBench PanBench SwipeBench LiveGapBench; do
  swiftc -O Gesture.swift Natural.swift Express.swift "Training/$bench.swift" -o "$work/$bench"
done
"$work/ThrowBench" "$work/throw"
"$work/PanBench" "$work/left"
"$work/PanBench" "$work/right"
"$work/SwipeBench" "$work/scroll" "$work/down" "$work/swipe"
"$work/LiveGapBench" "$work/dualpath" "$work/dualstats"
```

ThrowBench scores seven reviewed outbound intervals in IMG_0018. PanBench totals signed horizontal commands for window and Figma modes, excluding glide. SwipeBench counts flicks and slow browser commands in each direction before momentum. LiveGapBench uses the LG window update intervals and observed C922 rates to drive synthetic moving hands. The saved live test had no synchronized second-camera landmarks. Actual recovery counts appear in `defaults read local.airgrip.motion9 controlStatus` while control is enabled. The secondaryMoves counter counts movements measured from the backup view, bridged counts partial landmark recovery frames, and pausedFrames counts uncertain drag frames.

## Motion 6 drag replay

Run these from the AirGrip source directory. Use landmark JSON lines with time in seconds and 21 triples per hand (x, y, confidence). Name the two directional inputs `right` and `left` so the stress check scores direction correctly.

```sh
work=$(mktemp -d)
for test in DragBench DragStress; do
  swiftc -O Gesture.swift Natural.swift Express.swift "Training/$test.swift" -o "$work/$test"
  "$work/$test" "$data/right" "$data/left" "$data/stage0" "$data/stage7"
done
```

Set `data` to the directory with the extracted clips first. DragBench measures cumulative command travel before glide, starts, pauses and changes between simulated display steps. DragStress adds up to two pixels of noise per axis and blanks 3% of frames probabilistically over 30 deterministic seeds. Compare starts with the original clip, check reverse travel and inspect both resting clips. These checks do not measure browser rendering or end-to-end latency.


## Motion 7 zoom and pan

Two-hand canvas zoom starts after both hands move in opposite directions. Once moving, the recognizer follows smaller changes in separation. A quick return while both hands are pinched does not reverse the zoom. Open both hands to change direction. The one-hand hold still takes 0.7 seconds. The camera can remain on throughout. Releasing a moving grip has priority over zoom.

Run `swiftc -O Gesture.swift Natural.swift Express.swift Training/ZoomBench.swift -o "$work/zoom"`, then `"$work/zoom" "$data/zoom" "$data/out" "$data/right" "$data/left" "$data/stage0" "$data/stage7"` using the directories above. The zoom and out files are the extracted IMG_0021 and IMG_0022 landmarks. Bursts are groups of zoom commands with gaps of at most half a second. The other inputs check for unwanted zoom events. Only the two directional inputs are scored for sign.

The local controlStatus counters accumulate during the current process. The right, left and vertical totals count absolute command travel by axis for canvas pans, including glide. The gaps75ms counter includes intentional holds in the same pan. Zoom counters count emitted commands, not individual gestures or Figma zoom percentages.

## Motion 8 fingertip recovery

A missing fingertip during an established Figma pinch pauses commands for up to 110 ms while both wrists and middle knuckles stay visible. Knuckles update the anchor during the gap, so reacquiring a pinch does not replay hidden travel. Opening either hand visibly still stops the zoom. The ZoomBench stress runs also hide a randomly selected thumb or index tip on 16% of frames with two hands. The local status includes pairZoom and singleZoom recognition counts and zoomPausedFrames for uncertain fingertips. Keyboard rate limiting can reduce the number of commands sent.


## Motion 9 tuning

Use the Figma zoom menu to change sensitivity. Standard applies a gain fitted to the relative change in spacing of the hands, measured at the middle knuckles. A change from 20 cm to 30 cm gives approximately the same response as 40 cm to 60 cm. A wider spread from the same starting point sends more zoom. The camera does not need to know the actual distance in centimeters. The brief balance from a fast stroke is discarded on release, tracking loss or reversal. Opening a pinch while dragging still releases the window.

For a toss, focus a movable window with room to travel. Grab, accelerate through the sweep and open near its end. Toss requires the fling toggle. Full-screen and locked windows cannot be moved. A browser Figma canvas uses pan. The status includes windowGrabs, windowMoves, tosses and landed. The last counter measures reads within three points of the planned edge at glide completion.

Run `python3 Training/FitSpacing.py "$data"` on zoom and out landmark files. This fits directional scale factors from the first two thirds of each recording, with a 320 pixel target chosen for a typical stroke. The ZoomBench last-third counters cover the remaining portions. They share the original recordings and are not independent live tests. For noise tests compile Training/StrokeStress.swift with Gesture.swift, Natural.swift and Express.swift and run with the extracted down, scroll, swipe, throw, left, right, stage0, stage7, zoom and out paths. The score uses the filename to select the expected direction. Training/TossTarget.swift compiles separately as a movable 90-second test window. It logs only its own position and distances from the usable screen edges.

### Chrome gesture checks

The isolated browser test uses saved hand landmarks, a temporary Chrome profile and a loopback page. It exercises the native event delivery and Accessibility window movement paths. It cannot certify that Figma handled an event or that a camera supplied a usable hand pose.

Build with `bash Training/BuildBrowserCheck.sh /absolute/test/directory /absolute/path/to/motion37/Express.swift`. The second source gives the baseline recognizer. Both versions share the current desktop input code. Put the trusted local JSONL landmark files beside the test app, named `pinch32`, `zoom`, `out`, `left`, `right`, `scroll`, `down`, `swipe`, `grab29`, `grab30`, and `grab31`. The focused recheck also uses `stage0` through `stage7` and `phone4`.

Pause camera control first. In the test directory, run the tester with Accessibility enabled, collecting stdout in `runner.log`. Start `Training/BrowserTarget.py` from that directory with stdout redirected to `events`. Use absolute paths for the scripts. Keep the test window focused. Esc or moving focus stops input. The default comparison runs 14 excerpts per model. Pass `--recheck` to the app for the revised cases and mixed gestures. After completion create an empty `stop` file there to close the temporary browser. Run `Training/BrowserStats.py` there with Python 3 to compare actual page displacement with posted commands. Use a fresh directory for each run.

`Training/PanStartScan.swift` compiles with Gesture.swift, Natural.swift and Express.swift. Pass the saved right and left recordings as files named `right` and `left`. It measures pans from multiple start frames to catch direction errors hidden by continuous playback.

### Motion 46 camera and zoom regression checks

The C922 supplies movement. A second camera can confirm a gather or a pinch. Its coordinates never replace the primary hand position for zoom. Extended pinch recovery requires a secondary observation within 25 ms, recent primary contact, and compatible finger posture. A visible release still stops the gesture. If both cameras lose evidence, the tracker may pause and re-anchor.

Before installing another build, run the following from the source directory. Set `clips` to the directory with the extracted control landmarks and `fans` to the directory with the two one-hand files.

```bash
bash test.sh
bash Training/CheckCameraZoom.sh "$fans/pinch33" "$fans/pinch34" \
  "$clips/zoom" "$clips/out" \
  "$clips"/{left,right,grab29,grab30,grab31,scroll,down,swipe,throw}
```

The second command injects fingertip losses, a transient extra hand, reversed observation order and delayed secondary frames. It checks both signs and unwanted zoom on the control clips. File names select the control assertions. Run the ordinary clean replays as well. Keep the data local.

The foreground replay flag `--camera-load` runs both cameras while saved landmarks supply the input. A replay file can include optional `backup` landmarks and `skew` in seconds. The camera counts measure live processing load. Only normal control mode uses actual live hands for recognition. In normal mode, compare changes in `zoomTrace`, `holds`, `singleZoom`, `pairZoom` and `autoFigma` during the same session. Candidate holds can be incidental and are not labelled attempts. A nonzero delivery count measures posted wheel travel. Verify canvas response separately.
