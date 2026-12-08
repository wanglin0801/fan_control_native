//! Root UI — "thermal instrument" dashboard: header, hero thermal readout
//! with ramp strip, fan dial panels, sensor cells and a status footer.

pub mod theme;
pub mod widgets;

use std::collections::HashMap;
use std::time::{Duration, Instant};

use egui::{Align, Align2, FontId, Layout, Pos2, RichText, Sense, Stroke, Vec2, vec2};

use crate::control;
use crate::hw::{FanMode, SystemSnapshot};
use crate::l10n::{L10n, Lang};
use crate::prefs::{self, ThemePref};
use crate::worker::{Command, Worker};
use crate::smc::Smc;

pub struct FanControlApp {
    lang: Lang,
    theme_pref: ThemePref,
    worker: Worker,
    simulate: bool,
    machine_line: String,
    /// Manual slider state per fan (percent).
    slider_pct: HashMap<usize, f64>,
    /// Recently committed slider values, shown until the next poll catches up.
    pending_slider: HashMap<usize, (f64, Instant)>,
    login_enabled: bool,
    last_login_check: Instant,
    last_theme_check: Instant,
    system_dark: bool,
}

impl FanControlApp {
    pub fn new(simulate: bool) -> Self {
        let (theme_pref, lang) = prefs::load();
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
        let machine_line = parts.join("  ·  ");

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
            machine_line,
            slider_pct: HashMap::new(),
            pending_slider: HashMap::new(),
            login_enabled,
            last_login_check: Instant::now(),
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

        // Resolve theme (re-probe system appearance every 10 s when on AUTO).
        if self.theme_pref == ThemePref::System
            && self.last_theme_check.elapsed() > Duration::from_secs(10)
        {
            self.system_dark = prefs::system_prefers_dark();
            self.last_theme_check = Instant::now();
        }
        let pal = theme::palette(self.theme_pref, self.system_dark);
        theme::apply(&ctx, pal);

        let snapshot: SystemSnapshot = self
            .worker
            .snapshot
            .lock()
            .map(|g| g.clone())
            .unwrap_or_default();
        let l = self.l10n();

        egui::CentralPanel::default()
            .frame(egui::Frame::new().fill(pal.bg).inner_margin(egui::Margin::same(18)))
            .show(root_ui, |ui| {
                egui::ScrollArea::vertical().auto_shrink(false).show(ui, |ui| {
                    self.header(ui, &pal, &l);
                    ui.add_space(16.0);
                    self.hero(ui, &pal, &l, &snapshot);
                    ui.add_space(18.0);
                    section_header(ui, &l.section_fans().to_uppercase(), &pal);
                    ui.add_space(10.0);
                    self.fan_panels(ui, &pal, &l, &snapshot);
                    ui.add_space(18.0);
                    section_header(ui, &l.section_temperature().to_uppercase(), &pal);
                    ui.add_space(10.0);
                    self.sensor_grid(ui, &pal, &l, &snapshot);
                    ui.add_space(18.0);
                    self.footer(ui, &pal, &l, &snapshot);
                });
            });
    }
}

// MARK: Sections

