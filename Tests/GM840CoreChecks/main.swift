// SPDX-License-Identifier: MIT
import Foundation
import GM840Core

func check(_ condition: @autoclosure () -> Bool, _ message: String) {
    if !condition() {
        FileHandle.standardError.write(Data("FAIL: \(message)\n".utf8))
        exit(1)
    }
}

check(GM840Effects.names.count == 20, "effect table should contain 20 entries")
for effect in 1...20 {
    check(GM840Effects.names[effect] != nil, "missing effect \(effect)")
}

check(GMKeyLayout.keys.count == 84, "keyboard should expose 84 physical keys")
check(Set(GMKeyLayout.keys.map(\.led)).count == 84, "LED indexes should be unique")

print("GM840Core checks passed: 20 effects, 84 keys, 84 unique LEDs")
