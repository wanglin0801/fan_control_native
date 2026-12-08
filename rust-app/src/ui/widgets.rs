//! Custom painted widgets: circular RPM gauge, segmented mode control and
//! small building blocks for the dashboard.

use egui::{
    Align2, Color32, FontId, Pos2, Rect, Response, RichText, Sense, Shape, Stroke, Vec2,
};

use super::theme::Palette;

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

/// Circular gauge with a 270° sweep: dim track, colored value arc and the
/// RPM value in the center.
pub struct Gauge<'a> {
    pub size: f32,
    pub percent: f32,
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
        let radius = self.size / 2.0 - 9.0;
        let thickness = 8.0;
        let start = 135.0;
        let sweep = 270.0;

        // Track.
        painter.add(Shape::line(
            arc_points(center, radius, start, start + sweep, 72),
            Stroke::new(thickness, self.pal.track),
        ));

        // Value arc (clamped).
        let pct = self.percent.clamp(0.0, 100.0);
        if pct > 0.05 {
            let end = start + sweep * pct / 100.0;
            painter.add(Shape::line(
                arc_points(center, radius, start, end, 72),
                Stroke::new(thickness, self.color),
            ));
            // Rounded tip.
            let a = deg2rad(end);
            painter.circle_filled(
                Pos2::new(center.x + radius * a.cos(), center.y + radius * a.sin()),
                thickness / 2.0,
                self.color,
            );
        }

        // Center text.
        let cy = center.y - if self.sub_text.is_some() { 6.0 } else { 4.0 };
        painter.text(
            Pos2::new(center.x, cy),
            Align2::CENTER_CENTER,
            self.value_text,
            FontId::proportional(21.0),
            self.pal.text,
        );
        painter.text(
            Pos2::new(center.x, cy + 15.0),
            Align2::CENTER_CENTER,
            self.unit_text,
            FontId::proportional(9.0),
            self.pal.text_tertiary,
        );
        if let Some(sub) = self.sub_text {
            painter.text(
                Pos2::new(center.x, center.y + radius * 0.62),
                Align2::CENTER_CENTER,
                sub,
                FontId::proportional(10.0),
                self.pal.text_secondary,
            );
        }
    }
}

/// Three-segment mode selector (System / Performance / Manual).
pub struct Segmented<'a> {
    pub options: &'a [&'a str],
    pub selected: usize,
    pub pal: Palette,
    pub width: f32,
}

impl Segmented<'_> {
    pub fn show(&self, ui: &mut egui::Ui) -> Option<usize> {
        let n = self.options.len().max(1);
        let h = 26.0;
        let seg_w = self.width / n as f32;
        let (rect, _) = ui.allocate_exact_size(Vec2::new(self.width, h), Sense::hover());
        let painter = ui.painter_at(rect);

        // Container.
        painter.rect_filled(rect.expand2(Vec2::new(0.0, 0.0)), 8.0, self.pal.track);

        // Selected pill.
        let sel_rect = Rect::from_min_size(
            Pos2::new(rect.left() + self.selected as f32 * seg_w + 2.0, rect.top() + 2.0),
            Vec2::new(seg_w - 4.0, h - 4.0),
        );
        painter.rect_filled(sel_rect, 6.0, self.pal.accent);

        // Labels (interactive hit areas).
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
                self.pal.on_accent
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

/// Small rounded "chip" used in the sensor grid: value on top (thermal
/// colored), localized sensor name below.
pub struct TempChip<'a> {
    pub value_text: &'a str,
    pub label_text: &'a str,
    pub color: Color32,
    pub pal: Palette,
    pub hot: bool,
}

impl TempChip<'_> {
    pub fn show(&self, ui: &mut egui::Ui) {
        let desired = Vec2::new(ui.available_width() / 4.0 - 8.0, 46.0);
        let (rect, _) = ui.allocate_exact_size(desired, Sense::hover());
        let painter = ui.painter_at(rect);
        painter.rect_filled(rect, 10.0, self.pal.panel);
        // Hot chips get a thin colored underline.
        if self.hot {
            let bar = Rect::from_min_max(
                Pos2::new(rect.left() + 12.0, rect.bottom() - 5.0),
                Pos2::new(rect.left() + 28.0, rect.bottom() - 3.0),
            );
            painter.rect_filled(bar, 1.0, self.color);
        }
        painter.text(
            Pos2::new(rect.left() + 12.0, rect.top() + 15.0),
            Align2::LEFT_CENTER,
            self.value_text,
            FontId::proportional(15.0),
            self.color,
        );
        painter.text(
            Pos2::new(rect.left() + 12.0, rect.top() + 32.0),
            Align2::LEFT_CENTER,
            self.label_text,
            FontId::proportional(10.0),
            self.pal.text_secondary,
        );
    }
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

/// Tiny colored status dot.
pub fn status_dot(ui: &mut egui::Ui, color: Color32) {
    let (rect, _) = ui.allocate_exact_size(Vec2::splat(7.0), Sense::hover());
    ui.painter().circle_filled(rect.center(), 3.5, color);
}

/// Small quiet text button used for header toggles.
pub fn ghost_button(ui: &mut egui::Ui, label: &str, pal: &Palette) -> Response {
    let text = RichText::new(label).size(11.0).color(pal.text_secondary);
    let btn = egui::Button::new(text)
        .fill(pal.panel)
        .stroke(Stroke::new(1.0, pal.hairline));
    ui.add(btn)
}
