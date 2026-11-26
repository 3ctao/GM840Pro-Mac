# Third-party notices

This repository contains original application code plus the following
third-party component:

## libusb 1.0.30

- Project: https://libusb.info/
- Source: https://github.com/libusb/libusb
- License: GNU Lesser General Public License, version 2.1 (LGPL-2.1)
- Full license text: [`licenses/libusb-COPYING.txt`](licenses/libusb-COPYING.txt)

The app links libusb dynamically as `Contents/Frameworks/libusb-1.0.0.dylib`.
The library is not statically linked into the app executable. If you distribute
a built app, keep the dylib replaceable and include the license text above.
This repository does not include libusb source code; use the upstream source
link if you need to rebuild or modify the library.

## Apple frameworks

SwiftUI, AppKit, IOKit, Foundation, QuartzCore and other Apple frameworks are
provided by macOS and are not distributed with this repository.

## Protocol research

The protocol notes in `docs/PROTOCOL.md` are original research notes based on
black-box USB captures and observations of a retail keyboard. No official
Newmen driver code, firmware image, vendor binary or proprietary asset is
included in this repository. See the disclaimer in `README.md`.
