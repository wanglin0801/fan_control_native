import Foundation
import IOKit
import Darwin

// MARK: - SMC Types (same as SMCBridge.swift)

typealias SMCBytes = (
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8,
    UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8, UInt8
)

struct SMCVersion {
    var major: UInt8 = 0
    var minor: UInt8 = 0
    var build: UInt8 = 0
    var reserved: UInt8 = 0
    var release: UInt16 = 0
}

struct SMCPLimitData {
    var version: UInt16 = 0
    var length: UInt16 = 0
    var cpuPLimit: UInt32 = 0
    var gpuPLimit: UInt32 = 0
    var memPLimit: UInt32 = 0
}

struct SMCKeyInfoData {
    var dataSize: UInt32 = 0
    var dataType: UInt32 = 0
    var dataAttributes: UInt8 = 0
    private var pad0: UInt8 = 0
    private var pad1: UInt8 = 0
    private var pad2: UInt8 = 0
}

struct SMCParamStruct {
    var key: UInt32 = 0
    var vers = SMCVersion()
    var pLimitData = SMCPLimitData()
    var keyInfo = SMCKeyInfoData()
    var result: UInt8 = 0
    var status: UInt8 = 0
    var data8: UInt8 = 0
    var data32: UInt32 = 0
    var bytes: SMCBytes = (
        0,0,0,0,0,0,0,0,
        0,0,0,0,0,0,0,0,
        0,0,0,0,0,0,0,0,
        0,0,0,0,0,0,0,0
    )
}

private let kSMCReadKey: UInt8 = 5
private let kSMCWriteKey: UInt8 = 6
private let kSMCGetKeyFromIndex: UInt8 = 8
private let kSMCGetKeyInfo: UInt8 = 9
private let kernelIndexSMC: UInt32 = 2

// MARK: - SMC Helper (root-privileged)

class SMCHelper {
    private var conn: io_connect_t = 0
    private var isOpen = false

    func open() -> Bool {
        if isOpen { return true }
        let matching = IOServiceMatching("AppleSMC")
        guard let service = IOServiceGetMatchingService(kIOMainPortDefault, matching) as io_service_t?,
              service != 0 else {
            return false
        }
        defer { IOObjectRelease(service) }
        let result = IOServiceOpen(service, mach_task_self_, 0, &conn)
        if result == kIOReturnSuccess {
            isOpen = true
            return true
        }
        return false
    }

    func close() {
        if isOpen {
            IOServiceClose(conn)
            isOpen = false
        }
    }

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        var output = SMCParamStruct()
        var outputSize = MemoryLayout<SMCParamStruct>.stride
        let inputSize = MemoryLayout<SMCParamStruct>.stride

        let kr = withUnsafeMutablePointer(to: &output) { outPtr -> kern_return_t in
            return withUnsafePointer(to: &input) { inPtr -> kern_return_t in
                return IOConnectCallStructMethod(
                    conn, kernelIndexSMC,
                    inPtr, inputSize,
                    outPtr, &outputSize
                )
            }
        }