impl FanControlApp {
    fn header(&mut self, ui: &mut egui::Ui, pal: &theme::Palette, l: &L10n) {
        ui.horizontal(|ui| {
            // Logo mark: ring + three blades.
            let (rect, _) = ui.allocate_exact_size(vec2(26.0, 26.0), Sense::hover());
            let painter = ui.painter_at(rect);
            let c = rect.center();
            painter.circle_stroke(c, 9.5, Stroke::new(2.2, pal.accent));
            for k in 0..3 {
                let a = -90.0_f32 + (k * 120) as f32;
                let (cos, sin) = (a.to_radians().cos(), a.to_radians().sin());
                painter.line_segment(
                    [Pos2::new(c.x, c.y), Pos2::new(c.x + 8.5 * cos, c.y + 8.5 * sin)],
                    Stroke::new(2.2, pal.accent),
                );
            }

            ui.vertical(|ui| {
                ui.label(RichText::new(l.app_title()).size(16.5).strong().color(pal.text));
                if !self.machine_line.is_empty() {
                    ui.label(
                        RichText::new(&self.machine_line)
                            .size(10.0)
                            .color(pal.text_tertiary),
                    );
                }
            });

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                // Theme toggle.
                if widgets::ghost_button(ui, self.theme_pref.label(), pal).clicked() {
                    self.theme_pref = self.theme_pref.next();
                    prefs::save(self.theme_pref, Some(self.lang));
                }
                // Language toggle.
                if widgets::ghost_button(ui, self.lang.other().label(), pal).clicked() {
                    self.lang = self.lang.other();
                    prefs::save(self.theme_pref, Some(self.lang));
                }
            });
        });
    }

    /// Hero card: the machine's thermal state at a glance — a giant
    /// monospace peak temperature over the signature ramp strip, with
    /// CPU / memory load meters on the right.
    fn hero(&mut self, ui: &mut egui::Ui, pal: &theme::Palette, l: &L10n, snap: &SystemSnapshot) {
        egui::Frame::new()
            .fill(pal.panel)
            .corner_radius(egui::CornerRadius::same(16))
            .stroke(Stroke::new(1.0, pal.hairline))
            .shadow(egui::Shadow {
                offset: [0, 6],
                blur: 24,
                spread: 0,
                color: egui::Color32::from_black_alpha(26),
            })
            .inner_margin(egui::Margin::same(18))
            .show(ui, |ui| {
                let t = snap.max_temp;
                ui.horizontal(|ui| {
                    ui.vertical(|ui| {
                        widgets::micro_label(ui, l.stat_max_temp(), pal);
                        ui.add_space(2.0);
                        ui.horizontal(|ui| {
                            let big = if t > 0.0 {
                                format!("{t:.0}")
                            } else {
                                "—".to_string()
                            };
                            ui.label(
                                RichText::new(big)
                                    .font(FontId::monospace(44.0))
                                    .strong()
                                    .color(theme::thermal_color(t)),
                            );
                            ui.add_space(2.0);
                            ui.label(
                                RichText::new("°C")
                                    .font(FontId::monospace(16.0))
                                    .color(pal.text_secondary),
                            );
                        });
                        ui.add_space(7.0);
                        widgets::thermal_strip(ui, 190.0, t, pal);
                        ui.add_space(5.0);
                        if let Some(name) = snap.max_temp_name {
                            ui.label(
                                RichText::new(l.sensor_name(name))
                                    .size(10.0)
                                    .color(pal.text_tertiary),
                            );
                        }
                    });

                    ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                        ui.vertical(|ui| {
                            widgets::meter(
                                ui,
                                200.0,
                                l.stat_cpu(),
                                &format!("{:.0}%", snap.cpu_usage),
                                snap.cpu_usage,
                                theme::load_color(snap.cpu_usage, *pal),
                                pal,
                            );
                            ui.add_space(12.0);
                            widgets::meter(
                                ui,
                                200.0,
                                l.stat_memory(),
                                &format!("{:.0}%", snap.mem_usage),
                                snap.mem_usage,
                                theme::load_color(snap.mem_usage, *pal),
                                pal,
                            );
                        });
                    });
                });
            });
    }

    fn fan_panels(
        &mut self,
        ui: &mut egui::Ui,
        pal: &theme::Palette,
        l: &L10n,
        snap: &SystemSnapshot,
    ) {
        if snap.fans.is_empty() {
            let msg = if snap.connected {
                match self.lang {
                    Lang::Zh => "未检测到风扇",
                    Lang::En => "No fans detected",
                }
            } else {
                match self.lang {
                    Lang::Zh => "等待 SMC 连接…",
                    Lang::En => "Waiting for SMC…",
                }
            };
            ui.vertical(|ui| {
                ui.set_min_height(80.0);
                ui.with_layout(Layout::top_down_justified(Align::Center), |ui| {
                    ui.add_space(24.0);
                    ui.label(RichText::new(msg).size(12.5).color(pal.text_secondary));
                });
            });
            return;
        }

        for fan in &snap.fans {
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
            let actual_pct = fan.speed_percent();

            egui::Frame::new()
                .fill(pal.panel)
                .corner_radius(egui::CornerRadius::same(16))
                .stroke(Stroke::new(1.0, pal.hairline))
                .inner_margin(egui::Margin::same(16))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        // Dial: tick ring + value arc + target notch.
                        let sub = if fan.mode == FanMode::Performance {
                            Some(l.mode_performance())
                        } else if fan.mode == FanMode::Manual {
                            Some(l.mode_manual())
                        } else {
                            None
                        };
                        widgets::Gauge {
                            size: 118.0,
                            percent: actual_pct as f32,
                            target_percent: Some(target_pct as f32),
                            color: pal.accent,
                            value_text: &widgets::fmt_rpm(fan.actual_rpm),
                            unit_text: "RPM",
                            sub_text: sub,
                            pal: *pal,
                        }
                        .show(ui);

                        ui.add_space(14.0);
                        ui.vertical(|ui| {
                            let name = fan
                                .smc_name
                                .clone()
                                .unwrap_or_else(|| l.fan_fallback_name(fan.id));
                            ui.label(RichText::new(name).size(13.5).strong().color(pal.text));
                            ui.label(
                                RichText::new(format!(
                                    "{} {}–{} RPM",
                                    l.rpm_range(),
                                    widgets::fmt_rpm(fan.min_rpm),
                                    widgets::fmt_rpm(fan.max_rpm)
                                ))
                                .size(10.0)
                                .color(pal.text_tertiary),
                            );
                            ui.add_space(9.0);

                            let options = [
                                l.mode_system(),
                                l.mode_performance(),
                                l.mode_manual(),
                            ];
                            let avail = ui.available_width().min(300.0);
                            let seg = widgets::Segmented {
                                options: &options,
                                selected: mode_idx,
                                pal: *pal,
                                width: avail,
                            };
                            if let Some(idx) = seg.show(ui) {
                                let mode = match idx {
                                    0 => FanMode::System,
                                    1 => FanMode::Performance,
                                    _ => FanMode::Manual,
                                };
                                self.send(Command::SetMode { fan: fan.id, mode });
                            }

                            // Manual slider only in manual mode.
                            if mode_idx == 2 && range > 0.0 {
                                ui.add_space(6.0);
                                let live = self
                                    .pending_slider
                                    .get(&fan.id)
                                    .filter(|(_, t)| t.elapsed() < Duration::from_secs(4))
                                    .map(|(v, _)| *v)
                                    .unwrap_or(target_pct);
                                let mut v = *self.slider_pct.get(&fan.id).unwrap_or(&live);
                                let slider = egui::Slider::new(&mut v, 0.0..=100.0)
                                    .show_value(false)
                                    .custom_formatter(|v, _| {
                                        let rpm = fan.min_rpm + range * v / 100.0;
                                        widgets::fmt_rpm(rpm)
                                    });
                                ui.visuals_mut().extreme_bg_color = pal.track;
                                ui.visuals_mut().widgets.inactive.fg_stroke =
                                    Stroke::new(1.0, pal.accent);
                                let resp = ui.add_sized([avail, 18.0], slider);
                                self.slider_pct.insert(fan.id, v);
                                let release = resp.drag_stopped();
                                if release {
                                    let rpm = fan.min_rpm + range * v / 100.0;
                                    self.send(Command::SetSpeed { fan: fan.id, rpm });
                                    self.pending_slider
                                        .insert(fan.id, (v, Instant::now()));
                                }
                                ui.label(
                                    RichText::new(l.manual_hint())
                                        .size(9.5)
                                        .color(pal.text_tertiary),
                                );
                            }
                        });
                    });
                });
            ui.add_space(10.0);
        }
    }

    fn sensor_grid(
        &mut self,
        ui: &mut egui::Ui,
        pal: &theme::Palette,
        l: &L10n,
        snap: &SystemSnapshot,
    ) {
        if snap.sensors.is_empty() {
            return;
        }
        let cells: Vec<(String, String, egui::Color32, f64)> = snap
            .sensors
            .iter()
            .map(|s| {
                (
                    format!("{:.0}°", s.value),
                    l.sensor_name(s.name).to_string(),
                    theme::thermal_color(s.value),
                    s.value,
                )
            })
            .collect();

        // Hand-rolled rows of four — deterministic cell widths regardless
        // of how many sensors are present.
        let gap = 10.0;
        let cell_w = (ui.available_width() - 3.0 * gap) / 4.0;
        let mut idx = 0;
        while idx < cells.len() {
            ui.horizontal(|ui| {
                for col in 0..4 {
                    match cells.get(idx) {
                        Some((value, label, color, temp)) => widgets::SensorCell {
                            value_text: value,
                            label_text: label,
                            color: *color,
                            temp: *temp,
                            pal: *pal,
                        }
                        .show(ui, cell_w),
                        None => {
                            ui.allocate_exact_size(vec2(cell_w, 56.0), Sense::hover());
                        }
                    }
                    idx += 1;
                    if col < 3 {
                        ui.add_space(gap);
                    }
                }
            });
            ui.add_space(gap);
        }
    }

    fn footer(
        &mut self,
        ui: &mut egui::Ui,
        pal: &theme::Palette,
        l: &L10n,
        snap: &SystemSnapshot,
    ) {
        ui.horizontal(|ui| {
            widgets::status_dot(ui, if snap.connected { pal.good } else { pal.danger });
            ui.label(
                RichText::new(if snap.connected { l.connected() } else { l.disconnected() })
                    .size(10.5)
                    .color(pal.text_secondary),
            );
            ui.label(
                RichText::new(format!("· {}", l.refresh_hint()))
                    .size(10.5)
                    .color(pal.text_tertiary),
            );

            if self.simulate {
                let (rect, _) = ui.allocate_exact_size(
                    vec2(l.sim_badge().len() as f32 * 7.0 + 16.0, 18.0),
                    Sense::hover(),
                );
                let painter = ui.painter_at(rect);
                painter.rect_filled(rect, 9.0, pal.accent.gamma_multiply(0.16));
                painter.text(
                    rect.center(),
                    Align2::CENTER_CENTER,
                    l.sim_badge(),
                    FontId::proportional(9.5),
                    pal.accent,
                );
            }

            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                let label = if self.login_enabled {
                    format!("{} ✓", l.launch_at_login())
                } else {
                    format!("{} ✗", l.launch_at_login())
                };
                if !self.simulate && widgets::ghost_button(ui, &label, pal).clicked() {
                    self.login_enabled = !self.login_enabled;
                    if !control::set_login_item(self.login_enabled, "Fan Control") {
                        self.login_enabled = !self.login_enabled;
                    }
                    self.last_login_check = Instant::now();
                }
            });
        });
    }
}

// MARK: Small helpers

/// Engraved section caption: short accent dash, caption, hairline rule.
fn section_header(ui: &mut egui::Ui, text: &str, pal: &theme::Palette) {
    ui.horizontal(|ui| {
        let (rect, _) = ui.allocate_exact_size(vec2(10.0, 3.0), Sense::hover());
        ui.painter().rect_filled(rect, 1.5, pal.accent);
        ui.add_space(3.0);
        ui.label(RichText::new(text).size(10.0).strong().color(pal.text_tertiary));
        let (rest, _) = ui.allocate_exact_size(vec2(ui.available_width(), 1.0), Sense::hover());
        ui.painter().rect_filled(rest, 0.5, pal.hairline);
    });
}
