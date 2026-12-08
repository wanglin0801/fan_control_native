//! Custom painted widgets — instrument-panel building blocks: dial gauge
//! with tick ring and target notch, segmented mode control, sensor cells
//! with thermal bars, meters and small shared bits.

use egui::{
    Align, Align2, Color32, FontId, Layout, Pos2, Rect, Response, RichText, Sense, Shape, Stroke,
    Vec2, vec2,
};

use super::theme::{self, Palette};

fn deg2rad(deg: f32) -> f32 {
    deg.to_radians()
}

/// Points along an arc (screen coords, y grows downward: 90° = down).
fn arc_points(center: Pos2, radius: f32, start_deg: f32, end_deg: f32, steps: usize) -> Vec<Pos2> {
    (0..=steps)
        .map(|i| {
            let a = deg2rad(start_deg + (end_deg - start_deg) * i as f32 / steps as f32);
            Pos2::new(center.x + radius * a.cos(), center.y + radius * a.sin())
        })
        .collect()
}

/// Micro label: tiny, bold, quiet — the "engraved" instrument caption.
pub fn micro_label(ui: &mut egui::Ui, text: &str, pal: &Palette) {
    ui.label(
        RichText::new(text.to_uppercase())
            .size(9.5)
            .strong()
            .color(pal.text_tertiary),
    );
}

/// Instrument dial: 270° sweep, tick ring, haloed value arc with rounded
/// caps, an optional target notch and a monospace RPM readout in the core.
pub struct Gauge<'a> {
    pub size: f32,
    pub percent: f32,
    /// Target position (0-100), drawn as a thin notch on the dial.
    pub target_percent: Option<f32>,
    pub color: Color32,
    pub value_text: &'a str,
    pub unit_text: &'a str,
    pub sub_text: Option<&'a str>,
    pub pal: Palette,
}

impl Gauge<'_> {
    pub fn show(&self, ui: &mut egui::Ui) {
        let (rect, _) = ui.allocate_exact_size(Vec2::splat(self.size), Sense::hover());
        let painter = ui.painter_at(rect);
        let center = rect.center();
        let radius = self.size / 2.0 - 12.0;
        let thickness = 8.0;
        let start = 135.0;
        let sweep = 270.0;

        // Tick ring: 25 minor ticks, majors every quarter.
        for i in 0..=25 {
            let ang = start + sweep * i as f32 / 25.0;
            let major = i % 5 == 0;
            let r_out = radius + 7.0;
            let r_in = r_out - if major { 5.5 } else { 2.5 };
            let (cos, sin) = (deg2rad(ang).cos(), deg2rad(ang).sin());
            painter.line_segment(
                [
                    Pos2::new(center.x + r_in * cos, center.y + r_in * sin),
                    Pos2::new(center.x + r_out * cos, center.y + r_out * sin),
                ],
                Stroke::new(if major { 1.5 } else { 1.0 },
                    if major { self.pal.text_tertiary } else { self.pal.hairline }),
            );
        }

        // Dial track.
        painter.add(Shape::line(
            arc_points(center, radius, start, start + sweep, 72),
            Stroke::new(thickness, self.pal.track),
        ));

        // Target notch — a machined marker under the value arc.
        if let Some(tp) = self.target_percent {
            let tp = tp.clamp(0.0, 100.0);
            let ang = deg2rad(start + sweep * tp / 100.0);
            let (cos, sin) = (ang.cos(), ang.sin());
            painter.line_segment(
                [
                    Pos2::new(center.x + (radius - 6.0) * cos, center.y + (radius - 6.0) * sin),
                    Pos2::new(center.x + (radius + 6.0) * cos, center.y + (radius + 6.0) * sin),
                ],
                Stroke::new(1.8, self.pal.text.gamma_multiply(0.85)),
            );
        }

        // Value arc: soft halo, then the crisp colored arc with a round tip.
        let pct = self.percent.clamp(0.0, 100.0);
        if pct > 0.4 {
            let end = start + sweep * pct / 100.0;
            painter.add(Shape::line(
                arc_points(center, radius, start, end, 72),
                Stroke::new(thickness + 5.0, self.color.gamma_multiply(0.14)),
            ));
            painter.add(Shape::line(
                arc_points(center, radius, start, end, 72),
                Stroke::new(thickness, self.color),
            ));
            let a = deg2rad(end);
            painter.circle_filled(
                Pos2::new(center.x + radius * a.cos(), center.y + radius * a.sin()),
                thickness / 2.0,
                self.color,
            );
        }

        // Center readout — monospace, like a machined LCD.
        let cy = center.y - if self.sub_text.is_some() { 7.0 } else { 4.0 };
        painter.text(
            Pos2::new(center.x, cy),
            Align2::CENTER_CENTER,
            self.value_text,
            FontId::monospace(20.0),
            self.pal.text,
        );
        painter.text(
            Pos2::new(center.x, cy + 15.0),
            Align2::CENTER_CENTER,
            self.unit_text,
            FontId::monospace(7.5),
            self.pal.text_tertiary,
        );
        if let Some(sub) = self.sub_text {
            painter.text(
                Pos2::new(center.x, center.y + radius * 0.62),
                Align2::CENTER_CENTER,
                sub,
                FontId::proportional(9.5),
                self.pal.text_secondary,
            );
        }
    }
}

