# Build

## Requirements

- macOS 13 or newer
- Xcode Command Line Tools (Swift 5.9+)
- Homebrew
- `libusb` and `pkg-config`

```sh
xcode-select --install
brew install libusb pkg-config
```

## Build the app bundle

From the repository root:

```sh
swift build -c release
bash Scripts/build_app.sh
```

The script:

1. builds the `GM840Control` executable;
2. copies `libusb-1.0.0.dylib` from the `pkg-config` libdir into `Contents/Frameworks`;
3. rewrites the load command to `@executable_path/../Frameworks/libusb-1.0.0.dylib`;
4. writes `Info.plist`, the icon and `PrivacyInfo.xcprivacy`;
5. signs the dylib first and the bundle second with an ad-hoc signature;
6. copies the app to `dist/GM840 Pro 灯控.app`.

The output is ad-hoc signed and **not notarized**. A locally built app is not
quarantined by macOS, so it opens normally. A downloaded copy may be rejected
by Gatekeeper; see "Distribution" below.

## Tests

```sh
swift run GM840CoreChecks
```

The `GM840CoreChecks` executable checks the effect table and the 84-key layout.
It has no XCTest dependency, so it also runs with Command Line Tools only.
Hardware protocol tests require a real keyboard and are intentionally not part
of CI.

## Distribution

This repository is source-first. If you publish a prebuilt `.app` or `.dmg`
on GitHub Releases:

- keep the ad-hoc signature and tell users to right-click → Open; or
- sign with a Developer ID Application certificate, enable hardened runtime,
  notarize with `notarytool`, and staple the ticket.

Ad-hoc builds cannot be notarized. A public, warning-free binary requires an
Apple Developer Program account.

## Architecture and build matrix

- Development and build environment: Apple M4 Pro (Apple Silicon, M-series), macOS 13+ target.
- Default build: arm64 (Apple Silicon), macOS 13+.
- Intel users can build from source on an Intel Mac; it has not been verified on
  Intel hardware, and the repo does not ship a universal binary.
- `GM840StagePrototype` is not part of this repository; the app is the
  supported target.
- `gm840ctl` is built by `swift build` but is a developer/debug tool. It can
  write raw reports and is not intended for normal users.

## Clean build

If a build fails after moving source files:

```sh
rm -rf .build
swift package clean
swift build -c release
```

If `pkg-config` cannot find libusb:

```sh
brew --prefix libusb
pkg-config --cflags --libs libusb-1.0
```

Make sure Homebrew's `pkgconfig` directory is on `PKG_CONFIG_PATH` if you use a
non-standard Homebrew prefix.