        guard kr == kIOReturnSuccess, output.result == 0 else {
            return nil
        }
        return output
    }

    private func getKeyInfo(_ key: UInt32) -> SMCKeyInfoData? {
        guard open() else { return nil }
        var input = SMCParamStruct()
        input.key = key
        input.data8 = kSMCGetKeyInfo
        guard let output = call(&input) else { return nil }
        return output.keyInfo
    }

    func readKey(_ keyStr: String) -> (type: String, bytes: [UInt8])? {
        guard open() else { return nil }
        let key = Self.fourCC(keyStr)
        guard let info = getKeyInfo(key) else { return nil }

        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = info.dataSize
        input.data8 = kSMCReadKey

        guard let output = call(&input) else { return nil }

        var tuple = output.bytes
        let bytes: [UInt8] = withUnsafeBytes(of: &tuple) { raw in
            Array(raw.prefix(Int(info.dataSize)))
        }
        return (Self.typeString(info.dataType), bytes)
    }

    private func writeKey(_ keyStr: String, bytes: [UInt8]) -> Bool {
        guard open() else { return false }
        let key = Self.fourCC(keyStr)
        guard let info = getKeyInfo(key) else { return false }

        var input = SMCParamStruct()
        input.key = key
        input.keyInfo.dataSize = info.dataSize
        input.data8 = kSMCWriteKey

        let n = min(Int(info.dataSize), 32, bytes.count)
        withUnsafeMutableBytes(of: &input.bytes) { raw in
            for i in 0..<n { raw[i] = bytes[i] }
        }

        return call(&input) != nil
    }

    func readValue(_ keyStr: String) -> Float? {
        guard let (type, data) = readKey(keyStr) else { return nil }
        switch type {
        case "flt ":
            return bytesToFloat(data)
        case "ui8 ", "ui8f":
            return Float(data[0])
        case "ui16":
            return Float(UInt16(data[0]) << 8 | UInt16(data[1]))
        case "sp78", "pe78":
            let intPart = Int16(bitPattern: UInt16(data[0]) << 8 | UInt16(data[1]))
            return Float(intPart) / 256.0
        case "fpe2":
            let value = UInt16(data[0]) << 8 | UInt16(data[1])
            return Float(value) / 4.0
        default:
            if data.count == 4 { return bytesToFloat(data) }
            if data.count == 2 {
                let value = UInt16(data[0]) << 8 | UInt16(data[1])
                return Float(value) / 4.0
            }
            if data.count == 1 { return Float(data[0]) }
            return nil
        }
    }

    func writeValue(_ keyStr: String, value: Float) -> Bool {
        guard let (type, _) = readKey(keyStr) else {
            // Key not found; try writing as float anyway
            return writeKey(keyStr, bytes: floatToBytes(value))
        }

        var bytes: [UInt8] = []
        switch type {
        case "flt ":
            bytes = floatToBytes(value)
        case "ui8 ", "ui8f":
            bytes = [UInt8(value)]
        case "ui16":
            let v = UInt16(value)
            bytes = [UInt8((v >> 8) & 0xFF), UInt8(v & 0xFF)]
        case "sp78":
            let intPart = Int16(value)
            let fracPart = Int16((value - Float(intPart)) * 256.0)
            bytes = [UInt8(bitPattern: Int8(truncatingIfNeeded: intPart)),
                     UInt8(bitPattern: Int8(truncatingIfNeeded: fracPart))]
        default:
            bytes = floatToBytes(value)
        }

        return writeKey(keyStr, bytes: bytes)
    }

    // MARK: - Fan Control

    func setFanSpeed(fanId: Int, rpm: Float) -> Bool {
        let modeKeyUpper = String(format: "F%dMd", fanId)
        let modeKeyLower = String(format: "F%dmd", fanId)
        let targetKey = String(format: "F%dTg", fanId)

        var modeOk = writeValue(modeKeyUpper, value: 1) || writeValue(modeKeyLower, value: 1)
        fputs("[SMC] writeMode(\(modeKeyUpper)/\(modeKeyLower), 1) => \(modeOk)\n", stderr)

        if !modeOk {
            let ftstOk = writeValue("Ftst", value: 1)
            fputs("[SMC] writeFtst(1) => \(ftstOk)\n", stderr)
            if ftstOk {
                for _ in 0..<12 {
                    Thread.sleep(forTimeInterval: 0.5)
                    if writeValue(modeKeyUpper, value: 1) || writeValue(modeKeyLower, value: 1) {
                        modeOk = true
                        break
                    }
                }
                _ = writeValue("Ftst", value: 0)
            }
        }

        let targetOk = writeValue(targetKey, value: rpm)
        fputs("[SMC] writeTarget(\(targetKey), \(rpm)) => \(targetOk)\n", stderr)
        return targetOk
    }

    func setFanAuto(fanId: Int) -> Bool {
        let modeKeyUpper = String(format: "F%dMd", fanId)
        let modeKeyLower = String(format: "F%dmd", fanId)
        let targetKey = String(format: "F%dTg", fanId)

        var ok = writeValue(modeKeyUpper, value: 0) || writeValue(modeKeyLower, value: 0)
        _ = writeValue(targetKey, value: 0)
        if !ok {
            if writeValue("Ftst", value: 1) {
                for _ in 0..<12 {
                    Thread.sleep(forTimeInterval: 0.5)
                    if writeValue(modeKeyUpper, value: 0) || writeValue(modeKeyLower, value: 0) {
                        ok = true
                        break
                    }
                }
                _ = writeValue("Ftst", value: 0)
            }
        }
        return ok
    }

    // MARK: - Helpers

    private func bytesToFloat(_ data: [UInt8]) -> Float {
        guard data.count >= 4 else { return 0 }
        var bits: UInt32 = 0
        bits = UInt32(data[0])
        bits |= UInt32(data[1]) << 8
        bits |= UInt32(data[2]) << 16
        bits |= UInt32(data[3]) << 24
        return Float(bitPattern: bits)
    }

    private func floatToBytes(_ value: Float) -> [UInt8] {
        let bits = value.bitPattern
        return [UInt8(bits & 0xFF),
                UInt8((bits >> 8) & 0xFF),
                UInt8((bits >> 16) & 0xFF),
                UInt8((bits >> 24) & 0xFF)]
    }

    static func fourCC(_ s: String) -> UInt32 {
        var r: UInt32 = 0
        for b in s.utf8.prefix(4) { r = (r << 8) | UInt32(b) }
        return r
    }

    static func typeString(_ code: UInt32) -> String {
        let bytes: [UInt8] = [
            UInt8((code >> 24) & 0xFF),
            UInt8((code >> 16) & 0xFF),
            UInt8((code >> 8) & 0xFF),
            UInt8(code & 0xFF)
        ]
        return String(bytes: bytes, encoding: .ascii) ?? ""
    }
}

