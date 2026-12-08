//! Hardware data model: fan/sensor snapshot types, CPU & memory usage
//! sampling via Mach host statistics, sysctl queries and the performance-mode
//! thermal ladder.

use std::time::Instant;

// MARK: Localization ids for known temperature sensors

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum SensorName {
    Ambient,
    Ambient2,
    CpuProximity,
    CpuCore1,
    CpuCore,
    CpuCore2,
    CpuCore3,
    CpuCore4,
    CpuCore5,
    CpuCore6,
    CpuCore7,
    CpuCore8,
    CpuCore9,
    GpuProximity,
    GpuCore,
    GpuCore2,
    GpuProximity2,
    MemoryProximity,
    MemorySlot1,
    MemorySlot2,
    MemorySlot3,
    MemorySlot4,
    NorthbridgeProximity,
    Northbridge2,
    NorthbridgeCore,
    Heatpipe1,
    Heatpipe2,
    Heatpipe3,
    Palmrest,
    Palmrest2,
    Battery,
    Battery2,
    Battery3,
    Airport,
    Power,
    Power2,
    Odd,
    Display,
    Display2,
    HddBay1,
    HddBay2,
    HddBay3,
    HddBay4,
    SystemPower,
}

// MARK: Fan modes

#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum FanMode {
    /// Managed by the macOS thermal policy (SMC auto).
    System,
    /// Aggressive local control driven by the thermal ladder.
    Performance,
    /// User-controlled target speed.
    Manual,
}

impl FanMode {
    pub fn all() -> [FanMode; 3] {
        [FanMode::System, FanMode::Performance, FanMode::Manual]
    }
}

// MARK: Snapshot types (worker -> UI)

#[derive(Debug, Clone)]
pub struct FanState {
    pub id: usize,
    /// Raw SMC name (`F%dID`), if present.
    pub smc_name: Option<String>,
    pub actual_rpm: f64,
    pub min_rpm: f64,
    pub max_rpm: f64,
    pub target_rpm: f64,
    pub mode: FanMode,
}

impl FanState {
    pub fn speed_percent(&self) -> f64 {
        let range = self.max_rpm - self.min_rpm;
        if range <= 0.0 {
            return 0.0;
        }
        ((self.actual_rpm - self.min_rpm) / range * 100.0).clamp(0.0, 100.0)
    }
}

#[derive(Debug, Clone)]
pub struct SensorSnapshot {
    pub key: &'static str,
    pub name: SensorName,
    pub value: f64,
}

#[derive(Debug, Clone, Default)]
pub struct SystemSnapshot {
    pub fans: Vec<FanState>,
    pub sensors: Vec<SensorSnapshot>,
    pub cpu_usage: f64,
    pub mem_usage: f64,
    pub max_temp: f64,
    pub max_temp_name: Option<SensorName>,
    pub connected: bool,
}

// MARK: Performance-mode thermal ladder

pub struct PerformanceMode;

impl PerformanceMode {
    /// Temperature -> fan percent ladder (more aggressive than the stock policy).
    pub fn target_percent(temp: f64) -> f64 {
        match temp {
            t if t < 40.0 => 25.0,
            t if t < 50.0 => 35.0,
            t if t < 60.0 => 50.0,
            t if t < 70.0 => 65.0,
            t if t < 80.0 => 80.0,
            t if t < 90.0 => 95.0,
            _ => 100.0,
        }
    }

    pub fn target_rpm(temp: f64, min_speed: f64, max_speed: f64) -> f64 {
        min_speed + (max_speed - min_speed) * Self::target_percent(temp) / 100.0
    }
}

// MARK: sysctl helpers

