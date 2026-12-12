//! Custom-painted building blocks: the dial gauge, an Apple-style segmented
//! control, status dots and hairline dividers.

use egui::{
    Align2, Color32, FontId, Pos2, Rect, Response, RichText, Sense, Shape, Stroke, Vec2, vec2,
};

use super::theme::{self, Palette, FONT_DISPLAY, FONT_LABEL, FONT_MICRO};

fn rad(deg: f32) -> f32 {
    deg.to_radians()
}

fn arc(center: Pos2, r: f32, a0: f32, a1: f32, steps: usize) -> Vec<Pos2> {
    (0..=steps)
        .map(|i| {
            let a = rad(a0 + (a1 - a0) * i as f32 / steps as f32);
            Pos2::new(center.x + r * a.cos(), center.y + r * a.sin())
        })
        .collect()
}

/// The focal instrument: a heavy 280° dial with round-capped value arc, a
/// quiet target marker, and a monospace readout in the core.
pub struct Dial<'a> {
    pub size: f32,
    pub percent: f32,
    pub target_percent: Option<f32>,
    pub color: Color32,
    pub value: &'a str,
    pub unit: &'a str,
    /// When set, replaces the numeric readout with `(label, note)` — used when
    /// the fan is spun down, so a bare "0" doesn't read like a fault.
    pub stopped: Option<(&'a str, &'a str)>,
    pub pal: Palette,
}

impl Dial<'_> {
    pub fn show(&self, ui: &mut egui::Ui) {
        let (rect, _) = ui.allocate_exact_size(Vec2::splat(self.size), Sense::hover());
        let p = ui.painter_at(rect);
        let c = rect.center();
        let th = self.size * 0.075;
        let r = self.size / 2.0 - th / 2.0 - 1.0;
        let (a0, sweep) = (130.0_f32, 280.0_f32);

        // Track.
        p.add(Shape::line(
            arc(c, r, a0, a0 + sweep, 96),
            Stroke::new(th, self.pal.track),
        ));

        // Target marker — a short radial tick sitting on the track.
        if let Some(tp) = self.target_percent {
            let a = rad(a0 + sweep * tp.clamp(0.0, 100.0) / 100.0);
            let (sin, cos) = (a.sin(), a.cos());
            p.line_segment(
                [
                    Pos2::new(c.x + (r - th * 0.5) * cos, c.y + (r - th * 0.5) * sin),
                    Pos2::new(c.x + (r + th * 0.5) * cos, c.y + (r + th * 0.5) * sin),
                ],
                Stroke::new(1.6, self.pal.text_tertiary),
            );
        }

        // Value arc with rounded caps.
        let pct = self.percent.clamp(0.0, 100.0);
        if pct > 0.5 {
            let a1 = a0 + sweep * pct / 100.0;
            p.add(Shape::line(
                arc(c, r, a0, a1, 96),
                Stroke::new(th, self.color),
            ));
            for a in [rad(a0), rad(a1)] {
                p.circle_filled(
                    Pos2::new(c.x + r * a.cos(), c.y + r * a.sin()),
                    th / 2.0,
                    self.color,
                );
            }
        }

        // Core readout.
        match self.stopped {
            Some((label, note)) => {
                p.text(
                    Pos2::new(c.x, c.y - 4.0),
                    Align2::CENTER_CENTER,
                    label,
                    FontId::proportional(FONT_LABEL + 4.0),
                    self.pal.text_secondary,
                );
                p.text(
                    Pos2::new(c.x, c.y + 15.0),
                    Align2::CENTER_CENTER,
                    note,
                    FontId::proportional(FONT_MICRO),
                    self.pal.text_tertiary,
                );
            }
            None => {
                p.text(
                    Pos2::new(c.x, c.y - 2.0),
                    Align2::CENTER_CENTER,
                    self.value,
                    FontId::monospace(FONT_DISPLAY),
                    self.pal.text,
                );
                p.text(
                    Pos2::new(c.x, c.y + 19.0),
                    Align2::CENTER_CENTER,
                    self.unit,
                    FontId::proportional(FONT_MICRO),
                    self.pal.text_tertiary,
                );
            }
        }
    }
}

/// Apple-style segmented control: a recessed track with a raised capsule on
/// the selected segment. `id` must be unique per instance.
pub struct Segmented<'a> {
    pub id: egui::Id,
    pub options: &'a [&'a str],
    pub selected: usize,
    pub pal: Palette,
}

