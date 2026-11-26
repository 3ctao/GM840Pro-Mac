// SPDX-License-Identifier: MIT
import Foundation
import CUsb

/// GM840 Pro 键盘 HID 传输层（libusb 控制传输，接口 1，报告 ID 包含在数据帧内）
public final class GM840USB {
    public static let vendorID: UInt16 = 0x12C9
    public static let productID: UInt16 = 0x6004
    public static let controlInterface: Int32 = 1

    private var ctx: OpaquePointer?
    private var handle: OpaquePointer?
    /// 递归锁保护底层句柄；App 层仍必须把所有多步协议放在同一条串行队列上。
    private let lock = NSRecursiveLock()

    public init() {}

    /// 在同一把递归锁内执行一段底层操作；供需要跨多个 USB 请求的调用方使用。
    public func withDeviceLock<T>(_ body: () throws -> T) rethrows -> T {
        lock.lock()
        defer { lock.unlock() }
        return try body()
    }

    public func open() throws {
        lock.lock()
        defer { lock.unlock() }
        guard handle == nil else { return }

        // libusb 上下文只初始化一次并保持到进程退出。
        // 拔线后立刻 libusb_exit 会和 libusb 的热插拔线程互锁；
        // 保留上下文、只丢弃设备句柄，重插时重新 open 即可。
        if ctx == nil {
            var c: OpaquePointer?
            guard libusb_init(&c) == 0, let c else { throw GM840Error.initFailed }
            ctx = c
        }

        var list: UnsafeMutablePointer<OpaquePointer?>?
        let n = libusb_get_device_list(ctx, &list)
        guard n > 0, let devs = list else {
            throw GM840Error.deviceNotFound
        }

        defer { libusb_free_device_list(devs, 1) }
        for i in 0..<n {
            guard let dev = devs[i] else { continue }
            var desc = libusb_device_descriptor()
            guard libusb_get_device_descriptor(dev, &desc) == 0 else { continue }
            if desc.idVendor == Self.vendorID && desc.idProduct == Self.productID {
                var h: OpaquePointer?
                let r = libusb_open(dev, &h)
                if r == 0, let h {
                    // 接口 1 是灯控通道；claim 失败也继续尝试控制传输
                    libusb_claim_interface(h, Self.controlInterface)
                    handle = h
                    return
                }
            }
        }
        throw GM840Error.deviceNotFound
    }

    /// 正常关闭设备句柄，但保留 libusb 上下文。
    public func close() {
        lock.lock()
        defer { lock.unlock() }
        if let handle { libusb_close(handle) }
        handle = nil
    }

    /// 设备已经物理拔出时使用：不再调用任何 libusb 句柄操作，
    /// 只丢掉指针，避免在 libusb 热插拔回调期间死锁。
    public func abandonDeviceHandle() {
        lock.lock()
        defer { lock.unlock() }
        handle = nil
    }

    /// 进程退出前的完整释放；运行期间不要调用。
    public func shutdown() {
        lock.lock()
        defer { lock.unlock() }
        if let handle { libusb_close(handle) }
        handle = nil
        if let ctx { libusb_exit(ctx) }
        ctx = nil
    }

    deinit {}

    /// SET_REPORT（HID 类，接口 1，数据帧含报告 ID 字节）
    public func setReport(_ reportID: UInt8, data: [UInt8]) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw GM840Error.notOpen }
        var payload = [reportID] + data
        let len = UInt16(payload.count)
        let r = payload.withUnsafeMutableBytes { (rb: UnsafeMutableRawBufferPointer) -> Int32 in
            libusb_control_transfer(handle, 0x21, 0x09, 0x0300 | UInt16(reportID),
                                    UInt16(Self.controlInterface), rb.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                    len, UInt32(3000))
        }
        guard r >= 0 else { throw GM840Error.transfer("SET id=\(reportID) 失败: \(libusb_strerror(r).map { String(cString: $0) } ?? "err \(r)")") }
        guard r == payload.count else {
            throw GM840Error.transfer("SET id=\(reportID) 短写：\(r)/\(payload.count) 字节")
        }
    }

    /// 原始 SET_REPORT，可指定 HID 报告类型（0x02=Output，0x03=Feature）
    public func setReportRaw(_ reportID: UInt8, data: [UInt8], reportType: UInt16 = 0x03) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw GM840Error.notOpen }
        var payload = [reportID] + data
        let len = UInt16(payload.count)
        let wValue = (reportType << 8) | UInt16(reportID)
        let r = payload.withUnsafeMutableBytes { (rb: UnsafeMutableRawBufferPointer) -> Int32 in
            libusb_control_transfer(handle, 0x21, 0x09, wValue,
                                    UInt16(Self.controlInterface), rb.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                    len, UInt32(3000))
        }
        guard r >= 0 else { throw GM840Error.transfer("SET id=\(reportID) type=\(reportType) 失败: \(libusb_strerror(r).map { String(cString: $0) } ?? "err \(r)")") }
        guard r == payload.count else {
            throw GM840Error.transfer("SET id=\(reportID) type=\(reportType) 短写：\(r)/\(payload.count) 字节")
        }
    }

    /// GET_REPORT（HID 类，接口 1，返回数据帧含报告 ID 字节）
    public func getReport(_ reportID: UInt8, length: Int) throws -> [UInt8] {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw GM840Error.notOpen }
        var buf = [UInt8](repeating: 0, count: length)
        let r = buf.withUnsafeMutableBytes { (rb: UnsafeMutableRawBufferPointer) -> Int32 in
            libusb_control_transfer(handle, 0xA1, 0x01, 0x0300 | UInt16(reportID),
                                    UInt16(Self.controlInterface), rb.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                    UInt16(length), UInt32(3000))
        }
        guard r >= 0 else { throw GM840Error.transfer("GET id=\(reportID) 失败: \(libusb_strerror(r).map { String(cString: $0) } ?? "err \(r)")") }
        return Array(buf.prefix(Int(r)))
    }

    /// 原始控制传输（用于厂商专属通道：bmRequestType=0x20, bRequest=0x00, wValue=0, wIndex=0）
    /// 数据内容全部来自官方驱动抓包（0x39/0x3c/0x36 恒定，0x37/0x35 携带每次会话的随机数）
    public func controlTransfer(bmRequestType: UInt8, bRequest: UInt8, wValue: UInt16, wIndex: UInt16, data: [UInt8]) throws {
        lock.lock()
        defer { lock.unlock() }
        guard let handle else { throw GM840Error.notOpen }
        var d = data
        let n = UInt16(d.count)
        let r = d.withUnsafeMutableBytes { (rb: UnsafeMutableRawBufferPointer) -> Int32 in
            libusb_control_transfer(handle, bmRequestType, bRequest, wValue, wIndex,
                                    rb.baseAddress?.assumingMemoryBound(to: UInt8.self),
                                    n, UInt32(3000))
        }
        guard r >= 0 else { throw GM840Error.transfer("厂商通道写入失败: \(libusb_strerror(r).map { String(cString: $0) } ?? "err \(r)")") }
    }
}

public enum GM840Error: Error, LocalizedError {
    case initFailed
    case deviceNotFound
    case notOpen
    case transfer(String)

    public var errorDescription: String? {
        switch self {
        case .initFailed: return "libusb 初始化失败"
        case .deviceNotFound: return "未找到 GM840 Pro 键盘（请用 USB 线连接）"
        case .notOpen: return "键盘未连接"
        case .transfer(let s): return s
        }
    }
}
