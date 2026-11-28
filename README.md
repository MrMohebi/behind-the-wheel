# Behind the Wheel

[![Build](https://github.com/MrMohebi/behind-the-wheel/actions/workflows/build.yml/badge.svg)](https://github.com/MrMohebi/behind-the-wheel/actions/workflows/build.yml)
[![License: MIT](https://img.shields.io/badge/license-MIT-blue.svg)](LICENSE)

A macOS menu bar app that watches the webcam for your face and locks the Mac when you've been away for 2 minutes. It includes a **Lab** where you can watch every step of the pipeline, and a **Faces** window to save your face and up to 5 other people.

Everything runs on the Mac. Camera pictures are never saved or sent anywhere. Only face samples are stored: 512 numbers per sample, plus a small 112×112 picture of the lined-up face.

## Install

Needs macOS 15 (Sequoia) or later on a Mac with Apple silicon (M1 or newer) and a camera.

1. Download **[Behind-the-Wheel.dmg](https://github.com/MrMohebi/behind-the-wheel/releases/latest/download/Behind-the-Wheel.dmg)** from the [latest release](https://github.com/MrMohebi/behind-the-wheel/releases/latest).
2. Open the DMG and drag **Behind the Wheel** onto **Applications**.
3. Open **Behind the Wheel** from Applications. The first time, macOS blocks it, because the app isn't signed with an Apple Developer ID:
   - Click **Done** in the dialog that appears.
   - Go to **System Settings → Privacy & Security**, scroll down to the message about **Behind the Wheel**, and click **Open Anyway**.

   Or remove the download flag in Terminal, then open the app normally:
   ```sh
   xattr -dr com.apple.quarantine "/Applications/Behind the Wheel.app"
   ```
4. When macOS asks to let the app use the camera, click **Allow**.

The app lives in the menu bar (top right). It has no Dock icon.

A plain zip of the app is also on the release page. `SHA256SUMS.txt` there lists the checksums of both files.

### Build from source instead

Needs the Xcode Command Line Tools (`xcode-select --install`). Full Xcode isn't needed.

```sh
git clone https://github.com/MrMohebi/behind-the-wheel.git
cd behind-the-wheel
./scripts/install.sh
```

This downloads the face model (about 124 MB, checked with SHA-256), runs the logic checks, builds the app, copies it to `~/Applications` and opens it.

- `./scripts/build-app.sh` only builds `build/Behind the Wheel.app`.
- `./scripts/make-dmg.sh` then makes `build/Behind-the-Wheel-<version>.dmg`.

### Uninstall

1. In **Settings…**, switch off **Start at login**. Then choose **Quit Behind the Wheel** from the menu bar icon.
2. Delete **Behind the Wheel** from Applications.
3. To also delete your saved faces, settings and log, run:
   ```sh
   rm -rf ~/Library/Application\ Support/BehindTheWheel ~/Library/Logs/BehindTheWheel.log
   defaults delete io.github.mrmohebi.behindthewheel
   tccutil reset Camera io.github.mrmohebi.behindthewheel
   ```

## Use

### 1. Save your face

On the first launch the **Faces** window opens. Until a face is saved, the app watches nothing and never locks.

1. Select **Me** (you can rename it) and press **Start guided capture**.
2. Follow the instructions on the right. Each step saves a few samples by itself as soon as the picture is good enough. If it isn't, the app tells you why, for example "Move a little closer" or "Too dark".
   - Without glasses: look straight, turn left, turn right, look up, look down.
   - With glasses: the same five steps. Clear **Include glasses steps** before starting if you don't wear glasses.
   - In a different light: dim the room, turn on a lamp, or sit somewhere else.
3. Use **Skip this step** or **Back** as needed. **Finish now** keeps what's already saved.

You can come back any time to add more samples: **Add one sample now** takes one, and **Add from photo…** uses photo files. Each person can have up to 80 samples. To delete a sample, hover over it and click the ×.

### 2. Add other people (optional)

Press **Add person** (up to 5 people besides you) and capture their face the same way. **Add from photo…** works well here.

- **Keeps the Mac unlocked when seen** is on by default, so the Mac stays unlocked while that person is at it.
- Switch it off for someone who should be recognised but shouldn't keep your Mac unlocked.

The app refuses a sample that looks like a different saved person, so faces don't get mixed up.

### 3. Check it in the Lab

Open the menu bar icon → **Open Lab…**. You should see a **green** box with your name and a score above the threshold (0.40 by default).

| Box colour | Meaning |
|---|---|
| Green | Recognised, and this person keeps the Mac unlocked |
| Yellow | Recognised, but this person doesn't keep the Mac unlocked |
| Red | A face, but not recognised |
| Grey | A face that couldn't be read |

If you aren't recognised in some situation (new glasses, a hat, a window behind you), press **That was me — save this face**.

To watch the lock happen without being locked out, keep **Dry run** on, switch on **Short timer**, and step out of view. See [The Lab](#the-lab) for everything else in this window.

### 4. Let it run

In **Settings…**, switch on **Start at login**. From then on:

- While you're at the Mac, nothing happens.
- When you've been out of view for the timeout, the Mac locks. The default is 2 minutes.
- 15 seconds before that, a warning appears at the top of the screen. Look at the camera or click **I'm here** to stay unlocked, or click **Lock now**.
- After you unlock, the timer starts fresh.

The menu bar icon shows the state:

| Icon | State |
|---|---|
| eye | Watching, and you're here |
| eye with a slash | Nobody trusted in view; the timer is running |
| warning triangle | Warning showing; the Mac is about to lock |
| lock | Locked |
| pause circle | Paused: turned off, no face saved yet, screen locked, asleep, or no camera |

The menu also has **Watching** (turn it off to pause, which also switches the camera off), **Lock Now**, **Faces…** and **Settings…**.

### Settings

| Setting | Default | What it does |
|---|---|---|
| Lock after nobody is seen for | 2 minutes | 30 seconds to 10 minutes |
| Warn before locking | 15 seconds | How long the warning shows before the lock |
| Play a sound with the warning | On | |
| Match threshold | 0.40 | Higher is stricter. **Use** applies the value suggested from your samples. |
| Any face keeps the Mac unlocked | Off | Skips recognition: any face counts |
| Check the camera every | 1 second | Longer uses a little less power |
| Camera | Built-in | Pick another camera, such as an external one |
| Start at login | Off | |

### Troubleshooting

- **It doesn't recognise me.** Open the Lab and look at the score next to your name. Add samples in that situation, or press **That was me**. Then check the **Sample check** in the Faces window and its suggested threshold.
- **It locks while I'm at the Mac.** Make sure your face is in view of the camera, not just your shoulder. A longer **Lock after** time also helps.
- **The menu shows "Add your face first".** No face is saved yet; see [step 1](#1-save-your-face).
- **The menu shows "No camera permission".** Go to **System Settings → Privacy & Security → Camera** and switch on **Behind the Wheel**.
- **The menu shows "Camera unavailable".** Another app may have the camera, or the lid is closed with an external display. The timer pauses rather than locking, and resumes when frames come back.
- **What happened and when?** **Settings… → Show log file** opens `~/Library/Logs/BehindTheWheel.log`.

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
