<img src="Artwork/AppIcon.png" width="96" alt="">

# AirGrip

**Move windows, scroll and zoom on your Mac with your hands.**

AirGrip watches your hand through the webcam. Pinch the air to pick up a window, point to scroll, make an OK sign to zoom. No gloves, no extra hardware, and nothing leaves your Mac.

![Every AirGrip gesture](docs/images/gestures.png)

## Set it up (about 5 minutes)

**You need:**
- A Mac with macOS 14 or later.
- A webcam. The built-in one works, an external one usually works better.
- [Xcode](https://apps.apple.com/app/xcode/id497799835), free from the App Store. Open it once after installing so it can finish setting up.

### Step 1: Install AirGrip

1. Press **Command (⌘) + Space**, type **Terminal**, and press **Return**.
2. Copy these lines, paste them into the window, and press **Return**:

   ```sh
   git clone https://github.com/melodyLeonard/AirGrip.git
   cd AirGrip
   ./install.sh
   ```

When you see **Done.**, AirGrip is in the Applications folder inside your home folder, and it opens by itself.

### Step 2: Let it control windows

Click **Turn on**. The first time, AirGrip shows what macOS still needs from you:

![AirGrip asking for permission](docs/images/permission.png)

1. Click **Open Settings** and open the page AirGrip names. Apple keeps renaming it:

   | Your macOS | Page in Privacy & Security |
   |---|---|
   | 14, 15 and 26 | Accessibility |
   | 27.0 to 27.2 | Device Control and Data Access |
   | 27.3 and later | System & App Protection Override |

2. If AirGrip is already in the list, switch it on. If not, click **Show in Finder** in AirGrip, then click **+** in Settings and drag AirGrip in.
3. On macOS 27.3 and later, choose **Override System Protections** and confirm. The warning is blunt because the permission is broad. AirGrip uses it to move windows and to send scrolls and zooms, and all of the code is here if you want to check.

The camera starts by itself. Click **Allow** when macOS asks about it.

### Step 3: Sit where it can see you

![Good and bad hand positions](docs/images/camera.png)

Keep your whole hand in the picture. A lamp in front of you helps more than a better camera, because a dim room makes a moving hand blurry.

Not sure yet? Click **Practice first**. It uses the camera, but nothing on your Mac moves.

## The gestures

Click the window you want to use first. AirGrip works on whatever is in front.

### Move a window

![Pinching and sweeping to move a window](docs/images/grab.gif)

Bring your fingertips together, sweep, then open your hand. Let go while you're still moving and the window flies to that edge of the screen.

For small moves, hold the pinch still for half a second first, then move slowly.

### Or grab it with a fist

![Closing a fist to move a window](docs/images/fist.gif)

Show an open hand, close it, and move. Open it to let go.

### Scroll

![Moving a pointing finger to scroll](docs/images/scroll.gif)

Put the pointer over the page. Point with your index finger, curl the others, and flick up to read on or down to go back. You don't have to be careful on the way back: a quick return doesn't scroll.

### Zoom

![Four steps of the zoom gesture](docs/images/zoom.png)

Touch your thumb to your index finger with the other three fingers up. Raise your hand to zoom in, lower it to zoom out. A small ring next to the pointer shows it's working.

### Big zoom

![Moving two pinched hands apart to zoom](docs/images/zoom-two-hands.gif)

Pinch with both hands. Pull them apart to zoom in, bring them together to zoom out. Open either hand to stop.

### Swipe around Figma

![Swiping a flat hand to move a Figma canvas](docs/images/palm.gif)

Keep your fingers together and swipe sideways to move the canvas. Come back quickly and swipe again to keep going. AirGrip notices when Figma is in front, so there's nothing to switch.

## The app

![The AirGrip window with numbers](docs/images/app.png)

1. The on/off switch. **Control + Option + Command + G** does the same from any app.
2. What the camera sees. If your hand isn't drawn here, AirGrip can't see it.
3. The gesture you're making lights up, so you can tell what AirGrip thinks you're doing.
4. Settings: camera, speed, which gestures are on, and support for Blender and other 3D apps.

Press **Esc** at any time to pause. There's also a hand icon in the menu bar, so you can close the window and keep using AirGrip.

## If something goes wrong

| What you see | What to do |
|---|---|
| The window doesn't move | Click it first. Full-screen windows and a few fixed-size ones can't be moved. |
| It lets go halfway through | Your hand is probably blurring or leaving the picture. Add light, sit a little closer and start nearer the middle. |
| "The camera is slow" | The room is too dark for the camera to keep up. Add light in front of you. |
| Zoom doesn't start | Hold the OK sign still for a moment, and keep the other three fingers up. |
| It stopped working after an update | macOS sees a rebuilt app as a new one. Remove AirGrip from the permission page and add it again. |
| It asks for permission after every rebuild | See [Keep the permission between builds](#keep-the-permission-between-builds). |

## Remove it

```sh
./install.sh uninstall
```

Then remove AirGrip from the permission page in **System Settings → Privacy & Security**.

## What works

| Feature | Status |
|---|---|
| Move windows, including across displays | ✅ |
| Throw a window to an edge or corner | ✅ |
| Scroll web pages and documents | ✅ |
| Pan and zoom in Figma, in the browser or the desktop app | ✅ |
| Two-hand zoom | ✅ |
| Zoom with an OK sign | 🧪 new, being tested |
| Grab with a closed fist | 🧪 new, being tested |
| Orbit, pan and zoom in Blender and other 3D apps | 🧪 needs more testing |
| Moving full-screen windows | ❌ macOS doesn't allow it |

**About zoom outside Figma.** Figma zooms smoothly. Other apps only understand ⌘+ and ⌘−, so they zoom in small steps.

## Privacy

Hand tracking runs on your Mac with Apple's Vision framework. AirGrip has no account, no analytics and no network code. It saves nothing unless you choose to record under **Settings → Advanced**, and those files stay in **Movies/AirGrip**.

## Under the hood

```
Camera.swift       webcam capture and hand tracking (Apple Vision)
Smoothing.swift    fills short gaps in a grip and calms tremor
Gesture.swift      hand shapes and the Classic gestures
Natural.swift
Express.swift      the main gesture recognizer
Fist.swift         closed-fist grab
Dial.swift         OK-sign zoom
DialHUD.swift      the ring beside the pointer
Desktop.swift      moves windows, sends scrolls and zooms
Controller.swift   ties it all together
UI.swift           the window, settings and menu bar
Training/          replay tools and checks for recorded hands
```

- **Tracking.** Vision finds 21 points on each hand about 30 times a second. A fast hand blurs and points go missing, so `Smoothing` carries them along with the rest of the hand for up to a tenth of a second. It never guesses the thumb and index tips, because those two decide whether you're holding on.
- **Two cameras.** With an external webcam, AirGrip can also use the MacBook camera to double-check a pinch.
- **Letting go.** Opening the hand always wins over any other gesture, so a window never sticks to you.

### Build it in Xcode

Open `AirGrip.xcodeproj` and press Run. To run the tests:

```sh
./test.sh
```

### Keep the permission between builds

Without a developer account every build looks like a new app to macOS, and it asks for permission again. If you have one (the free kind is fine), create a file called `Local.xcconfig` next to `Signing.xcconfig`:

```
CODE_SIGN_IDENTITY = Apple Development
DEVELOPMENT_TEAM = YOURTEAMID
```

Recording your own hand, replaying it and tuning the recognizer are covered in [docs/practice.md](docs/practice.md).
