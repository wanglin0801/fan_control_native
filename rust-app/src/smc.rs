//! SMC (System Management Controller) FFI bridge.
//!
//! Pure-Rust port of the AppleSMC user-client protocol: opens the `AppleSMC`
//! IOKit service and exchanges 80-byte `SMCParamStruct` frames via
//! `IOConnectCallStructMethod`. Shared by the GUI binary (read path) and the
//! privileged helper binary (read + write path).

#![allow(non_snake_case, dead_code)]

use std::collections::HashMap;

use libc::mach_port_t;

pub type IoService = mach_port_t;
pub type IoConnect = mach_port_t;
pub type KernReturn = i32;

// Sub-commands carried in `data8`.
const SMC_CMD_READ_KEY: u8 = 5;
const SMC_CMD_WRITE_KEY: u8 = 6;
const SMC_CMD_GET_KEY_INFO: u8 = 9;

// IOConnectCallStructMethod selector (kSMCHandleYPCEvent).
const KERNEL_INDEX_SMC: u32 = 2;

#[link(name = "IOKit", kind = "framework")]
unsafe extern "C" {
    // NOTE: IOServiceMatching returns a CFMutableDictionaryRef — a full-width
    // pointer. It must NOT be typed as `mach_port_t` (u32), or the pointer is
    // truncated and CoreFoundation dereferences garbage (EXC_BAD_ACCESS).
    fn IOServiceMatching(name: *const std::ffi::c_char) -> *mut std::ffi::c_void;
    fn IOServiceGetMatchingService(
        main_port: mach_port_t,
        matching: *const std::ffi::c_void,
    ) -> IoService;
    fn IOObjectRelease(object: IoService) -> KernReturn;
    fn IOServiceOpen(
        device: IoService,
        owning_task: mach_port_t,
        type_: u32,
        connect: *mut IoConnect,
    ) -> KernReturn;
    fn IOServiceClose(connect: IoConnect) -> KernReturn;
    fn IOConnectCallStructMethod(
        connect: IoConnect,
        selector: u32,
        input_struct: *const std::ffi::c_void,
        input_struct_size: usize,
        output_struct: *mut std::ffi::c_void,
        output_struct_size: *mut usize,
    ) -> KernReturn;
}

/// 32-byte payload area, must mirror the C ABI exactly (80 bytes total).
#[repr(C)]
#[derive(Clone, Copy, Default)]
struct SmcVersion {
    major: u8,
    minor: u8,
    build: u8,
    reserved: u8,
    release: u16,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct SmcPLimitData {
    version: u16,
    length: u16,
    cpu_p_limit: u32,
    gpu_p_limit: u32,
    mem_p_limit: u32,
}

#[repr(C)]
#[derive(Clone, Copy, Default)]
struct SmcKeyInfoData {
    data_size: u32,
    data_type: u32,
    data_attributes: u8,
    pad: [u8; 3],
}

#[repr(C)]
#[derive(Clone, Copy)]
struct SmcParamStruct {
    key: u32,
    vers: SmcVersion,
    p_limit_data: SmcPLimitData,
    key_info: SmcKeyInfoData,
    result: u8,
    status: u8,
    data8: u8,
    _pad: u8,
    data32: u32,
    bytes: [u8; 32],
}

impl Default for SmcParamStruct {
    fn default() -> Self {
        Self {
            key: 0,
            vers: SmcVersion::default(),
            p_limit_data: SmcPLimitData::default(),
            key_info: SmcKeyInfoData::default(),
            result: 0,
            status: 0,
            data8: 0,
            _pad: 0,
            data32: 0,
            bytes: [0; 32],
        }
    }
}

const _: () = assert!(std::mem::size_of::<SmcParamStruct>() == 80);
const _: () = assert!(std::mem::size_of::<SmcKeyInfoData>() == 12);

fn four_cc(s: &str) -> u32 {
    let mut r: u32 = 0;
    for b in s.as_bytes().iter().take(4) {
        r = (r << 8) | *b as u32;
    }
    r
}

fn type_string(code: u32) -> String {
    code.to_be_bytes().iter().map(|&b| b as char).collect()
}

#[derive(Debug, Clone)]
pub struct FanInfo {
    pub id: usize,
    pub name: Option<String>,
    pub actual_speed: f32,
    pub min_speed: f32,
    pub max_speed: f32,
    pub target_speed: f32,
    pub is_manual: bool,
}

#[derive(Debug, Clone)]
pub struct SensorReading {
    pub key: &'static str,
    pub name: crate::hw::SensorName,
    pub value: f32,
}

/// Connection to the AppleSMC user client. Not `Sync`: the owner (worker
/// thread / daemon loop) must serialize access.
pub struct Smc {
    conn: IoConnect,
    is_open: bool,
    key_info_cache: HashMap<u32, SmcKeyInfoData>,
    valid_sensor_keys: Option<std::collections::HashSet<&'static str>>,
}

impl Default for Smc {
    fn default() -> Self {
        Self::new()
    }
}

impl Smc {
    pub fn new() -> Self {
        Self {
            conn: 0,
            is_open: false,
            key_info_cache: HashMap::new(),
            valid_sensor_keys: None,
        }
    }

