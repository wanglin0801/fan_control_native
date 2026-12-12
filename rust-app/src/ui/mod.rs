//! Root UI — a macOS-native dashboard: a quiet header, a three-up stat
//! strip, the fan dials as the focal point, a borderless sensor table and
//! a minimal footer.

pub mod theme;
pub mod widgets;

use std::collections::HashMap;
use std::time::{Duration, Instant};

use egui::{Align, Layout, RichText, Sense, Stroke, vec2};

use crate::control;
use crate::hw::{FanMode, SystemSnapshot};
use crate::l10n::{L10n, Lang};
use crate::prefs::{self, ThemePref};
use crate::smc::Smc;
use crate::worker::{Command, Worker};

use theme::{FONT_BODY, FONT_MICRO, FONT_STAT, FONT_TITLE, Palette};

pub struct FanControlApp {
    lang: Lang,
    theme_pref: ThemePref,
    worker: Worker,
    simulate: bool,
    machine_line: String,
    slider_pct: HashMap<usize, f64>,
    pending_slider: HashMap<usize, (f64, Instant)>,
    login_enabled: bool,
    last_theme_check: Instant,
    system_dark: bool,
}

impl FanControlApp {
    pub fn new(simulate: bool) -> Self {
        let (theme_pref, lang) = prefs::load();
        // Dev-only override so the capture harness can render both themes.
        let theme_pref = match std::env::var("FC_THEME").ok().as_deref() {
            Some("dark") => ThemePref::Dark,
            Some("light") => ThemePref::Light,
            _ => theme_pref,
        };
        let lang = lang.unwrap_or_else(Lang::detect);
        let system_dark = prefs::system_prefers_dark();

        let model = Smc::model_name().unwrap_or_default();
        let cpu = Smc::cpu_name().unwrap_or_default();
        let mut parts: Vec<&str> = Vec::new();
        if !model.is_empty() {
            parts.push(model.as_str());
        }
        if !cpu.is_empty() {
            parts.push(cpu.as_str());
        }

        let login_enabled = if simulate {
            false
        } else {
            control::login_item_enabled("Fan Control")
        };

        Self {
            lang,
            theme_pref,
            worker: Worker::spawn(simulate),
            simulate,
            machine_line: parts.join("  ·  "),
            slider_pct: HashMap::new(),
            pending_slider: HashMap::new(),
            login_enabled,
            last_theme_check: Instant::now(),
            system_dark,
        }
    }

    fn l10n(&self) -> L10n {
        L10n(self.lang)
    }

    fn send(&self, cmd: Command) {
        let _ = self.worker.cmd_tx.send(cmd);
    }
}

impl eframe::App for FanControlApp {
    fn ui(&mut self, root_ui: &mut egui::Ui, _frame: &mut eframe::Frame) {
        let ctx = root_ui.ctx().clone();
        ctx.request_repaint_after(Duration::from_millis(500));

        if self.theme_pref == ThemePref::System
            && self.last_theme_check.elapsed() > Duration::from_secs(10)
        {
            self.system_dark = prefs::system_prefers_dark();
            self.last_theme_check = Instant::now();
        }
        let pal = theme::palette(self.theme_pref, self.system_dark);
        theme::apply(&ctx, pal);

        let snap: SystemSnapshot = self
            .worker
            .snapshot
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default();
        let l = self.l10n();

        egui::CentralPanel::default()
            .frame(egui::Frame::new().fill(pal.bg).inner_margin(egui::Margin::same(20)))
            .show(root_ui, |ui| {
                egui::ScrollArea::vertical()
                    .auto_shrink(false)
                    .show(ui, |ui| {
                        self.header(ui, &pal, &l);
                        ui.add_space(18.0);
                        self.stat_strip(ui, &pal, &l, &snap);
                        ui.add_space(14.0);
                        self.fans(ui, &pal, &l, &snap);
                        ui.add_space(14.0);
                        self.sensors(ui, &pal, &l, &snap);
                        ui.add_space(20.0);
                        self.footer(ui, &pal, &l, &snap);
                    });
            });
    }
}

// MARK: Sections