/// Three-segment mode selector (System / Performance / Manual) with a
/// tinted selected pill instead of a solid block.
pub struct Segmented<'a> {
    pub options: &'a [&'a str],
    pub selected: usize,
    pub pal: Palette,
    pub width: f32,
}

impl Segmented<'_> {
    pub fn show(&self, ui: &mut egui::Ui) -> Option<usize> {
        let n = self.options.len().max(1);
        let h = 27.0;
        let seg_w = self.width / n as f32;
        let (rect, _) = ui.allocate_exact_size(Vec2::new(self.width, h), Sense::hover());
        let painter = ui.painter_at(rect);

        painter.rect_filled(rect, 9.0, self.pal.track);

        let sel_rect = Rect::from_min_size(
            Pos2::new(rect.left() + self.selected as f32 * seg_w + 2.0, rect.top() + 2.0),
            Vec2::new(seg_w - 4.0, h - 4.0),
        );
        painter.rect_filled(sel_rect, 7.0, self.pal.accent.gamma_multiply(0.16));
        // Thin accent ring around the selected pill.
        let s = sel_rect;
        for seg in [
            [Pos2::new(s.left(), s.top()), Pos2::new(s.right(), s.top())],
            [Pos2::new(s.left(), s.bottom()), Pos2::new(s.right(), s.bottom())],
            [Pos2::new(s.left(), s.top()), Pos2::new(s.left(), s.bottom())],
            [Pos2::new(s.right(), s.top()), Pos2::new(s.right(), s.bottom())],
        ] {
            painter.line_segment(seg, Stroke::new(1.0, self.pal.accent.gamma_multiply(0.7)));
        }

        let mut clicked: Option<usize> = None;
        for (idx, label) in self.options.iter().enumerate() {
            let area = Rect::from_min_size(
                Pos2::new(rect.left() + idx as f32 * seg_w, rect.top()),
                Vec2::new(seg_w, h),
            );
            let resp = ui.interact(area, egui::Id::new(("seg", idx as u64)), Sense::click());
            if resp.clicked() {
                clicked = Some(idx);
            }
            let color = if idx == self.selected {
                self.pal.accent
            } else if resp.hovered() {
                self.pal.text
            } else {
                self.pal.text_secondary
            };
            painter.text(
                area.center(),
                Align2::CENTER_CENTER,
                *label,
                FontId::proportional(11.5),
                color,
            );
        }
        clicked
    }
}

/// Sensor cell: monospace thermal value, engraved label and a thin
/// temperature-positioned bar along the bottom edge.
pub struct SensorCell<'a> {
    pub value_text: &'a str,
    pub label_text: &'a str,
    pub color: Color32,
    pub temp: f64,
    pub pal: Palette,
}

