//! Background worker thread: polls the SMC (or the simulator) at 1 Hz,
//! executes fan-control commands, re-applies performance targets every 3 s
//! and restores fan modes after the machine wakes from sleep.

use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::{mpsc, Arc, Mutex};
use std::time::{Duration, Instant};

use crate::control;
use crate::hw::{FanMode, Metrics, PerformanceMode, SystemSnapshot};
use crate::sim::SimProvider;
use crate::smc::Smc;

#[derive(Debug, Clone, Copy)]
pub enum Command {
    /// Switch a fan's control mode.
    SetMode { fan: usize, mode: FanMode },
    /// Enter manual mode with a specific RPM.
    SetSpeed { fan: usize, rpm: f64 },
}

pub type SharedSnapshot = Arc<Mutex<SystemSnapshot>>;

pub struct Worker {
    pub snapshot: SharedSnapshot,
    pub cmd_tx: mpsc::Sender<Command>,
    pub stop: Arc<AtomicBool>,
}

/// Abstracts "how to perform a privileged write": the simulator mutates its
/// own physics state; the real backend goes through the helper daemon.
trait Backend {
    fn set_mode_system(&mut self, fan: usize);
    fn set_speed(&mut self, fan: usize, rpm: f64);
    fn apply_performance(&mut self, fan: usize, rpm: f64);
}

struct RealBackend;

impl Backend for RealBackend {
    fn set_mode_system(&mut self, fan: usize) {
        control::set_fan_auto(fan);
    }
    fn set_speed(&mut self, fan: usize, rpm: f64) {
        control::set_fan_speed(fan, rpm);
    }
    fn apply_performance(&mut self, fan: usize, rpm: f64) {
        control::set_fan_speed(fan, rpm);
    }
}

impl Backend for SimProvider {
    fn set_mode_system(&mut self, fan: usize) {
        self.set_mode(fan, FanMode::System);
    }
    fn set_speed(&mut self, fan: usize, rpm: f64) {
        self.set_speed(fan, rpm);
    }
    fn apply_performance(&mut self, fan: usize, _rpm: f64) {
        // The simulator derives performance targets from temperature in poll().
        self.set_mode(fan, FanMode::Performance);
    }
}

/// Fan-control bookkeeping shared by both worker variants.
struct FanControlState {
    manual_fans: Vec<usize>,
    performance_fans: Vec<usize>,
    last_performance_apply: Instant,
}

impl FanControlState {
    fn new() -> Self {
        Self {
            manual_fans: Vec::new(),
            performance_fans: Vec::new(),
            last_performance_apply: Instant::now() - Duration::from_secs(10),
        }
    }

    fn resolve_mode(&self, fan_id: usize, raw_manual: bool) -> FanMode {
        if !raw_manual {
            FanMode::System
        } else if self.performance_fans.contains(&fan_id) {
            FanMode::Performance
        } else {
            FanMode::Manual
        }
    }
}

fn drain_commands<B: Backend>(
    cmd_rx: &mpsc::Receiver<Command>,
    state: &mut FanControlState,
    backend: &mut B,
    last_fans: &[crate::hw::FanState],
) {
    loop {
        let Ok(cmd) = cmd_rx.try_recv() else { break };
        match cmd {
            Command::SetMode { fan, mode } => match mode {
                FanMode::System => {
                    state.manual_fans.retain(|&f| f != fan);
                    state.performance_fans.retain(|&f| f != fan);
                    backend.set_mode_system(fan);
                }
                FanMode::Performance => {
                    state.manual_fans.retain(|&f| f != fan);
                    state.performance_fans.push(fan);
                    // Force the performance ladder to re-apply on this tick.
                    state.last_performance_apply -= Duration::from_secs(10);
                }
                FanMode::Manual => {
                    state.performance_fans.retain(|&f| f != fan);
                    state.manual_fans.push(fan);
                    // Hold the current target speed so the fan doesn't jump.
                    let rpm = last_fans
                        .get(fan)
                        .map(|f| {
                            if f.target_rpm > f.min_rpm {
                                f.target_rpm
                            } else {
                                f.min_rpm
                            }
                        })
                        .unwrap_or(0.0);
                    if rpm > 0.0 {
                        backend.set_speed(fan, rpm);
                    }
                }
            },
            Command::SetSpeed { fan, rpm } => {
                state.performance_fans.retain(|&f| f != fan);
                state.manual_fans.retain(|&f| f != fan);
                state.manual_fans.push(fan);
                backend.set_speed(fan, rpm);
            }
        }
    }
}

fn apply_performance<B: Backend>(
    state: &mut FanControlState,
    backend: &mut B,
    max_temp: f64,
    fans: &[crate::hw::FanState],
) {
    if state.performance_fans.is_empty() {
        return;
    }
    if state.last_performance_apply.elapsed() < Duration::from_secs(3) {
        return;
    }
    state.last_performance_apply = Instant::now();
    for fan in state.performance_fans.clone() {
        if let Some(f) = fans.get(fan) {
            let rpm = PerformanceMode::target_rpm(max_temp, f.min_rpm, f.max_rpm);
            backend.apply_performance(fan, rpm);
        }
    }
}

