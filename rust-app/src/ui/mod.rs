//! Root UI: dashboard layout — header, typographic stat rail, fan panels
//! with circular gauges, sensor chip grid and a status footer.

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
            .frame(egui::Frame::new().fill(pal.bg).inner_margin(egui::Margin::same(16)))
            .show(root_ui, |ui| {
                egui::ScrollArea::vertical().auto_shrink(false).show(ui, |ui| {
                    self.header(ui, &pal, &l);
                    ui.add_space(14.0);
                    self.stat_rail(ui, &pal, &l, &snapshot);
                    ui.add_space(16.0);
                    section_header(ui, &l.section_fans().to_uppercase(), &pal);
                    ui.add_space(8.0);
                    self.fan_panels(ui, &pal, &l, &snapshot);
                    ui.add_space(16.0);
                    section_header(ui, &l.section_temperature().to_uppercase(), &pal);
                    ui.add_space(8.0);
                    self.sensor_grid(ui, &pal, &l, &snapshot);
                    ui.add_space(16.0);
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
                            .size(10.5)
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

    fn stat_rail(
        &mut self,
        ui: &mut egui::Ui,
        pal: &theme::Palette,
        l: &L10n,
        snap: &SystemSnapshot,
    ) {
        let cpu = snap.cpu_usage;
        let mem = snap.mem_usage;
        let temp = snap.max_temp;
        let mut rail = |ui: &mut egui::Ui, label: &str, value: String, color: egui::Color32| {
            ui.vertical(|ui| {
                ui.label(RichText::new(label.to_uppercase()).size(9.5).color(pal.text_tertiary));
                ui.label(RichText::new(value).size(24.0).strong().color(color));
            });
        };
        ui.horizontal(|ui| {
            rail(ui, l.stat_cpu(), format!("{cpu:.0}%"), theme::load_color(cpu, *pal));
            vline(ui, pal);
            rail(ui, l.stat_memory(), format!("{mem:.0}%"), theme::load_color(mem, *pal));
            vline(ui, pal);
            rail(
                ui,
                l.stat_max_temp(),
                if temp > 0.0 { format!("{temp:.0}°") } else { "—".into() },
                theme::thermal_color(temp),
            );
            vline(ui, pal);
            // Fill the rest with a subtle note about the primary sensor.
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                if let Some(name) = snap.max_temp_name {
                    ui.label(
                        RichText::new(l.sensor_name(name))
                            .size(10.5)
                            .color(pal.text_tertiary),
                    );
                }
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
            ui.label(RichText::new(msg).size(12.5).color(pal.text_secondary));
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
                .corner_radius(egui::CornerRadius::same(14))
                .stroke(Stroke::new(1.0, pal.hairline))
                .inner_margin(egui::Margin::same(14))
                .show(ui, |ui| {
                    ui.horizontal(|ui| {
                        // Gauge: actual speed arc + target sub-label.
                        let sub = if fan.mode == FanMode::Performance {
                            Some(l.mode_performance())
                        } else if fan.mode == FanMode::Manual {
                            Some(l.mode_manual())
                        } else {
                            None
                        };
                        widgets::Gauge {
                            size: 104.0,
                            percent: actual_pct as f32,
                            color: pal.accent,
                            value_text: &widgets::fmt_rpm(fan.actual_rpm),
                            unit_text: "RPM",
                            sub_text: sub,
                            pal: *pal,
                        }
                        .show(ui);

                        ui.add_space(10.0);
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
                                .size(10.5)
                                .color(pal.text_tertiary),
                            );
                            ui.add_space(8.0);

                            let options = [
                                l.mode_system(),
                                l.mode_performance(),
                                l.mode_manual(),
                            ];
                            let avail = ui.available_width().min(280.0);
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
                                ui.add_space(4.0);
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
            ui.add_space(8.0);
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
        let cells: Vec<(String, String, egui::Color32)> = snap
            .sensors
            .iter()
            .enumerate()
            .map(|(i, s)| {
                (
                    format!("{:.0}°", s.value),
                    l.sensor_name(s.name).to_string(),
                    theme::thermal_color(s.value),
                )
            })
            .collect();

        egui::Grid::new("sensor_grid")
            .num_columns(4)
            .spacing([8.0, 8.0])
            .show(ui, |ui| {
                let mut row = 0;
                for (i, (value, label, color)) in cells.iter().enumerate() {
                    widgets::TempChip {
                        value_text: value,
                        label_text: label,
                        color: *color,
                        pal: *pal,
                        hot: i == 0,
                    }
                    .show(ui);
                    row += 1;
                    if row == 4 {
                        ui.end_row();
                        row = 0;
                    }
                }
                // Pad the final row so chips keep a consistent width.
                while row != 0 && row < 4 {
                    ui.allocate_space(vec2(ui.available_width() / 4.0 - 8.0, 46.0));
                    row += 1;
                    if row == 4 {
                        ui.end_row();
                    }
                }
            });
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
                painter.rect_filled(rect, 9.0, pal.accent.gamma_multiply(0.25));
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

fn section_header(ui: &mut egui::Ui, text: &str, pal: &theme::Palette) {
    ui.horizontal(|ui| {
        ui.label(RichText::new(text).size(11.0).color(pal.text_tertiary));
        let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 1.0), Sense::hover());
        ui.painter().rect_filled(rect, 0.5, pal.hairline);
    });
}

fn vline(ui: &mut egui::Ui, pal: &theme::Palette) {
    let (rect, _) = ui.allocate_exact_size(vec2(1.0, 30.0), Sense::hover());
    ui.painter().rect_filled(rect, 0.5, pal.hairline);
}
