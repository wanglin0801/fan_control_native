import Foundation
import IOKit

// MARK: - SMC Param Struct (80 bytes, Apple Silicon ABI)

/// 32-byte payload area.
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
    // Explicit trailing padding to match the 80-byte C layout.
    private var pad0: UInt8 = 0
    private var pad1: UInt8 = 0
    private var pad2: UInt8 = 0
}

/// Mirrors AppleSMC's user-client ABI. Must be exactly 80 bytes.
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

// Sub-commands carried in data8.
private let kSMCReadKey: UInt8 = 5
private let kSMCWriteKey: UInt8 = 6
private let kSMCGetKeyFromIndex: UInt8 = 8
private let kSMCGetKeyInfo: UInt8 = 9

// IOConnectCallStructMethod selector (kSMCHandleYPCEvent).
private let kernelIndexSMC: UInt32 = 2

// MARK: - SMC Bridge

class SMCBridge {
    static let shared = SMCBridge()

    private var conn: io_connect_t = 0
    private var isOpen = false
    private let lock = NSLock()
    // 缓存 key 的 metadata（dataSize, dataType），避免每次读取都多一次 SMC 调用
    private var keyInfoCache: [UInt32: SMCKeyInfoData] = [:]

    private init() {}

    // MARK: - Connection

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

    // MARK: - Core SMC Call

