# Contributing

Thanks for helping improve this unofficial GM840 Pro macOS tool.

## Before you start

- Read `README.md` and `docs/ARCHITECTURE.md`.
- Use macOS 13+ and Xcode Command Line Tools.
- Install `libusb` and `pkg-config`:

  ```sh
  brew install libusb pkg-config
  ```

- Build and test:

  ```sh
  swift build -c release
  swift run GM840CoreChecks
  bash Scripts/build_app.sh
  ```

## What not to submit

- Official Newmen driver files, firmware images, vendor binaries or extracted
  proprietary assets.
- Raw USB captures, device serial numbers, Bluetooth addresses or user profiles.
- Personal absolute paths, screenshots with personal data, or API keys.
- Large generated artifacts (`.app`, `.dmg`, `.build`).

If a change needs a capture to explain the protocol, describe the observed
bytes and the test steps instead of attaching the raw capture.

## Protocol changes

- Never write a raw R9 table back; use `GM840Protocol.keymapModel()` and the
  read-modify-write helpers.
- Do not write an R10 state read straight back; read and write layouts differ.
- R12 writes can reset R9 entries on this firmware. Any macro write must be
  followed by a full R9 write from the in-memory model.
- Add a note to `docs/PROTOCOL.md` for new report behavior.
- Add a regression test when the change is pure encoding/decoding and does not
  require hardware.

## Code style

- Keep `GM840Core` free of SwiftUI/AppKit imports.
- Put multi-step device work on `KeyboardModel.ioQueue`; never fan out USB
  work onto the global queue.
- Main-actor UI updates only; discard stale `connectionEpoch` results.
- Prefer small, focused extensions over new god objects.
- Use `// MARK:` sections in long UI files.
- No force unwraps for device/IO paths unless the invariant is local and
  obvious.

## Pull requests

Include:

- What changed and why.
- Which keyboard mode/firmware was tested (wired, Bluetooth, 2.4G; firmware
  version if known).
- Whether `swift build` and `swift run GM840CoreChecks` pass.
- Any protocol bytes or manual test steps needed to reproduce.

By submitting a PR you agree that your contribution is licensed under the
repository's MIT License.
