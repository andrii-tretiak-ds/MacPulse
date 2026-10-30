import IOKit

/// Minimal read-only client for the AppleSMC kernel user client.
///
/// The SMC protocol is undocumented, but it only goes through public IOKit calls and needs
/// neither root nor entitlements on Apple Silicon. Nothing is ever written to the SMC.
final class SMC {
    struct KeyInfo {
        let size: UInt32
        let type: UInt32
    }

    private enum Command: UInt8 {
        case readBytes = 5
        case keyAtIndex = 8
        case keyInfo = 9
    }

    private static let handleYPCEvent: UInt32 = 2

    private var connection: io_connect_t = 0

    init?() {
        let service = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceMatching("AppleSMC"))
        guard service != 0 else { return nil }
        defer { IOObjectRelease(service) }
        guard IOServiceOpen(service, mach_task_self_, 0, &connection) == kIOReturnSuccess else { return nil }
    }

    deinit {
        IOServiceClose(connection)
    }

    /// Number of keys the SMC exposes (`#KEY`, big-endian ui32).
    func keyCount() -> UInt32? {
        var param = SMCParam()
        param.key = FourCC.code("#KEY")
        param.keyInfo.dataSize = 4
        param.data8 = Command.readBytes.rawValue
        guard call(&param) else { return nil }
        let b = param.bytes
        return UInt32(b.0) << 24 | UInt32(b.1) << 16 | UInt32(b.2) << 8 | UInt32(b.3)
    }

    func key(at index: UInt32) -> UInt32? {
        var param = SMCParam()
        param.data8 = Command.keyAtIndex.rawValue
        param.data32 = index
        return call(&param) ? param.key : nil
    }

    func info(for key: UInt32) -> KeyInfo? {
        var param = SMCParam()
        param.key = key
        param.data8 = Command.keyInfo.rawValue
        guard call(&param) else { return nil }
        return KeyInfo(size: param.keyInfo.dataSize, type: param.keyInfo.dataType)
    }

    /// Reads a 4-byte `flt ` key (native little-endian Float on Apple Silicon).
    func readFloat(_ key: UInt32) -> Float? {
        var param = SMCParam()
        param.key = key
        param.keyInfo.dataSize = 4
        param.data8 = Command.readBytes.rawValue
        guard call(&param) else { return nil }
        return withUnsafeBytes(of: param.bytes) { $0.load(as: Float.self) }
    }

    /// Reads a 1-byte `ui8 ` key.
    func readUInt8(_ key: UInt32) -> UInt8? {
        var param = SMCParam()
        param.key = key
        param.keyInfo.dataSize = 1
        param.data8 = Command.readBytes.rawValue
        return call(&param) ? param.bytes.0 : nil
    }

    private func call(_ param: inout SMCParam) -> Bool {
        var output = SMCParam()
        var outputSize = MemoryLayout<SMCParam>.stride
        let status = IOConnectCallStructMethod(
            connection, Self.handleYPCEvent,
            &param, MemoryLayout<SMCParam>.stride,
            &output, &outputSize
        )
        guard status == kIOReturnSuccess, output.result == 0 else { return false }
        param = output
        return true
    }
}

enum FourCC {
    static func code(_ string: String) -> UInt32 {
        string.utf8.reduce(0) { $0 << 8 | UInt32($1) }
    }

    /// The first two characters of a key, e.g. `"Tp"` for `Tp0D`.
    static func prefix(_ code: UInt32) -> UInt16 {
        UInt16(truncatingIfNeeded: code >> 16)
    }

    static func prefixCode(_ string: String) -> UInt16 {
        UInt16(truncatingIfNeeded: code(string + "\0\0") >> 16)
    }

    static func character(_ code: UInt32, at position: Int) -> UInt8 {
        UInt8(truncatingIfNeeded: code >> (24 - 8 * position))
    }
}
