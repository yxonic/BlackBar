# BlackBar

Keep a flickering MacBook Pro Touch Bar pure black, while still using it for brightness and volume.

BlackBar turns the Touch Bar into a blank black surface and maps:

- **Left half** → display brightness
- **Right half** → system volume

An on-screen HUD shows the percentage while you swipe. Nothing is drawn on the Touch Bar itself.

## Why

On several 2016–2020 MacBook Pro models, a failing Touch Bar OLED can flicker violently—especially when dimming or idle. Filling it with solid black (or disconnecting the cable) often stops the flicker. BlackBar does the software version: keep the bar black, reclaim the gestures.

## Requirements

- MacBook Pro with Touch Bar (Intel, T2 era)
- macOS 13+ (tested on macOS 26)

## Install

```bash
git clone https://github.com/yxonic/BlackBar.git
cd BlackBar
./build.sh install
open ~/Applications/BlackBar.app
```

Or build only:

```bash
./build.sh
open build/BlackBar.app
```

No Homebrew dependency — just the system `swiftc`.

## Usage

After launch, BlackBar lives in the menu bar:

| Gesture | Action |
| --- | --- |
| Swipe left half | Brightness |
| Swipe right half | Volume |
| Middle ~10% | Dead zone (no change) |

Menu options:

- Turn On / Turn Off BlackBar (automatically reclaims Touch Bar on wake/app switch, and restores your original Touch Bar when turned off)
- One-finger or two-finger swipe
- Sensitivity
- On-screen HUD
- Launch at Login

When enabled, BlackBar also blanks the system Control Strip so the bar stays black even if the modal Touch Bar layer briefly drops. Turning it off or quitting restores your previous Control Strip preferences.

## Notes

- Physical Esc / Touch ID are unaffected on models where they are separate hardware.
- Brightness uses Apple’s interactive DisplayServices path and temporarily pauses auto-brightness during a swipe so ALS does not fight the gesture.
- This is an unofficial utility using private frameworks (`DFRFoundation`, `DisplayServices`). It may break on future macOS updates.

## License

MIT — see [LICENSE](LICENSE).