    pub fn is_open(&self) -> bool {
        self.is_open
    }

    pub fn open(&mut self) -> bool {
        if self.is_open {
            return true;
        }
        unsafe {
            let name = std::ffi::CString::new("AppleSMC").unwrap();
            let matching = IOServiceMatching(name.as_ptr());
            if matching.is_null() {
                return false;
            }
            let service = IOServiceGetMatchingService(0, matching);
            if service == 0 {
                return false;
            }
            let mut conn: IoConnect = 0;
            let kr = IOServiceOpen(service, libc::mach_task_self(), 0, &mut conn);
            // IOServiceGetMatchingService 返回 +1 引用，必须在 IOServiceOpen 用完后再释放。
            let _ = IOObjectRelease(service);
            if kr == 0 {
                self.conn = conn;
                self.is_open = true;
            }
            self.is_open
        }
    }

    pub fn close(&mut self) {
        if self.is_open {
            unsafe {
                IOServiceClose(self.conn);
            }
            self.is_open = false;
            self.key_info_cache.clear();
        }
    }

    fn call(&self, input: &mut SmcParamStruct) -> Option<SmcParamStruct> {
        unsafe {
            let mut output = SmcParamStruct::default();
            let mut output_size = std::mem::size_of::<SmcParamStruct>();
            let kr = IOConnectCallStructMethod(
                self.conn,
                KERNEL_INDEX_SMC,
                input as *const SmcParamStruct as *const std::ffi::c_void,
                std::mem::size_of::<SmcParamStruct>(),
                &mut output as *mut SmcParamStruct as *mut std::ffi::c_void,
                &mut output_size,
            );
            if kr == 0 && output.result == 0 {
                Some(output)
            } else {
                None
            }
        }
    }

    fn key_info(&mut self, key: u32) -> Option<SmcKeyInfoData> {
        if let Some(info) = self.key_info_cache.get(&key) {
            return Some(*info);
        }
        if !self.open() {
            return None;
        }
        let mut input = SmcParamStruct::default();
        input.key = key;
        input.data8 = SMC_CMD_GET_KEY_INFO;
        let out = self.call(&mut input)?;
        self.key_info_cache.insert(key, out.key_info);
        Some(out.key_info)
    }

    pub fn read_key(&mut self, key: &str) -> Option<(String, Vec<u8>)> {
        if !self.open() {
            return None;
        }
        let k = four_cc(key);
        let info = self.key_info(k)?;
        let mut input = SmcParamStruct::default();
        input.key = k;
        input.key_info.data_size = info.data_size;
        input.data8 = SMC_CMD_READ_KEY;
        let out = self.call(&mut input)?;
        let n = (info.data_size as usize).min(32);
        Some((type_string(info.data_type), out.bytes[..n].to_vec()))
    }

    pub fn write_key(&mut self, key: &str, bytes: &[u8]) -> bool {
        if !self.open() {
            return false;
        }
        let k = four_cc(key);
        let Some(info) = self.key_info(k) else {
            return false;
        };
        let mut input = SmcParamStruct::default();
        input.key = k;
        input.key_info.data_size = info.data_size;
        input.data8 = SMC_CMD_WRITE_KEY;
        let n = (info.data_size as usize).min(32).min(bytes.len());
        input.bytes[..n].copy_from_slice(&bytes[..n]);
        self.call(&mut input).is_some()
    }

    fn bytes_to_le_f32(data: &[u8]) -> f32 {
        if data.len() < 4 {
            return 0.0;
        }
        f32::from_bits(u32::from_le_bytes([data[0], data[1], data[2], data[3]]))
    }

    fn bytes_to_be_f32(data: &[u8]) -> f32 {
        if data.len() < 4 {
            return 0.0;
        }
        f32::from_bits(u32::from_be_bytes([data[0], data[1], data[2], data[3]]))
    }

    fn bytes_to_fpe2(data: &[u8]) -> f32 {
        if data.len() < 2 {
            return 0.0;
        }
        (((data[0] as u16) << 8 | data[1] as u16) as u32) as f32 / 4.0
    }

    fn bytes_to_sp78(data: &[u8]) -> f32 {
        if data.len() < 2 {
            return 0.0;
        }
        f32::from(i16::from_be_bytes([data[0], data[1]])) / 256.0
    }

