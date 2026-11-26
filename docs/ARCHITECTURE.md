# Architecture

## Layers

```text
SwiftUI views
    │  user actions
    ▼
KeyboardModel (@MainActor, ObservableObject)
    │  serialized device work on ioQueue
    ▼
GM840Protocol
    │  report encoders/decoders
    ▼
GM840USB
    │  libusb control transfers, handle + context lifecycle
    ▼
libusb / IOKit USB stack
```

`GM840Core` has no SwiftUI or AppKit dependency. `GM840Control` owns all UI
state and dispatches device work onto a single serial queue.

## Threading and device ownership

- All multi-step USB work goes through
  `KeyboardModel.ioQueue` (`local.gm840.control.device`, `.userInitiated`).
- `GM840USB` additionally guards its handle with an `NSRecursiveLock`; callers
  that need a multi-request transaction can use `withDeviceLock`.
- UI updates are dispatched back to the main actor.
- `connectionEpoch` is incremented on every connect/disconnect. A result from
  an old epoch is discarded instead of mutating the current UI state.
- The libusb context is initialized once and kept until process exit. On
  unplug, the app only drops the device handle (`abandonDeviceHandle()`);
  it does not call `libusb_exit` while libusb's hotplug thread is detaching
  the device. This avoids the `libusb_exit` ↔ `darwin_devices_detached`
  deadlock.
- `USBConnectionMonitor` uses IORegistry match/terminate notifications for
  `IOUSBHostDevice` with VID `0x12C9` / PID `0x6004`. It does not open a HID
  channel and does not require Input Monitoring permission.

## Reports

| Report | Size | Purpose |
|---|---|---|
| R9 | 504 B + report ID | 126 × 4 B keymap records, indexed by LED slot |
| R10 | 41 B + report ID | effect, speed, brightness, random flag, RGB |
| R11 | 377 B + report ID | per-key RGB planes (R/G/B), write-only |
| R12 | 1920 B + report ID | 10 macro regions × 192 B |

Important constraints:

- R9 writes must be read-modify-write through `GM840Protocol.keymapModel()`;
  raw write-back can corrupt the table.
- R12 writes reset parts of R9 on this firmware, so a macro write must be
  followed by a full R9 write from the in-memory model.
- R11 has no readback; the app keeps the local per-key color table.
- R10 read layout is not the same as the write layout; never write a state
  read straight back.

## Data flow

### Connect

1. `USBConnectionMonitor` reports a matching device.
2. `KeyboardModel.connect()` increments `connectionEpoch`, opens the handle.
3. `GM840Protocol.readState()` reads R10.
4. `keymapModel(forceReload:)` reads R9 and repairs known firmware artifacts.
5. If auto-restore is enabled, local lighting and keymap snapshots are applied.
6. The result is published to the main actor only if the epoch still matches.

### Lighting

- Effect/color/brightness changes build an R10 frame and write it.
- Per-key changes write R11's three planes, then commit R10.
- The app persists the current lighting profile and per-key colors locally
  with debouncing.

### Keymap / macros

- Remaps, media keys, combo keys and disabled keys are encoded as R9 records.
- Macros are encoded by `GMMacroHardware` into 3 B events and written to R12.
- A macro assignment writes both R12 and R9; R9 is generated from the cached
  in-memory model, not from a fresh raw read.

### Profiles

- `GM840Profile` stores a snapshot of lighting, per-key colors, keymap, macros
  and slot partitions in `UserDefaults` as JSON.
- Saving is atomic; loading applies the same protocol paths as normal edits.

## Source map

```text
Sources/GM840Core/
  USB/GM840USB.swift              libusb context/handle, control transfers
  Protocol/GM840Protocol.swift    R9/R10/R11/R12 encode/decode, state
  Keymap/GM840Remap.swift         remap/media/combo/disable record helpers
  Keymap/GMKeyLayout.swift        84-key layout and LED mapping
  Macros/GMMacroHardware.swift    3 B macro event encoder and capacity helpers
  Profiles/GM840Profile.swift     profile snapshot model and store

Sources/GM840Control/
  App/GM840ControlApp.swift       @main, app lifecycle
  Model/KeyboardModel.swift       shared state, ioQueue, connection epoch
  Features/Lighting/              lighting + per-key UI and model extensions
  Features/Keys/                  keymap, key selection, capture, keyboard view
  Features/Macros/                macro recording, steps, partition UI
  Features/Profiles/              profile save/load and menu
  Features/Connection/            IORegistry hotplug monitor
  UI/                             shell, content view, design system, seam
```

## Failure handling

- A failed control transfer drops the handle without calling libusb close
  operations during a detach.
- Connection failures are surfaced in `statusText`; a timeout suggests
  re-plugging the cable and checking the Type-C orientation.
- The app is intentionally not sandboxed; it does not need network access
  and does not request Accessibility or Input Monitoring permissions.