impl Segmented<'_> {
    pub fn show(&self, ui: &mut egui::Ui) -> Option<usize> {
        let n = self.options.len().max(1);
        let h = 28.0;
        let w = ui.available_width();
        let seg_w = w / n as f32;
        let (rect, _) = ui.allocate_exact_size(Vec2::new(w, h), Sense::hover());
        let p = ui.painter_at(rect);

        p.rect_filled(rect, 8.0, self.pal.track);

        let sel = Rect::from_min_size(
            Pos2::new(rect.left() + self.selected as f32 * seg_w + 2.0, rect.top() + 2.0),
            Vec2::new(seg_w - 4.0, h - 4.0),
        );
        let capsule = if self.pal.dark {
            Color32::from_rgb(0x63, 0x63, 0x66)
        } else {
            self.pal.surface
        };
        p.rect_filled(sel, 6.0, capsule);
        if !self.pal.dark {
            p.rect_stroke(
                sel,
                6.0,
                Stroke::new(0.5, Color32::from_black_alpha(18)),
                egui::StrokeKind::Inside,
            );
        }

        let mut clicked = None;
        for (i, label) in self.options.iter().enumerate() {
            let area = Rect::from_min_size(
                Pos2::new(rect.left() + i as f32 * seg_w, rect.top()),
                Vec2::new(seg_w, h),
            );
            let resp = ui.interact(area, self.id.with(i), Sense::click());
            if resp.clicked() {
                clicked = Some(i);
            }
            let color = if i == self.selected {
                self.pal.text
            } else if resp.hovered() {
                self.pal.text_secondary
            } else {
                self.pal.text_tertiary
            };
            p.text(
                area.center(),
                Align2::CENTER_CENTER,
                label,
                FontId::proportional(FONT_LABEL),
                color,
            );
        }
        clicked
    }
}

/// Status dot with a soft halo.
pub fn dot(ui: &mut egui::Ui, color: Color32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(10.0), Sense::hover());
    let p = ui.painter();
    p.circle_filled(rect.center(), 5.0, color.gamma_multiply(0.18));
    p.circle_filled(rect.center(), 2.8, color);
}

/// 1 px horizontal hairline spanning the remaining width.
pub fn hline(ui: &mut egui::Ui, pal: &Palette) {
    let (rect, _) = ui.allocate_exact_size(vec2(ui.available_width(), 1.0), Sense::hover());
    ui.painter().rect_filled(rect, 0.0, pal.hairline);
}

/// Editing order matters: draw a vertical hairline of explicit height.
pub fn vline(ui: &mut egui::Ui, pal: &Palette, height: f32) {
    let (rect, _) = ui.allocate_exact_size(vec2(1.0, height), Sense::hover());
    ui.painter().rect_filled(rect, 0.0, pal.hairline);
}

/// Small quiet pill button for header toggles.
pub fn pill(ui: &mut egui::Ui, label: &str, pal: &Palette) -> Response {
    let text = RichText::new(label)
        .size(FONT_LABEL)
        .color(pal.text_secondary);
    ui.add(
        egui::Button::new(text)
            .fill(pal.surface)
            .corner_radius(7.0)
            .stroke(Stroke::new(1.0, pal.hairline))
            .min_size(vec2(0.0, 24.0)),
    )
}

/// Thousands-separated integer: 3381 -> "3,381".
pub fn thousands(n: f64) -> String {
    let v = n.round() as i64;
    let neg = v < 0;
    let d = v.abs().to_string();
    let mut out = String::with_capacity(d.len() + d.len() / 3);
    for (i, ch) in d.chars().enumerate() {
        if i > 0 && (d.len() - i) % 3 == 0 {
            out.push('\u{202F}'); // narrow no-break space: visible in both faces
        }
        out.push(ch);
    }
    if neg {
        format!("-{out}")
    } else {
        out
    }
}

/// A thin horizontal bar used inside cards for loads / thermal position.
pub fn bar(ui: &mut egui::Ui, width: f32, pct: f64, color: Color32, track: Color32) {
    let (rect, _) = ui.allocate_exact_size(vec2(width, 4.0), Sense::hover());
    let p = ui.painter_at(rect);
    p.rect_filled(rect, 2.0, track);
    let f = (pct / 100.0).clamp(0.0, 1.0) as f32;
    if f > 0.01 {
        p.rect_filled(
            Rect::from_min_max(rect.min, Pos2::new(rect.left() + rect.width() * f, rect.max.y)),
            2.0,
            color,
        );
    }
}

/// Thermal ramp strip with a marker showing where a temperature sits
/// (44–92 °C domain), matching `theme::thermal_color`.
pub fn thermal_strip(ui: &mut egui::Ui, width: f32, temp: f64, pal: &Palette) {
    let (rect, _) = ui.allocate_exact_size(vec2(width, 6.0), Sense::hover());
    let p = ui.painter_at(rect);
    const SEGMENTS: usize = 60;
    let seg_w = rect.width() / SEGMENTS as f32;
    for i in 0..SEGMENTS {
        let f = i as f32 / SEGMENTS as f32;
        p.rect_filled(
            Rect::from_min_size(
                Pos2::new(rect.left() + seg_w * i as f32, rect.top()),
                Vec2::new(seg_w + 0.6, rect.height()),
            ),
            0.0,
            theme::thermal_color(44.0 + 48.0 * f as f64),
        );
    }
    let f = ((temp - 44.0) / 48.0).clamp(0.0, 1.0) as f32;
    let x = rect.left() + rect.width() * f;
    p.rect_filled(
        Rect::from_min_size(
            Pos2::new(x - 1.0, rect.top() - 2.0),
            Vec2::new(2.0, rect.height() + 4.0),
        ),
        1.0,
        pal.text,
    );
}