impl FanControlApp {
    fn header(&mut self, ui: &mut egui::Ui, pal: &Palette, l: &L10n) {
        ui.horizontal(|ui| {
            // Mark: ring + three blades.
            let (rect, _) = ui.allocate_exact_size(vec2(22.0, 22.0), Sense::hover());
            let p = ui.painter_at(rect);
            let c = rect.center();
            p.circle_stroke(c, 8.5, Stroke::new(1.8, pal.accent));
            for k in 0..3 {
                let a = (-90.0_f32 + (k * 120) as f32).to_radians();
                p.line_segment(
                    [c, egui::pos2(c.x + 7.5 * a.cos(), c.y + 7.5 * a.sin())],
                    Stroke::new(1.8, pal.accent),
                );
            }

            ui.vertical(|ui| {
                ui.add_space(0.5);
                ui.label(
                    RichText::new(l.app_title())
                        .size(FONT_TITLE)
                        .color(pal.text),
                );
                if !self.machine_line.is_empty() {
                    ui.label(
                        RichText::new(&self.machine_line)
                            .size(FONT_MICRO)
                            .color(pal.text_tertiary),
                    );
                }
            });

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if widgets::pill(ui, self.theme_pref.label(), pal).clicked() {
                    self.theme_pref = self.theme_pref.next();
                    prefs::save(self.theme_pref, Some(self.lang));
                }
                if widgets::pill(ui, self.lang.other().label(), pal).clicked() {
                    self.lang = self.lang.other();
                    prefs::save(self.theme_pref, Some(self.lang));
                }
            });
        });
    }

    /// Three-up stat strip inside one card, divided by hairlines.
    fn stat_strip(
        &mut self,
        ui: &mut egui::Ui,
        pal: &Palette,
        l: &L10n,
        snap: &SystemSnapshot,
    ) {
        theme::card(pal).show(ui, |ui| {
            let sep = 18.0;
            let w = (ui.available_width() - 2.0 * (1.0 + 2.0 * sep)) / 3.0;
            let temp = snap.max_temp;
            ui.horizontal(|ui| {
                stat(ui, pal, w, l.stat_cpu(), &format!("{:.0}%", snap.cpu_usage),
                     theme::load_color(snap.cpu_usage, *pal));
                ui.add_space(sep);
                widgets::vline(ui, pal, 38.0);
                ui.add_space(sep);
                stat(ui, pal, w, l.stat_memory(), &format!("{:.0}%", snap.mem_usage),
                     theme::load_color(snap.mem_usage, *pal));
                ui.add_space(sep);
                widgets::vline(ui, pal, 38.0);
                ui.add_space(sep);
                stat(ui, pal, w, l.stat_max_temp(),
                     &if temp > 0.0 { format!("{temp:.0}°") } else { "—".into() },
                     theme::thermal_color(temp));
            });
        });
    }

    fn fans(&mut self, ui: &mut egui::Ui, pal: &Palette, l: &L10n, snap: &SystemSnapshot) {
        theme::card(pal).show(ui, |ui| {
            ui.label(
                RichText::new(l.section_fans().to_uppercase())
                    .size(FONT_MICRO)
                    .color(pal.text_tertiary),
            );
            ui.add_space(12.0);

            if snap.fans.is_empty() {
                let msg = if snap.connected {
                    match self.lang {
                        Lang::Zh => "未检测到风扇",
                        Lang::En => "No fans detected",
                    }
                } else {
                    match self.lang {
                        Lang::Zh => "正在连接 SMC…",
                        Lang::En => "Connecting to SMC…",
                    }
                };
                ui.allocate_ui_with_layout(
                    vec2(ui.available_width(), 120.0),
                    Layout::centered_and_justified(egui::Direction::TopDown),
                    |ui| {
                        ui.label(RichText::new(msg).size(FONT_BODY).color(pal.text_secondary));
                    },
                );
                return;
            }

            // Cap the per-fan column so a single fan doesn't stretch across the
            // whole card; center the resulting group.
            let n = snap.fans.len();
            let gap = 24.0;
            let max_col = 260.0;
            let avail = ui.available_width();
            let col_w = ((avail - gap * (n - 1) as f32) / n as f32).min(max_col);
            let total = col_w * n as f32 + gap * (n - 1) as f32;
            let pad = ((avail - total) / 2.0).max(0.0);

            ui.horizontal_top(|ui| {
                ui.add_space(pad);
                for (i, fan) in snap.fans.iter().enumerate() {
                    if i > 0 {
                        ui.add_space(gap);
                    }
                    self.fan_column(ui, pal, l, fan, col_w);
                }
                ui.add_space(pad);
            });
        });
    }

    fn fan_column(
        &mut self,
        ui: &mut egui::Ui,
        pal: &Palette,
        l: &L10n,
        fan: &crate::hw::FanState,
        width: f32,
    ) {
        let mode_idx = match fan.mode {
            FanMode::System => 0,
            FanMode::Performance => 1,
            FanMode::Manual => 2,
        };
        let range = fan.max_rpm - fan.min_rpm;
        let target_pct = if range > 0.0 {
            ((fan.target_rpm - fan.min_rpm) / range * 100.0).clamp(0.0, 100.0)
        } else {
            0.0
        };
        // A spun-down fan (common on Apple Silicon when cool) reads 0 rpm — show
        // an explicit state instead of a bare "0", which looks like a fault.
        let stopped = fan.actual_rpm < 1.0;

        ui.allocate_ui_with_layout(
            vec2(width, 0.0),
            Layout::top_down(Align::Center),
            |ui| {
                ui.set_width(width);
                widgets::Dial {
                    size: width.min(180.0),
                    percent: if stopped { 0.0 } else { fan.speed_percent() as f32 },
                    target_percent: if stopped { None } else { Some(target_pct as f32) },
                    color: pal.accent,
                    value: &widgets::thousands(fan.actual_rpm),
                    unit: "RPM",
                    stopped: if stopped {
                        Some((l.fan_stopped(), l.fan_passive()))
                    } else {
                        None
                    },
                    pal: *pal,
                }
                .show(ui);

                ui.add_space(8.0);
                ui.label(
                    RichText::new(
                        fan.smc_name
                            .clone()
                            .unwrap_or_else(|| l.fan_fallback_name(fan.id)),
                    )
                    .size(FONT_BODY)
                    .color(pal.text),
                );
                ui.label(
                    RichText::new(format!(
                        "{} {}–{}",
                        l.rpm_range(),
                        widgets::thousands(fan.min_rpm),
                        widgets::thousands(fan.max_rpm)
                    ))
                    .size(FONT_MICRO)
                    .color(pal.text_tertiary),
                );

                ui.add_space(12.0);
                let options = [l.mode_system(), l.mode_performance(), l.mode_manual()];
                let seg = widgets::Segmented {
                    id: ui.scope_id().with(("fan_mode", fan.id)),
                    options: &options,
                    selected: mode_idx,
                    pal: *pal,
                };
                if let Some(idx) = seg.show(ui) {
                    let mode = match idx {
                        0 => FanMode::System,
                        1 => FanMode::Performance,
                        _ => FanMode::Manual,
                    };
                    self.send(Command::SetMode { fan: fan.id, mode });
                }

                if mode_idx == 2 && range > 0.0 {
                    ui.add_space(10.0);
                    let live = self
                        .pending_slider
                        .get(&fan.id)
                        .filter(|(_, t)| t.elapsed() < Duration::from_secs(4))
                        .map(|(v, _)| *v)
                        .unwrap_or(target_pct);
                    let mut v = *self.slider_pct.get(&fan.id).unwrap_or(&live);
                    ui.scope(|ui| {
                        let vis = ui.visuals_mut();
                        vis.selection.bg_fill = pal.accent;
                        vis.widgets.inactive.bg_fill = pal.track;
                        vis.widgets.hovered.bg_fill = pal.track;
                        vis.widgets.active.bg_fill = pal.accent;
                        let slider = egui::Slider::new(&mut v, 0.0..=100.0)
                            .show_value(false)
                            .custom_formatter(|v, _| {
                                widgets::thousands(fan.min_rpm + range * v / 100.0)
                            });
                        let resp = ui.add_sized([width, 16.0], slider);
                        self.slider_pct.insert(fan.id, v);
                        if resp.drag_stopped() {
                            let rpm = fan.min_rpm + range * v / 100.0;
                            self.send(Command::SetSpeed { fan: fan.id, rpm });
                            self.pending_slider.insert(fan.id, (v, Instant::now()));
                        }
                    });
                    ui.label(
                        RichText::new(l.manual_hint())
                            .size(FONT_MICRO)
                            .color(pal.text_tertiary),
                    );
                }
            },
        );
    }

    /// Borderless sensor table: value over label, hairlines between columns.
    fn sensors(&mut self, ui: &mut egui::Ui, pal: &Palette, l: &L10n, snap: &SystemSnapshot) {
        if snap.sensors.is_empty() {
            return;
        }
        theme::card(pal).show(ui, |ui| {
            ui.label(
                RichText::new(l.section_temperature().to_uppercase())
                    .size(FONT_MICRO)
                    .color(pal.text_tertiary),
            );
            ui.add_space(12.0);

            let cols = 4usize;
            let gap = 16.0;
            let row_h = 36.0;
            let cell_w = (ui.available_width() - (cols - 1) as f32 * (1.0 + 2.0 * gap)) / cols as f32;

            let mut idx = 0;
            while idx < snap.sensors.len() {
                ui.horizontal(|ui| {
                    for c in 0..cols {
                        match snap.sensors.get(idx) {
                            Some(s) => {
                                ui.allocate_ui_with_layout(
                                    vec2(cell_w, row_h),
                                    Layout::top_down(Align::LEFT),
                                    |ui| {
                                        ui.set_width(cell_w);
                                        ui.set_min_height(row_h);
                                        ui.label(
                                            RichText::new(format!("{:.0}°", s.value))
                                                .size(17.0)
                                                .color(theme::thermal_color(s.value)),
                                        );
                                        ui.add_space(1.0);
                                        ui.label(
                                            RichText::new(l.sensor_name(s.name))
                                                .size(FONT_MICRO)
                                                .color(pal.text_secondary),
                                        );
                                    },
                                );
                            }
                            None => {
                                ui.allocate_exact_size(vec2(cell_w, row_h), Sense::hover());
                            }
                        }
                        idx += 1;
                        if c < cols - 1 {
                            ui.add_space(gap);
                            widgets::vline(ui, pal, 28.0);
                            ui.add_space(gap);
                        }
                    }
                });
                ui.add_space(12.0);
            }
        });
    }

    fn footer(&mut self, ui: &mut egui::Ui, pal: &Palette, l: &L10n, snap: &SystemSnapshot) {
        ui.horizontal(|ui| {
            widgets::dot(ui, if snap.connected { pal.good } else { pal.danger });
            ui.label(
                RichText::new(if snap.connected { l.connected() } else { l.disconnected() })
                    .size(FONT_MICRO)
                    .color(pal.text_secondary),
            );
            ui.label(
                RichText::new(format!("· {}", l.refresh_hint()))
                    .size(FONT_MICRO)
                    .color(pal.text_tertiary),
            );

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if !self.simulate {
                    let label = format!(
                        "{} {}",
                        l.launch_at_login(),
                        if self.login_enabled { "·" } else { "○" }
                    );
                    if widgets::pill(ui, &label, pal).clicked() {
                        self.login_enabled = !self.login_enabled;
                        if !control::set_login_item(self.login_enabled, "Fan Control") {
                            self.login_enabled = !self.login_enabled;
                        }
                    }
                }
                if self.simulate {
                    ui.label(
                        RichText::new(l.sim_badge())
                            .size(FONT_MICRO)
                            .color(pal.accent),
                    );
                }
            });
        });
    }
}

/// One stat cell: micro label above a large colored readout. A fixed height
/// keeps every cell the same size so the row's cross-alignment is uniform.
fn stat(ui: &mut egui::Ui, pal: &Palette, w: f32, label: &str, value: &str, color: egui::Color32) {
    const H: f32 = 48.0;
    ui.allocate_ui_with_layout(vec2(w, H), Layout::top_down(Align::LEFT), |ui| {
        ui.set_width(w);
        ui.set_min_height(H);
        ui.label(RichText::new(label).size(FONT_MICRO).color(pal.text_tertiary));
        ui.add_space(3.0);
        ui.label(RichText::new(value).size(FONT_STAT).color(color));
    });
}
