//! Simulation provider: fakes fans, temperatures and CPU load so the UI can
//! be exercised on machines without writable SMC keys (or in demos).

use std::time::{Duration, Instant};

use crate::hw::{FanMode, SystemSnapshot};

pub struct SimFan {
    min_rpm: f64,
    max_rpm: f64,
    actual_rpm: f64,
    target_rpm: f64,
    mode: FanMode,
}

pub struct SimProvider {
    fans: Vec<SimFan>,
    cpu_usage: f64,
    cpu_target: f64,
    temps: [f64; 4],
    last_tick: Instant,
}

impl SimProvider {
    pub fn new() -> Self {
        Self {
            fans: vec![
                SimFan { min_rpm: 2100.0, max_rpm: 5800.0, actual_rpm: 2100.0, target_rpm: 2100.0, mode: FanMode::System },
                SimFan { min_rpm: 2000.0, max_rpm: 5400.0, actual_rpm: 2000.0, target_rpm: 2000.0, mode: FanMode::System },
            ],
            cpu_usage: 28.0,
            cpu_target: 28.0,
            temps: [35.0, 42.0, 31.0, 28.0],
            last_tick: Instant::now() - Duration::from_secs(1),
        }
    }

    pub fn set_mode(&mut self, fan_id: usize, mode: FanMode) {
        if let Some(f) = self.fans.get_mut(fan_id) {
            f.mode = mode;
        }
    }

    pub fn set_speed(&mut self, fan_id: usize, rpm: f64) {
        if let Some(f) = self.fans.get_mut(fan_id) {
            f.mode = FanMode::Manual;
            f.target_rpm = rpm.clamp(f.min_rpm, f.max_rpm);
        }
    }

    pub fn current_max_temp(&self) -> f64 {
        self.temps.iter().cloned().fold(0.0, f64::max)
    }

    /// Physics tick at ~0.3 s. Called by the worker loop every poll.
    pub fn poll(&mut self, performance_temp: Option<f64>) -> SystemSnapshot {
        let elapsed = self.last_tick.elapsed().as_secs_f64().min(2.0);
        self.last_tick = Instant::now();

        // CPU load random walk with occasional bursts.
        if rand_f64() < 0.06 {
            self.cpu_target = 18.0 + rand_f64() * 80.0;
        }
        self.cpu_usage += (self.cpu_target - self.cpu_usage) * elapsed * 0.6;
        self.cpu_usage = self.cpu_usage.clamp(0.0, 100.0);

        // Resolve performance fans from the hottest temperature.
        let max_temp = self.temps.iter().cloned().fold(0.0, f64::max);
        for (idx, fan) in self.fans.iter_mut().enumerate() {
            match fan.mode {
                FanMode::System => {
                    // SMC-style gentle curve.
                    let pct = (28.0 + (max_temp - 40.0).max(0.0) * 1.3).clamp(20.0, 90.0);
                    fan.target_rpm = fan.min_rpm + (fan.max_rpm - fan.min_rpm) * pct / 100.0;
                }
                FanMode::Performance => {
                    let temp = performance_temp.unwrap_or(max_temp);
                    let pct = crate::hw::PerformanceMode::target_percent(temp);
                    fan.target_rpm =
                        fan.min_rpm + (fan.max_rpm - fan.min_rpm) * pct / 100.0;
                }
                FanMode::Manual => {}
            }
            fan.actual_rpm += (fan.target_rpm - fan.actual_rpm) * elapsed * 0.9;
            fan.actual_rpm = fan.actual_rpm.clamp(fan.min_rpm, fan.max_rpm);
        }

        // Temperatures: heat from CPU load, cooled by fan speeds.
        let cooling = self
            .fans
            .iter()
            .map(|f| {
                if f.max_rpm > f.min_rpm {
                    ((f.actual_rpm - f.min_rpm) / (f.max_rpm - f.min_rpm)).clamp(0.0, 1.0) * 100.0
                } else {
                    0.0
                }
            })
            .sum::<f64>()
            / self.fans.len().max(1) as f64;
        let ambient = 26.0;
        for (idx, temp) in self.temps.iter_mut().enumerate() {
            let load_coupling = if idx < 2 { self.cpu_usage } else { self.cpu_usage * 0.4 };
            let target = ambient + 12.0 + load_coupling * (0.55 - cooling * 0.004);
            *temp += (target - *temp) * elapsed * 0.25;
        }

        SystemSnapshot {
            fans: self
                .fans
                .iter()
                .enumerate()
                .map(|(id, f)| crate::hw::FanState {
                    id,
                    smc_name: None,
                    actual_rpm: f.actual_rpm,
                    min_rpm: f.min_rpm,
                    max_rpm: f.max_rpm,
                    target_rpm: f.target_rpm,
                    mode: f.mode,
                })
                .collect(),
            sensors: vec![
                crate::hw::SensorSnapshot { key: "TC0C", name: crate::hw::SensorName::CpuCore1, value: self.temps[0] },
                crate::hw::SensorSnapshot { key: "TG0D", name: crate::hw::SensorName::GpuCore, value: self.temps[1] },
                crate::hw::SensorSnapshot { key: "TM0P", name: crate::hw::SensorName::MemoryProximity, value: self.temps[2] },
                crate::hw::SensorSnapshot { key: "TA0P", name: crate::hw::SensorName::Ambient, value: self.temps[3] },
            ],
            cpu_usage: self.cpu_usage,
            mem_usage: 52.0 + (self.cpu_usage * 0.1),
            max_temp: self.temps[0],
            max_temp_name: Some(crate::hw::SensorName::CpuCore1),
            connected: true,
        }
    }
}

impl Default for SimProvider {
    fn default() -> Self {
        Self::new()
    }
}

/// Cheap deterministic-ish PRNG so `sim.rs` avoids a dependency.
pub fn rand_f64() -> f64 {
    use std::collections::hash_map::RandomState;
    use std::hash::{BuildHasher, Hasher};
    let mut h = RandomState::new().build_hasher();
    h.write_u64(std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap_or_default().as_nanos() as u64);
    (h.finish() % 10_000) as f64 / 10_000.0
}