    /// Decode an SMC value into a float, mirroring the type table used by the
    /// previous Swift implementation (Apple Silicon `flt ` is little-endian).
    pub fn read_value(&mut self, key: &str) -> Option<f32> {
        let (ty, data) = self.read_key(key)?;
        match ty.as_str() {
            "flt " => Some(Self::bytes_to_le_f32(&data)),
            "ui8 " | "ui8f" => Some(data.first().map(|&b| b as f32).unwrap_or(0.0)),
            "ui16" => Some(f32::from(u16::from_be_bytes([data[0], data[1]]))),
            "sp78" | "pe78" => Some(Self::bytes_to_sp78(&data)),
            "fpe2" => Some(Self::bytes_to_fpe2(&data)),
            "fp2e" | "fp4c" | "fp5b" | "fp6a" | "fp88" | "fpa6" | "acc " => {
                Some(Self::bytes_to_be_f32(&data))
            }
            _ => match data.len() {
                4 => Some(Self::bytes_to_le_f32(&data)),
                2 => Some(Self::bytes_to_fpe2(&data)),
                1 => Some(data[0] as f32),
                _ => None,
            },
        }
    }

    pub fn write_value(&mut self, key: &str, value: f32) -> bool {
        let Ok((ty, _)) = self.read_key(key).ok_or(()) else {
            // Key not found: try writing as raw float anyway.
            return self.write_key(key, &value.to_le_bytes());
        };
        let bytes: Vec<u8> = match ty.as_str() {
            "flt " => value.to_le_bytes().to_vec(),
            "ui8 " | "ui8f" => vec![value as u8],
            "ui16" => (value as u16).to_be_bytes().to_vec(),
            "sp78" => {
                let int_part = value as i16;
                let frac_part = ((value - int_part as f32) * 256.0) as i16;
                let mut bytes = vec![
                    (int_part >> 8) as u8,
                    (int_part & 0xFF) as u8,
                    (frac_part & 0xFF) as u8,
                ];
                bytes.truncate(2);
                bytes
            }
            _ => value.to_le_bytes().to_vec(),
        };
        self.write_key(key, &bytes)
    }

    // MARK: Fan discovery

    pub fn fan_count(&mut self) -> usize {
        if let Some(v) = self.read_value("FNum") {
            let n = v as usize;
            if n > 0 && n < 10 {
                return n;
            }
        }
        // Fallback: probe F%dAc until it fails.
        for idx in 0..10 {
            if self.read_value(&format!("F{idx}Ac")).is_none() {
                return idx;
            }
        }
        0
    }

    pub fn all_fans(&mut self) -> Vec<FanInfo> {
        let count = self.fan_count();
        let mut fans = Vec::with_capacity(count);
        for idx in 0..count {
            let Some(actual) = self.read_value(&format!("F{idx}Ac")) else {
                continue;
            };
            let min = self.read_value(&format!("F{idx}Mn")).unwrap_or(0.0);
            let max = self.read_value(&format!("F{idx}Mx")).unwrap_or(0.0);
            let target = self
                .read_value(&format!("F{idx}Tg"))
                .unwrap_or(actual);
            let mode = self
                .read_value(&format!("F{idx}Md"))
                .or_else(|| self.read_value(&format!("F{idx}md")))
                .unwrap_or(0.0);
            let name = self
                .read_key(&format!("F{idx}ID"))
                .and_then(|(_, data)| {
                    let s: String = data
                        .iter()
                        .take_while(|&&b| b != 0)
                        .map(|&b| b as char)
                        .collect();
                    let s = s.trim().to_string();
                    if s.is_empty() {
                        None
                    } else {
                        Some(s)
                    }
                });
            fans.push(FanInfo {
                id: idx,
                name,
                actual_speed: actual,
                min_speed: min,
                max_speed: max,
                target_speed: target,
                is_manual: mode == 1.0,
            });
        }
        fans
    }

    // MARK: Temperature sensors

