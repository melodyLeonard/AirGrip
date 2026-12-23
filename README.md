<img src="Artwork/AppIcon.png" width="104" alt="">

# AirGrip

Move windows, scroll pages, pan a Figma canvas and navigate 3D scenes with a webcam on macOS. Try the gestures in the practice scene before giving AirGrip control of your desktop.

## Start with AirGrip Steady

Use macOS 14 or later, Xcode and a built-in or external camera. Steady includes the zoom dial, tight-fist grab and smoothing for brief tracking gaps.

1. Open [AirGrip Steady](Steady/AirGrip%20Steady.xcodeproj) in Xcode and run the app. Run only one AirGrip build at a time.
2. Select your camera, allow Camera access and choose **Natural**. Keep your wrist and fingertips visible. Try moving the practice object first.
3. For desktop control, grant Accessibility access in **System Settings → Privacy & Security**. Focus the target window and use the hand menu or **Control–Option–Command–G** to toggle control.
4. Press **Esc** to pause. Turn control off to stop capture.

## Natural gestures

| Action | Hand movement |
| --- | --- |
| Grab and move | Pinch thumb and index, gather your fingertips and sweep in any direction. Separate thumb and index to release. |
| Fist grab | Show a spread palm, close your fist and move. Open to release. Steady also recognizes a tight fist directly when **Grab with a tightly closed fist** is on. |
| Fine placement | Hold the pinch steady for half a second, then move slowly. Slow down before releasing. |
| Throw or coast | Sweep quickly and release while moving. A window travels to an edge or corner. A canvas or scroll can coast. Disable this with **Fling windows and coast on swipes**. |
| Index scroll | Point with your index finger and curl the others. Stroke up to reveal lower content or down to go back. Stop pointing to release. |
| Flat-hand scroll | Hold your fingers together and move vertically. Spread your fingers to stop. |
| Figma palm pan | With fingers together, sweep sideways. Return quickly to repeat. Pause for about 1.4 seconds before reversing. |
| Zoom dial | In Steady, touch thumb to index and extend the other three fingers in an OK sign. Raise the hand to zoom in or lower it to zoom out. Open or fold the fingers to stop. |
| Two-hand zoom | Pinch thumb and index on both hands. Move the hands apart to zoom in or together to zoom out. Release either pinch to finish. |
| One-hand fan zoom | Hold gathered fingertips still for about 0.7 seconds until **Zoom ready**, then fan out to zoom in. Start spread and gather to zoom out. Keep your wrist still. With the dial enabled, turn on **Keep the older one-hand zoom too**. |

On a browser page, keep the pointer over the content. A quick return resets your hand for another stroke. Use a clear opposite flick to reverse direction. In Figma, hold both pinches still for about half a second before reversing a two-hand zoom, or release and pinch again.

## Profiles and Classic mode

| Input | Windows | Figma | Blender | 3D Option |
| --- | --- | --- | --- | --- |
| Grab | Move focused window | Pan canvas | Orbit | Orbit |
| Scroll | Scroll page | Scroll canvas | Pan | Pan |
| Zoom | Zoom in or out | Zoom in or out | Wheel zoom | Wheel zoom |

**Windows + automatic Figma** recognizes Figma from the focused window. If the browser hides its tab details, choose **Figma • Always pan**. Switch back when you leave the canvas.

In **Classic**, show an open palm until **Ready** before each gesture. Move a closed fist to grab or move an index-and-middle-finger V to scroll. For zoom, curl the other three fingers, hold thumb and index close together and widen the gap to zoom in. Start wide and narrow the gap to zoom out. Open your palm to release and reset.

## Builds and checks

Run these commands from the repository root for the original build.

```sh
./build.sh
open AirGrip.app
./test.sh
```

Use **Play demo** for a camera-free walkthrough. The [Steady checks](Steady/README.md) cover the dial and recorded gestures. The [practice and replay guide](docs/practice.md) covers camera setup, optional recording, tuning and the Motion builds. Recordings and local test results stay outside the repository.