// MARK: - Daemon Mode (Unix domain socket server)

let socketPath = "/tmp/com.fancontrol.smc.sock"

func runDaemon() {
    let helper = SMCHelper()

    // Remove stale socket
    unlink(socketPath)

    let sockFd = socket(AF_UNIX, SOCK_STREAM, 0)
    guard sockFd >= 0 else {
        fputs("Error: Failed to create socket\n", stderr)
        exit(1)
    }

    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    socketPath.withCString { cstr in
        withUnsafeMutablePointer(to: &addr.sun_path) {
            $0.withMemoryRebound(to: CChar.self, capacity: 108) { dst in
                _ = strncpy(dst, cstr, 107)
            }
        }
    }

    let bindResult = withUnsafePointer(to: &addr) { addrPtr in
        addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
            bind(sockFd, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
        }
    }

    guard bindResult >= 0 else {
        fputs("Error: Failed to bind socket\n", stderr)
        close(sockFd)
        exit(1)
    }

    // Allow anyone to connect
    chmod(socketPath, 0o666)

    guard listen(sockFd, 5) >= 0 else {
        fputs("Error: Failed to listen\n", stderr)
        close(sockFd)
        exit(1)
    }

    fputs("[SMC Daemon] Listening on \(socketPath)\n", stderr)

    while true {
        var clientAddr = sockaddr()
        var clientLen = socklen_t(MemoryLayout<sockaddr>.size)
        let clientFd = accept(sockFd, &clientAddr, &clientLen)
        guard clientFd >= 0 else { continue }

        var buffer = [CChar](repeating: 0, count: 256)
        let bytesRead = read(clientFd, &buffer, buffer.count - 1)

        if bytesRead > 0 {
            let command = String(cString: buffer)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            let parts = command.split(separator: " ")

            var response = "FAIL"

            if parts.count >= 3 && parts[0] == "setfan" {
                if let fanId = Int(parts[1]), let rpm = Float(parts[2]) {
                    let ok = helper.setFanSpeed(fanId: fanId, rpm: rpm)
                    response = ok ? "OK" : "FAIL"
                }
            } else if parts.count >= 2 && parts[0] == "setauto" {
                if let fanId = Int(parts[1]) {
                    let ok = helper.setFanAuto(fanId: fanId)
                    response = ok ? "OK" : "FAIL"
                }
            }

            let resp = response + "\n"
            _ = resp.withCString { ptr in
                write(clientFd, ptr, strlen(ptr))
            }
        }

        close(clientFd)
    }
}

// MARK: - Main

let args = CommandLine.arguments

guard args.count >= 2 else {
    fputs("Usage: smc_helper <command> [args]\n", stderr)
    fputs("Commands:\n", stderr)
    fputs("  daemon               - Run as background daemon (socket server)\n", stderr)
    fputs("  setfan <fanId> <rpm> - Set fan speed (RPM)\n", stderr)
    fputs("  setauto <fanId>      - Set fan to auto mode\n", stderr)
    exit(1)
}

let helper = SMCHelper()

switch args[1] {
case "daemon":
    runDaemon()

case "setfan":
    guard args.count >= 4,
          let fanId = Int(args[2]),
          let rpm = Float(args[3]) else {
        fputs("Error: Invalid arguments. Usage: smc_helper setfan <fanId> <rpm>\n", stderr)
        exit(1)
    }
    let ok = helper.setFanSpeed(fanId: fanId, rpm: rpm)
    helper.close()
    print(ok ? "OK" : "FAIL")
    exit(ok ? 0 : 1)

case "setauto":
    guard args.count >= 3,
          let fanId = Int(args[2]) else {
        fputs("Error: Invalid arguments. Usage: smc_helper setauto <fanId>\n", stderr)
        exit(1)
    }
    let ok = helper.setFanAuto(fanId: fanId)
    helper.close()
    print(ok ? "OK" : "FAIL")
    exit(ok ? 0 : 1)

default:
    fputs("Unknown command: \(args[1])\n", stderr)
    exit(1)
}