    /// Known temperature sensor keys. Names are localization ids resolved in
    /// the UI so a language switch takes effect immediately.
    fn sensor_table() -> &'static [(&'static str, crate::hw::SensorName)] {
        use crate::hw::SensorName as S;
        &[
            ("TA0P", S::Ambient),
            ("TA1P", S::Ambient2),
            ("TC0P", S::CpuProximity),
            ("TC0C", S::CpuCore1),
            ("TC0D", S::CpuCore),
            ("TC0E", S::CpuCore2),
            ("TC0F", S::CpuCore3),
            ("TC1C", S::CpuCore2),
            ("TC2C", S::CpuCore3),
            ("TC3C", S::CpuCore4),
            ("TC4C", S::CpuCore5),
            ("TC5C", S::CpuCore6),
            ("TC6C", S::CpuCore7),
            ("TC7C", S::CpuCore8),
            ("TC8C", S::CpuCore9),
            ("TG0P", S::GpuProximity),
            ("TG0D", S::GpuCore),
            ("TG1D", S::GpuCore2),
            ("TG1P", S::GpuProximity2),
            ("TM0P", S::MemoryProximity),
            ("TM0S", S::MemorySlot1),
            ("TM1S", S::MemorySlot2),
            ("TM2S", S::MemorySlot3),
            ("TM3S", S::MemorySlot4),
            ("TN0P", S::NorthbridgeProximity),
            ("TN1P", S::Northbridge2),
            ("TN0C", S::NorthbridgeCore),
            ("Th0H", S::Heatpipe1),
            ("Th1H", S::Heatpipe2),
            ("Th2H", S::Heatpipe3),
            ("Ts0P", S::Palmrest),
            ("Ts1P", S::Palmrest2),
            ("TB0T", S::Battery),
            ("TB1T", S::Battery2),
            ("TB2T", S::Battery3),
            ("TW0P", S::Airport),
            ("Tp0P", S::Power),
            ("Tp1P", S::Power2),
            ("TO0P", S::Odd),
            ("TL0P", S::Display),
            ("TL1P", S::Display2),
            ("TH0P", S::HddBay1),
            ("TH1P", S::HddBay2),
            ("TH2P", S::HddBay3),
            ("TH3P", S::HddBay4),
            ("PSTR", S::SystemPower),
        ]
    }

    pub fn all_temperatures(&mut self) -> Vec<SensorReading> {
        let table = Self::sensor_table();
        let mut out = Vec::new();
        let probe: Vec<(&'static str, crate::hw::SensorName)> = match &self.valid_sensor_keys {
            Some(valid) => table
                .iter()
                .filter(|(k, _)| valid.contains(k))
                .copied()
                .collect(),
            None => table.to_vec(),
        };
        let mut discovered = std::collections::HashSet::new();
        for (key, name) in probe {
            if let Some(v) = self.read_value(key) {
                if v > 0.0 && v < 200.0 {
                    out.push(SensorReading {
                        key,
                        name,
                        value: v,
                    });
                    discovered.insert(key);
                }
            }
        }
        if self.valid_sensor_keys.is_none() {
            self.valid_sensor_keys = Some(discovered);
        }
        out.sort_by(|a, b| b.value.partial_cmp(&a.value).unwrap_or(std::cmp::Ordering::Equal));
        out
    }

    // MARK: Fan control (privileged)

    fn fan_mode_keys(id: usize) -> [String; 2] {
        [format!("F{id}Md"), format!("F{id}md")]
    }

    pub fn set_fan_speed(&mut self, fan_id: usize, rpm: f32) -> bool {
        let [mode_upper, mode_lower] = Self::fan_mode_keys(fan_id);
        let target_key = format!("F{fan_id}Tg");

        let mut mode_ok =
            self.write_value(&mode_upper, 1.0) || self.write_value(&mode_lower, 1.0);
        eprintln!("[SMC] writeMode({mode_upper}/{mode_lower}, 1) => {mode_ok}");

        // If the direct write failed, try the Ftst unlock sequence (M4+).
        if !mode_ok && self.write_value("Ftst", 1.0) {
            for _ in 0..12 {
                std::thread::sleep(std::time::Duration::from_millis(500));
                if self.write_value(&mode_upper, 1.0) || self.write_value(&mode_lower, 1.0) {
                    mode_ok = true;
                    break;
                }
            }
            self.write_value("Ftst", 0.0);
        }

        let target_ok = self.write_value(&target_key, rpm);
        eprintln!("[SMC] writeTarget({target_key}, {rpm}) => {target_ok}");
        target_ok
    }

    pub fn set_fan_auto(&mut self, fan_id: usize) -> bool {
        let [mode_upper, mode_lower] = Self::fan_mode_keys(fan_id);
        let target_key = format!("F{fan_id}Tg");

        let mut ok = self.write_value(&mode_upper, 0.0) || self.write_value(&mode_lower, 0.0);
        self.write_value(&target_key, 0.0);
        if !ok && self.write_value("Ftst", 1.0) {
            for _ in 0..12 {
                std::thread::sleep(std::time::Duration::from_millis(500));
                if self.write_value(&mode_upper, 0.0) || self.write_value(&mode_lower, 0.0) {
                    ok = true;
                    break;
                }
            }
            self.write_value("Ftst", 0.0);
        }
        ok
    }

    // MARK: Machine info

    pub fn cpu_name() -> Option<String> {
        crate::hw::sysctl_string("machdep.cpu.brand_string")
    }

    pub fn model_name() -> Option<String> {
        crate::hw::sysctl_string("hw.model")
    }
}