/// Detect wake-from-sleep as a polling gap much larger than the tick.
fn woke_from_sleep(last_poll: Instant) -> bool {
    last_poll.elapsed() > Duration::from_secs(15)
}

fn run_sim_worker(snapshot: SharedSnapshot, cmd_rx: mpsc::Receiver<Command>, stop: Arc<AtomicBool>) {
    let mut sim = SimProvider::new();
    let mut state = FanControlState::new();
    let mut last_poll = Instant::now();
    eprintln!("[worker] simulation mode");

    while !stop.load(Ordering::Relaxed) {
        let max_temp = sim.current_max_temp();
        drain_commands(&cmd_rx, &mut state, &mut sim, &[]);
        apply_performance(&mut state, &mut sim, max_temp, &[]);
        let mut snap = sim.poll(None);
        snap.max_temp_name = Some(crate::hw::SensorName::CpuCore1);
        if let Ok(mut guard) = snapshot.lock() {
            *guard = snap.clone();
        }

        if woke_from_sleep(last_poll) {
            eprintln!("[worker] sleep/wake detected, re-applying fan modes");
        }
        last_poll = Instant::now();
        std::thread::sleep(Duration::from_millis(300));
    }
}

fn run_real_worker(snapshot: SharedSnapshot, cmd_rx: mpsc::Receiver<Command>, stop: Arc<AtomicBool>) {
    let mut smc = Smc::new();
    let mut state = FanControlState::new();
    let mut metrics = Metrics::default();
    let mut last_poll = Instant::now();
    let mut opened = false;

    while !stop.load(Ordering::Relaxed) {
        if !opened {
            opened = smc.open();
            if !opened {
                eprintln!("[worker] waiting for SMC...");
                std::thread::sleep(Duration::from_secs(2));
                if let Ok(mut guard) = snapshot.lock() {
                    guard.connected = false;
                }
                continue;
            }
        }

        // 1) Sensor sweep first so control commands can use the hottest temp.
        let sensors: Vec<crate::hw::SensorSnapshot> = smc
            .all_temperatures()
            .into_iter()
            .map(|s| crate::hw::SensorSnapshot {
                key: s.key,
                name: s.name,
                value: s.value as f64,
            })
            .collect();
        let max_temp = sensors.first().map(|s| s.value).unwrap_or(0.0);
        let max_temp_name = sensors.first().map(|s| s.name);

        // 2) Handle pending commands (privileged writes).
        let prev_fans = {
            let guard = snapshot.lock().map(|g| g.clone());
            guard.map(|g| g.fans).unwrap_or_default()
        };
        let mut backend = RealBackend;
        drain_commands(&cmd_rx, &mut state, &mut backend, &prev_fans);
        apply_performance(&mut state, &mut backend, max_temp, &prev_fans);

        // 3) Read fan state after writes.
        let fans: Vec<crate::hw::FanState> = smc
            .all_fans()
            .into_iter()
            .map(|f| crate::hw::FanState {
                id: f.id,
                smc_name: f.name,
                actual_rpm: f.actual_speed as f64,
                min_rpm: f.min_speed as f64,
                max_rpm: f.max_speed as f64,
                target_rpm: f.target_speed as f64,
                mode: state.resolve_mode(f.id, f.is_manual),
            })
            .collect();

        // 4) Publish snapshot.
        if let Ok(mut guard) = snapshot.lock() {
            *guard = SystemSnapshot {
                fans,
                sensors,
                cpu_usage: metrics.cpu_usage(),
                mem_usage: metrics.mem_usage(),
                max_temp,
                max_temp_name,
                connected: true,
            };
        }

        if woke_from_sleep(last_poll) {
            eprintln!("[worker] sleep/wake detected, re-applying fan modes");
            state.last_performance_apply -= Duration::from_secs(10);
        }
        last_poll = Instant::now();
        std::thread::sleep(Duration::from_millis(1000));
    }
    smc.close();
}

impl Worker {
    /// Spawn the polling thread (real SMC or simulator) and return a handle.
    pub fn spawn(simulate: bool) -> Worker {
        let snapshot: SharedSnapshot = Arc::new(Mutex::new(SystemSnapshot::default()));
        let (cmd_tx, cmd_rx) = mpsc::channel();
        let stop = Arc::new(AtomicBool::new(false));
        {
            let snap = Arc::clone(&snapshot);
            let stop_flag = Arc::clone(&stop);
            let body = move || {
                if simulate {
                    run_sim_worker(snap, cmd_rx, stop_flag);
                } else {
                    run_real_worker(snap, cmd_rx, stop_flag);
                }
            };
            let _ = std::thread::Builder::new().name("fan-worker".into()).spawn(body);
        }
        Worker {
            snapshot,
            cmd_tx,
            stop,
        }
    }

    pub fn stop(&self) {
        self.stop.store(true, Ordering::Relaxed);
    }
}