    private func call(_ input: inout SMCParamStruct) -> SMCParamStruct? {
        lock.lock()
        defer { lock.unlock() }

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

    // MARK: - Key Operations

    func getKeyCount() -> UInt32 {
        guard let (_, bytes) = readKey("#KEY") else { return 0 }
        var v: UInt32 = 0
        for b in bytes.prefix(4) { v = (v << 8) | UInt32(b) }
        return v
    }

    func getKeyFromIndex(_ index: UInt32) -> UInt32? {
        guard open() else { return nil }
        var input = SMCParamStruct()
        input.data8 = kSMCGetKeyFromIndex
        input.data32 = index
        guard let output = call(&input) else { return nil }
        return output.key
    }

    private func getKeyInfo(_ key: UInt32) -> SMCKeyInfoData? {
        guard open() else { return nil }
        var input = SMCParamStruct()
        input.key = key
        input.data8 = kSMCGetKeyInfo
        guard let output = call(&input) else { return nil }
        return output.keyInfo
    }

    /// 线程安全地获取 keyInfo：优先读缓存，未命中则调用 SMC 并缓存。
    private func cachedKeyInfo(_ key: UInt32) -> SMCKeyInfoData? {
        lock.lock()
        if let cached = keyInfoCache[key] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        guard let fetched = getKeyInfo(key) else { return nil }

        lock.lock()
        keyInfoCache[key] = fetched
        lock.unlock()
        return fetched
    }

    func readKey(_ keyStr: String) -> (type: String, bytes: [UInt8])? {
        guard open() else { return nil }
        let key = Self.fourCC(keyStr)

        guard let info = cachedKeyInfo(key) else { return nil }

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
        guard let info = cachedKeyInfo(key) else { return false }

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

    // MARK: - Value Conversion

    private func bytesToFloat(_ data: [UInt8]) -> Float {
        guard data.count >= 4 else { return 0 }
        // Apple Silicon: 4-byte IEEE 754 float (little-endian)
        var bits: UInt32 = 0
        bits = UInt32(data[0])
        bits |= UInt32(data[1]) << 8
        bits |= UInt32(data[2]) << 16
        bits |= UInt32(data[3]) << 24
        return Float(bitPattern: bits)
    }

    private func bytesToFloatBE(_ data: [UInt8]) -> Float {
        guard data.count >= 4 else { return 0 }
        var bits: UInt32 = 0
        bits = UInt32(data[0]) << 24
        bits |= UInt32(data[1]) << 16
        bits |= UInt32(data[2]) << 8
        bits |= UInt32(data[3])
        return Float(bitPattern: bits)
    }

    private func bytesToUInt8(_ data: [UInt8]) -> Float {
        guard data.count >= 1 else { return 0 }
        return Float(data[0])
    }

    private func bytesToUInt16(_ data: [UInt8]) -> Float {
        guard data.count >= 2 else { return 0 }
        return Float(UInt16(data[0]) << 8 | UInt16(data[1]))
    }

    private func bytesToFPE2(_ data: [UInt8]) -> Float {
        guard data.count >= 2 else { return 0 }
        let value = UInt16(data[0]) << 8 | UInt16(data[1])
        return Float(value) / 4.0
    }

    private func bytesToSP78(_ data: [UInt8]) -> Float {
        guard data.count >= 2 else { return 0 }
        let intPart = Int16(bitPattern: UInt16(data[0]) << 8 | UInt16(data[1]))
        return Float(intPart) / 256.0
    }

    func readValue(_ keyStr: String) -> Float? {
        guard let (type, data) = readKey(keyStr) else { return nil }

        switch type {
        case "flt ":
            // Apple Silicon uses little-endian float
            return bytesToFloat(data)
        case "ui8 ", "ui8f":
            return bytesToUInt8(data)
        case "ui16":
            return bytesToUInt16(data)
        case "sp78", "pe78":
            return bytesToSP78(data)
        case "fpe2":
            return bytesToFPE2(data)
        case "fp2e", "fp4c", "fp5b", "fp6a", "fp88", "fpa6", "acc ":
            // Legacy fixed-point formats (Intel)
            return bytesToFloatBE(data)
        default:
            if data.count == 4 {
                return bytesToFloat(data)
            }
            if data.count == 2 {
                return bytesToFPE2(data)
            }
            if data.count == 1 {
                return bytesToUInt8(data)
            }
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
            bytes = floatToBytes(value) // little-endian on Apple Silicon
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

    private func floatToBytes(_ value: Float) -> [UInt8] {
        let bits = value.bitPattern
        return [UInt8(bits & 0xFF),
                UInt8((bits >> 8) & 0xFF),
                UInt8((bits >> 16) & 0xFF),
                UInt8((bits >> 24) & 0xFF)]
    }

    // MARK: - Helpers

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

    // MARK: - Fan Discovery

    struct FanInfo {
        var id: Int
        var name: String
        var actualSpeed: Float
        var minSpeed: Float
        var maxSpeed: Float
        var targetSpeed: Float
        var isManual: Bool
    }

    func getAllFans() -> [FanInfo] {
        var fans: [FanInfo] = []

        // Read fan count via FNum key
        var fanCount: Int = 0
        if let count = readValue("FNum") {
            fanCount = Int(count)
        } else {
            // Fallback: enumerate until F%dAc fails
            var idx = 0
            while idx < 10 {
                let actualKey = String(format: "F%dAc", idx)
                if readValue(actualKey) != nil {
                    fanCount = idx + 1
                } else {
                    break
                }
                idx += 1
            }
        }

        for fanIndex in 0..<fanCount {
            let actualKey = String(format: "F%dAc", fanIndex)
            // actualSpeed can be 0 on Apple Silicon when fan is off
            guard let actualSpeed = readValue(actualKey) else {
                continue
            }

            let minKey = String(format: "F%dMn", fanIndex)
            let maxKey = String(format: "F%dMx", fanIndex)
            let targetKey = String(format: "F%dTg", fanIndex)

            // Try both casings for mode key (F%dMd vs F%dmd)
            let modeKeyUpper = String(format: "F%dMd", fanIndex)
            let modeKeyLower = String(format: "F%dmd", fanIndex)
            let mode = readValue(modeKeyUpper) ?? readValue(modeKeyLower) ?? 0

            let minSpeed = readValue(minKey) ?? 0
            let maxSpeed = readValue(maxKey) ?? 0
            let targetSpeed = readValue(targetKey) ?? actualSpeed

            var name = L("smc.fan_default_name", fanIndex + 1)
            let nameKey = String(format: "F%dID", fanIndex)
            if let (_, nameData) = readKey(nameKey) {
                let nameString = String(bytes: nameData, encoding: .ascii)?
                    .trimmingCharacters(in: .whitespaces)
                    .replacingOccurrences(of: "\0", with: "")
                if let n = nameString, !n.isEmpty {
                    name = n
                }
            }

            fans.append(FanInfo(
                id: fanIndex,
                name: name,
                actualSpeed: actualSpeed,
                minSpeed: minSpeed,
                maxSpeed: maxSpeed,
                targetSpeed: targetSpeed,
                isManual: mode == 1
            ))
        }

        return fans
    }

    // MARK: - Temperature Sensors

    struct SensorInfo {
        var key: String
        var name: String
        var value: Float
    }

    private var knownTempSensors: [(key: String, name: String)] {
        [
            ("TA0P", L("sensor.ambient")), ("TA1P", L("sensor.ambient_2")),
            ("TC0P", L("sensor.cpu_proximity")), ("TC0C", L("sensor.cpu_core_1")),
            ("TC0D", L("sensor.cpu_core")), ("TC0E", L("sensor.cpu_core_2")), ("TC0F", L("sensor.cpu_core_3")),
            ("TC1C", L("sensor.cpu_core_2")), ("TC2C", L("sensor.cpu_core_3")),
            ("TC3C", L("sensor.cpu_core_4")), ("TC4C", L("sensor.cpu_core_5")),
            ("TC5C", L("sensor.cpu_core_6")), ("TC6C", L("sensor.cpu_core_7")),
            ("TC7C", L("sensor.cpu_core_8")), ("TC8C", L("sensor.cpu_core_9")),
            ("TG0P", L("sensor.gpu_proximity")), ("TG0D", L("sensor.gpu_core")),
            ("TG1D", L("sensor.gpu_core_2")), ("TG1P", L("sensor.gpu_proximity_2")),
            ("TM0P", L("sensor.memory_proximity")), ("TM0S", L("sensor.memory_slot_1")),
            ("TM1S", L("sensor.memory_slot_2")), ("TM2S", L("sensor.memory_slot_3")),
            ("TM3S", L("sensor.memory_slot_4")),
            ("TN0P", L("sensor.northbridge_proximity")), ("TN1P", L("sensor.northbridge_2")),
            ("TN0C", L("sensor.northbridge_core")),
            ("Th0H", L("sensor.heatpipe_1")), ("Th1H", L("sensor.heatpipe_2")), ("Th2H", L("sensor.heatpipe_3")),
            ("Ts0P", L("sensor.palmrest")), ("Ts1P", L("sensor.palmrest_2")),
            ("TB0T", L("sensor.battery")), ("TB1T", L("sensor.battery_2")), ("TB2T", L("sensor.battery_3")),
            ("TW0P", L("sensor.airport")), ("Tp0P", L("sensor.power")), ("Tp1P", L("sensor.power_2")),
            ("TO0P", L("sensor.odd")), ("TL0P", L("sensor.display")), ("TL1P", L("sensor.display_2")),
            ("TH0P", L("sensor.hdd_bay_1")), ("TH1P", L("sensor.hdd_bay_2")),
            ("TH2P", L("sensor.hdd_bay_3")), ("TH3P", L("sensor.hdd_bay_4")),
            ("PSTR", L("sensor.system_power")),
        ]
    }

    /// 已确认存在的传感器 key 集合。首次全量扫描后，后续只读这些 key，
    /// 避免对 40+ 个不存在的 key 反复发起 SMC 内核调用。
    private var validSensorKeys: Set<String>?

    func getAllTemperatures() -> [SensorInfo] {
        var sensors: [SensorInfo] = []
        let allSensors = knownTempSensors

        if let valid = validSensorKeys {
            // 后续刷新：只读已确认存在的 key
            for (key, name) in allSensors where valid.contains(key) {
                if let value = readValue(key), value > 0 && value < 200 {
                    sensors.append(SensorInfo(key: key, name: name, value: value))
                }
            }
        } else {
            // 首次扫描：全量探测，记录存在的 key
            var discovered: Set<String> = []
            for (key, name) in allSensors {
                if let value = readValue(key), value > 0 && value < 200 {
                    sensors.append(SensorInfo(key: key, name: name, value: value))
                    discovered.insert(key)
                }
            }
            lock.lock()
            validSensorKeys = discovered
            lock.unlock()
        }

        sensors.sort { $0.value > $1.value }
        return sensors
    }

    // MARK: - Fan Control

    func setFanSpeed(fanId: Int, rpm: Float) -> Bool {
        let modeKeyUpper = String(format: "F%dMd", fanId)
        let modeKeyLower = String(format: "F%dmd", fanId)
        let targetKey = String(format: "F%dTg", fanId)

        // Try direct write first (works on M1)
        var modeOk = writeValue(modeKeyUpper, value: 1) || writeValue(modeKeyLower, value: 1)
        print("[SMC] writeMode(\(modeKeyUpper)/\(modeKeyLower), 1) => \(modeOk)")

        // If direct write failed, try Ftst unlock sequence (M4+)
        if !modeOk {
            let ftstOk = writeValue("Ftst", value: 1)
            print("[SMC] writeFtst(1) => \(ftstOk)")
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
        print("[SMC] writeTarget(\(targetKey), \(rpm)) => \(targetOk)")
        return targetOk
    }

    func setFanAuto(fanId: Int) -> Bool {
        let modeKeyUpper = String(format: "F%dMd", fanId)
        let modeKeyLower = String(format: "F%dmd", fanId)
        let targetKey = String(format: "F%dTg", fanId)

        var ok = writeValue(modeKeyUpper, value: 0) || writeValue(modeKeyLower, value: 0)
        // Also reset target to a safe minimum
        _ = writeValue(targetKey, value: 0)
        if !ok {
            // If mode write failed, try Ftst unlock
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

    // MARK: - CPU Info

    func getCPUName() -> String {
        var size: Int = 0
        sysctlbyname("machdep.cpu.brand_string", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("machdep.cpu.brand_string", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }

    func getModelName() -> String {
        var size: Int = 0
        sysctlbyname("hw.model", nil, &size, nil, 0)
        var buffer = [CChar](repeating: 0, count: size)
        sysctlbyname("hw.model", &buffer, &size, nil, 0)
        return String(cString: buffer)
    }
}
