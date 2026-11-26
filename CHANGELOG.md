# Changelog

## 1.0.0 — 2026-11-26

Initial open-source release.

### Added

- 20 lighting effects, brightness/speed, preset and custom RGB.
- Per-key RGB editor for effect 19 (paint, main-color brush, eraser, undo).
- 84-key remap editor: single-key remap, combo keys, disable key, restore,
  one-click Mac layout.
- Media keys, including native macOS screenshot and lock-screen shortcuts.
- 10 macro slots with recording, waits, holds, independent modifier events,
  loop count/hold-loop, and adjacent-slot merging.
- Profile snapshots for lighting, per-key colors, keymap, macros and slot
  partitions.
- Light/dark/system appearance.
- USB hot-plug monitor and automatic reconnect.
- `gm840ctl` developer CLI for protocol diagnostics.

### Changed

- USB work serialized on a single `ioQueue`; libusb context kept alive across
  unplug/replug to avoid the `libusb_exit` ↔ detach deadlock.
- Keymap publishing batched through a snapshot; macro recording throttled to
  about 30 Hz for the UI.
- Color writes debounced before persistence; profiles saved atomically.

### Known limitations

- Live configuration is wired-only. Bluetooth and the stock 2.4G receiver
  cannot forward vendor reports.
- R11 per-key colors are write-only; the app keeps a local table.
- Multi-step macros with modifier chords are still rejected.
- Prebuilt binaries are ad-hoc signed and not notarized; source builds are the
  recommended distribution path.