impl SensorCell<'_> {
    pub fn show(&self, ui: &mut egui::Ui, width: f32) {
        let desired = Vec2::new(width, 56.0);
        let (rect, _) = ui.allocate_exact_size(desired, Sense::hover());
        let painter = ui.painter_at(rect);
        painter.rect_filled(rect, 10.0, self.pal.panel);

        painter.text(
            Pos2::new(rect.left() + 11.0, rect.top() + 16.0),
            Align2::LEFT_CENTER,
            self.value_text,
            FontId::monospace(14.0),
            self.color,
        );
        painter.text(
            Pos2::new(rect.left() + 11.0, rect.top() + 34.0),
            Align2::LEFT_CENTER,
            self.label_text,
            FontId::proportional(9.5),
            self.pal.text_secondary,
        );

        // Thermal bar: position encodes the temperature on the same ramp
        // (38 °C … 95 °C) as its color.
        let track = Rect::from_min_max(
            Pos2::new(rect.left() + 11.0, rect.bottom() - 8.0),
            Pos2::new(rect.right() - 11.0, rect.bottom() - 5.5),
        );
        painter.rect_filled(track, 1.25, self.pal.track);
        let f = ((self.temp - 38.0) / 57.0).clamp(0.05, 1.0) as f32;
        let fill = Rect::from_min_max(track.min, Pos2::new(track.left() + track.width() * f, track.max.y));
        painter.rect_filled(fill, 1.25, self.color);
    }
}

/// Horizontal load meter used in the hero card: micro label, monospace
/// value and a 4 px bar.
pub fn meter(ui: &mut egui::Ui, width: f32, label: &str, value: &str, pct: f64, color: Color32, pal: &Palette) {
    ui.allocate_ui(vec2(width, 44.0), |ui| {
        ui.horizontal(|ui| {
            micro_label(ui, label, pal);
            ui.with_layout(Layout::right_to_left(Align::Center), |ui| {
                ui.label(RichText::new(value).font(FontId::monospace(13.5)).strong().color(color));
            });
        });
        ui.add_space(2.0);
        let (rect, _) = ui.allocate_exact_size(vec2(width, 4.0), Sense::hover());
        let painter = ui.painter_at(rect);
        painter.rect_filled(rect, 2.0, pal.track);
        let f = (pct / 100.0).clamp(0.0, 1.0) as f32;
        if f > 0.01 {
            let fill = Rect::from_min_max(rect.min, Pos2::new(rect.left() + rect.width() * f, rect.max.y));
            painter.rect_filled(fill, 2.0, color);
        }
    });
}

/// The signature element: a slim thermal ramp strip with a position marker
/// showing where the current temperature sits (38–95 °C domain).
pub fn thermal_strip(ui: &mut egui::Ui, width: f32, temp: f64, pal: &Palette) {
    let (rect, _) = ui.allocate_exact_size(vec2(width, 9.0), Sense::hover());
    let painter = ui.painter_at(rect);
    let bar_h = 5.0;
    let y = rect.center().y - bar_h / 2.0;
    let segments = 48;
    for i in 0..segments {
        let f = i as f32 / segments as f32;
        let x0 = rect.left() + rect.width() * f;
        let seg = Rect::from_min_max(
            Pos2::new(x0, y),
            Pos2::new(x0 + rect.width() / segments as f32 + 0.75, y + bar_h),
        );
        painter.rect_filled(seg, 0.0, theme::thermal_color(38.0 + 57.0 * f as f64));
    }
    // Position marker.
    let f = ((temp - 38.0) / 57.0).clamp(0.0, 1.0) as f32;
    let mx = rect.left() + rect.width() * f;
    painter.rect_filled(
        Rect::from_min_size(Pos2::new(mx - 1.25, rect.top()), Vec2::new(2.5, 9.0)),
        1.0,
        pal.text,
    );
}

/// Format RPM with a thousands separator: 1842 -> "1,842".
pub fn fmt_rpm(rpm: f64) -> String {
    let n = rpm.round() as i64;
    let neg = n < 0;
    let digits = n.abs().to_string();
    let mut out = String::new();
    for (idx, ch) in digits.chars().enumerate() {
        if idx > 0 && (digits.len() - idx) % 3 == 0 {
            out.push(',');
        }
        out.push(ch);
    }
    if neg {
        format!("-{out}")
    } else {
        out
    }
}

/// Status dot with a soft halo.
pub fn status_dot(ui: &mut egui::Ui, color: Color32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(9.0), Sense::hover());
    let painter = ui.painter();
    painter.circle_filled(rect.center(), 5.5, color.gamma_multiply(0.16));
    painter.circle_filled(rect.center(), 3.0, color);
}

/// Small quiet pill button used for header/footer toggles.
pub fn ghost_button(ui: &mut egui::Ui, label: &str, pal: &Palette) -> Response {
    let text = RichText::new(label).size(11.0).color(pal.text_secondary);
    let btn = egui::Button::new(text)
        .fill(pal.panel)
        .corner_radius(9.0)
        .stroke(Stroke::new(1.0, pal.hairline));
    ui.add(btn)
}
