// SPDX-License-Identifier: MIT
import Foundation
import IOKit
import GM840Core

/// 用 IORegistry 的 IOService 匹配通知监听 GM840 Pro 的插入/移除。
/// 只观察 USB 设备服务，不打开 HID 通道，因此不需要输入监控授权，
/// 也不会和 libusb 的独占句柄抢设备。
final class USBConnectionMonitor {
    var onDeviceMatched: (() -> Void)?
    var onDeviceRemoved: (() -> Void)?

    private var notificationPort: IONotificationPortRef?
    private var runLoopSource: CFRunLoopSource?
    private var matchedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0
    private var started = false

    func start() {
        guard !started else { return }
        started = true

        let port = IONotificationPortCreate(kIOMainPortDefault)
        notificationPort = port
        let source = IONotificationPortGetRunLoopSource(port).takeUnretainedValue()
        runLoopSource = source
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .defaultMode)

        let context = Unmanaged.passUnretained(self).toOpaque()
        if let matching = matchingDictionary() {
            IOServiceAddMatchingNotification(
                port, kIOFirstMatchNotification, matching,
                usbServiceAdded, context, &matchedIterator)
            drain(matchedIterator)
        }
        if let matching = matchingDictionary() {
            IOServiceAddMatchingNotification(
                port, kIOTerminatedNotification, matching,
                usbServiceRemoved, context, &removedIterator)
            drain(removedIterator)
        }
    }

    func stop() {
        guard started else { return }
        started = false
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .defaultMode)
        }
        runLoopSource = nil
        if matchedIterator != 0 {
            IOObjectRelease(matchedIterator)
            matchedIterator = 0
        }
        if removedIterator != 0 {
            IOObjectRelease(removedIterator)
            removedIterator = 0
        }
        if let port = notificationPort {
            IONotificationPortDestroy(port)
            notificationPort = nil
        }
    }

    deinit { stop() }

    private func matchingDictionary() -> CFMutableDictionary? {
        guard let dict = IOServiceMatching("IOUSBHostDevice") else { return nil }
        let matching = dict as NSMutableDictionary
        matching["idVendor"] = NSNumber(value: GM840USB.vendorID)
        matching["idProduct"] = NSNumber(value: GM840USB.productID)
        return dict
    }

    func drain(_ iterator: io_iterator_t) {
        while true {
            let service = IOIteratorNext(iterator)
            guard service != 0 else { break }
            IOObjectRelease(service)
        }
    }
}

private func usbServiceAdded(_ context: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    guard let context else { return }
    let monitor = Unmanaged<USBConnectionMonitor>.fromOpaque(context).takeUnretainedValue()
    monitor.drain(iterator)
    DispatchQueue.main.async {
        monitor.onDeviceMatched?()
    }
}

private func usbServiceRemoved(_ context: UnsafeMutableRawPointer?, _ iterator: io_iterator_t) {
    guard let context else { return }
    let monitor = Unmanaged<USBConnectionMonitor>.fromOpaque(context).takeUnretainedValue()
    monitor.drain(iterator)
    DispatchQueue.main.async {
        monitor.onDeviceRemoved?()
    }
}
