# Behind the Wheel

[![Build](https://github.com/MrMohebi/behind-the-wheel/actions/workflows/build.yml/badge.svg)](https://github.com/MrMohebi/behind-the-wheel/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A macOS menu bar app that watches the webcam for your face and locks the Mac when you've been away for 2 minutes. It includes a **Lab** where you can watch every step of the pipeline, and a **Faces** window to save your face and up to 5 other people.

Everything runs on the Mac. Camera pictures are never saved or sent anywhere. Only face samples are stored: 512 numbers per sample, plus a small 112×112 picture of the lined-up face.

## Download

1. Download `Behind-the-Wheel.zip` from the [latest release](https://github.com/MrMohebi/behind-the-wheel/releases/latest), unzip it, and move **Behind the Wheel** to Applications.
2. The app isn't signed with an Apple Developer ID, so the first time you open it macOS will block it. Go to **System Settings → Privacy & Security** and click **Open Anyway**. Or, in Terminal:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Behind the Wheel.app"
   ```
3. Open it, allow camera access, and follow the steps under [First use](#first-use).

## Build from source

Needs macOS 15 or later and the Xcode Command Line Tools (`xcode-select --install`). Full Xcode is not needed.

```sh
./scripts/install.sh
```

This downloads the face model (about 124 MB, checked with SHA-256), runs the logic checks, builds `build/Behind the Wheel.app`, copies it to `~/Applications` and starts it. Allow camera access when macOS asks.

To build without installing: `./scripts/build-app.sh`.

## First use

1. In the **Faces** window, select **Me** and press **Start guided capture**. It takes samples without and with glasses, looking straight, left, right, up and down, and in a second light.
2. Optional: add up to 5 other people. Use the guided capture, **Add one sample now**, or **Add from photo…**. Switch off **Keeps the Mac unlocked when seen** for anyone who should be recognised but should not keep the Mac unlocked.
3. Open the **Lab** from the menu bar icon and check that the box around your face is green.
4. In **Settings…**, switch on **Start at login**.

## How it works

| Step | What happens |
|---|---|
| 1. Camera frame | The camera runs at 15 fps. One frame is analysed every second (the **Check every** setting), and up to 8 per second while the Lab or a capture is open. |
| 2. Find faces | Apple Vision finds faces and landmarks. Five points are kept: both eyes, the nose tip and the mouth corners. |
| 3. Line up | A rotate, scale and shift moves those points onto the 112×112 ArcFace template. |
| 4. Embed | [AuraFace-v1](https://huggingface.co/fal/AuraFace-v1) (an ArcFace-style ResNet-100, Apache-2.0, in a [Core ML conversion](https://huggingface.co/RuiSumida/AuraFace-v1-CoreML)) turns the face into 512 numbers. This takes about 3 ms on the Neural Engine. |
| 5. Compare | Cosine similarity against every saved sample. Each person's score is their best sample. |
| 6. Decide | You count as present if a trusted person scores at or above the threshold (default 0.40). |
| 7. Timer | Each present frame resets the timer. A warning appears 15 s before the 2-minute mark, and the screen locks at 2:00. |

On public photos, two photos of the same person scored 0.67–0.77, and different people scored 0.02–0.13.

**When the timer pauses:** while the screen is locked, the Mac or display is asleep, the camera is unavailable (no frames for 6 s), you pause watching from the menu, no face has been saved yet, or a capture is running. When the timer resumes, it always starts a fresh 2 minutes.

**Locking** uses `SACLockScreenImmediate` from the private `login.framework`, which is what the Lock Screen menu item uses. If that call is missing, the app sleeps the display instead. The display sleep only locks if a password is required immediately.

## The Lab

- A live camera view showing face boxes, landmark points and who each face was recognised as, with scores.
- A card for each of the 8 steps with its live values and timings: brightness, head angles, the aligned crop, sharpness, the 512 numbers, a score bar per person with the threshold marked, the decision, the timer and the action.
- **Paused / Next frame:** freeze the view and push exactly one new frame through the pipeline.
- **Walk through steps:** go through the frozen frame one step at a time, with an explanation of each step. The space bar moves to the next step.
- **Dry run** (on by default) only logs "would lock" instead of locking. **Short timer** sets a timeout of 5–60 s. Both only apply while the Lab is open.
- **That was me — save this face:** when the app doesn't recognise you (new glasses, a hat, backlight), save that frame as a new sample.
- **Event log:** a list of what happened. Important events also go to `~/Library/Logs/BehindTheWheel.log`.

The Faces window has a **Sample check**. It shows how alike your samples are, which condition is weakest, how close the nearest other person scores, and a suggested threshold.

## Limits

- There is no liveness check, so a photo of you counts as you. This app makes leaving the Mac unlocked less likely; your password is still the real protection.
- Sunglasses, a mask or a very dark room may stop it from recognising you. The 15-second warning and the **I'm here** button are there for that.
- The camera light stays on while the app is watching.
- The app is signed ad hoc, so macOS may ask for camera permission again after each rebuild.

## Development

```sh
swift run wheel-checks                      # logic checks (XCTest needs full Xcode, so this is a plain program)
swift build                                 # debug build
.build/debug/BehindTheWheel --compare a.jpg b.jpg [--out dir]   # pipeline on photos, pairwise similarity
.build/debug/BehindTheWheel --add-photos "Name" a.jpg …         # add photo samples without the UI ("Me" is you)
```

Testing without a real face. Set `BTW_DATA_DIR` to keep the test's data away from your real saved faces:

```sh
BTW_DATA_DIR=/tmp/btw .build/debug/BehindTheWheel --test-image feed.jpg --open lab --lab-short-timer 8
```

`--test-image` reads the file again whenever it changes. Copy a photo without a face over it to simulate leaving. `--start-capture NAME` starts the guided capture.

Code layout:

- `Sources/WheelCore`: logic with no camera or UI code. It covers alignment maths, matching, the presence timer, quality rules and the capture plan.
- `Sources/BehindTheWheel/Engine`: the camera, the Vision and Core ML pipeline, locking, system events, the login item and photo import.
- `Sources/BehindTheWheel/App`: the app model, settings and storage, the menu, the warning panel and Settings.
- `Sources/BehindTheWheel/Lab` and `Faces`: the two windows.

Note: in the macOS 27 SDK, SwiftUI's `@State` is a macro whose plugin only ships with Xcode, so views use `@ViewState`, an alias for the same property wrapper.

## Licence

The code is under the [MIT licence](LICENSE). The face model is [AuraFace-v1](https://huggingface.co/fal/AuraFace-v1) by fal, under Apache-2.0. It is downloaded at build time and included in release builds; see [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md).