pub fn sysctl_string(name: &str) -> Option<String> {
    unsafe {
        let cname = std::ffi::CString::new(name).ok()?;
        let mut size: libc::size_t = 0;
        if libc::sysctlbyname(cname.as_ptr(), std::ptr::null_mut(), &mut size, std::ptr::null_mut(), 0)
            != 0
            || size == 0
        {
            return None;
        }
        let mut buf = vec![0u8; size];
        if libc::sysctlbyname(cname.as_ptr(), buf.as_mut_ptr() as *mut _, &mut size,
            std::ptr::null_mut(), 0) != 0
        {
            return None;
        }
        buf.truncate(size);
        while buf.last() == Some(&0) {
            buf.pop();
        }
        String::from_utf8(buf).ok()
    }
}

// MARK: CPU / memory usage sampler (worker-owned state)

pub struct Metrics {
    prev_active: f64,
    prev_total: f64,
    cpu_cached: f64,
    mem_cached: f64,
    last_cpu: Option<Instant>,
}

impl Default for Metrics {
    fn default() -> Self {
        Self {
            prev_active: 0.0,
            prev_total: 0.0,
            cpu_cached: 0.0,
            mem_cached: 0.0,
            last_cpu: None,
        }
    }
}

impl Metrics {
    /// Overall CPU usage percent, computed from `host_statistics` deltas.
    pub fn cpu_usage(&mut self) -> f64 {
        let now = Instant::now();
        if let Some(t) = self.last_cpu {
            if now.duration_since(t).as_secs_f64() < 1.0 {
                return self.cpu_cached;
            }
        }
        unsafe {
            let mut load: libc::host_cpu_load_info = std::mem::zeroed();
            let mut count = std::mem::size_of::<libc::host_cpu_load_info>() as libc::mach_msg_type_number_t
                / std::mem::size_of::<libc::integer_t>() as libc::mach_msg_type_number_t;
            let kr = libc::host_statistics(
                libc::mach_host_self(),
                libc::HOST_CPU_LOAD_INFO,
                &mut load as *mut _ as libc::host_info_t,
                &mut count,
            );
            if kr != libc::KERN_SUCCESS {
                return self.cpu_cached;
            }
            let ticks = load.cpu_ticks;
            let user = ticks[0] as f64;
            let system = ticks[1] as f64;
            let idle = ticks[2] as f64;
            let nice = ticks[3] as f64;
            let active = user + system + nice;
            let total = active + idle;
            if total <= 0.0 {
                return self.cpu_cached;
            }
            let usage = if self.prev_total > 0.0 {
                let d_active = active - self.prev_active;
                let d_total = total - self.prev_total;
                if d_total > 0.0 {
                    d_active / d_total * 100.0
                } else {
                    self.cpu_cached
                }
            } else {
                active / total * 100.0
            };
            self.prev_active = active;
            self.prev_total = total;
            self.last_cpu = Some(now);
            self.cpu_cached = usage.clamp(0.0, 100.0);
            self.cpu_cached
        }
    }

    /// Memory usage percent (active + wired + compressed).
    pub fn mem_usage(&mut self) -> f64 {
        unsafe {
            let mut stats: libc::vm_statistics64 = std::mem::zeroed();
            let mut count = std::mem::size_of::<libc::vm_statistics64>() as libc::mach_msg_type_number_t
                / std::mem::size_of::<libc::integer_t>() as libc::mach_msg_type_number_t;
            let kr = libc::host_statistics64(
                libc::mach_host_self(),
                libc::HOST_VM_INFO64,
                &mut stats as *mut _ as libc::host_info64_t,
                &mut count,
            );
            if kr != libc::KERN_SUCCESS {
                return self.mem_cached;
            }
            let page = libc::sysconf(libc::_SC_PAGESIZE) as f64;
            let active = stats.active_count as f64 * page;
            let wired = stats.wire_count as f64 * page;
            let compressed = stats.compressor_page_count as f64 * page;
            let inactive = stats.inactive_count as f64 * page;
            let free = stats.free_count as f64 * page;
            let total = active + wired + compressed + inactive + free;
            if total <= 0.0 {
                return self.mem_cached;
            }
            self.mem_cached = (active + wired + compressed) / total * 100.0;
            self.mem_cached
        }
    }
}
