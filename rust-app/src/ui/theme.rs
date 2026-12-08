//! Fresh visual language for the Rust rebuild — "graphite & cobalt":
//! quiet neutral surfaces, one cobalt accent, thermal data colored on a
//! blue→amber→red ramp. Deliberately unrelated to the legacy AppKit theme.

use egui::{Color32, Context, FontId, Style, Visuals};

#[derive(Debug, Clone, Copy)]
pub struct Palette {
    pub bg: Color32,
    pub panel: Color32,
    pub panel_hover: Color32,
    pub hairline: Color32,
    pub text: Color32,
    pub text_secondary: Color32,
    pub text_tertiary: Color32,
    pub accent: Color32,
    pub on_accent: Color32,
    pub good: Color32,
    pub danger: Color32,
    pub track: Color32,
}

pub const DARK: Palette = Palette {
    bg: Color32::from_rgb(0x0C, 0x0E, 0x12),
    panel: Color32::from_rgb(0x16, 0x19, 0x22),
    panel_hover: Color32::from_rgb(0x1B, 0x1F, 0x2A),
    hairline: Color32::from_rgb(0x26, 0x2B, 0x38),
    text: Color32::from_rgb(0xEC, 0xEE, 0xF2),
    text_secondary: Color32::from_rgb(0x9A, 0xA3, 0xB2),
    text_tertiary: Color32::from_rgb(0x64, 0x6D, 0x7E),
    accent: Color32::from_rgb(0x5E, 0x8B, 0xFF),
    on_accent: Color32::from_rgb(0x0B, 0x10, 0x20),
    good: Color32::from_rgb(0x34, 0xC7, 0x7B),
    danger: Color32::from_rgb(0xFF, 0x45, 0x3A),
    track: Color32::from_rgb(0x2A, 0x30, 0x3E),
};

pub const LIGHT: Palette = Palette {
    bg: Color32::from_rgb(0xF3, 0xF4, 0xF6),
    panel: Color32::from_rgb(0xFF, 0xFF, 0xFF),
    panel_hover: Color32::from_rgb(0xF7, 0xF8, 0xFA),
    hairline: Color32::from_rgb(0xE4, 0xE7, 0xEC),
    text: Color32::from_rgb(0x17, 0x1A, 0x20),
    text_secondary: Color32::from_rgb(0x5A, 0x63, 0x72),
    text_tertiary: Color32::from_rgb(0x98, 0xA1, 0xB0),
    accent: Color32::from_rgb(0x3D, 0x6E, 0xF0),
    on_accent: Color32::from_rgb(0xFF, 0xFF, 0xFF),
    good: Color32::from_rgb(0x24, 0xA1, 0x5F),
    danger: Color32::from_rgb(0xE0, 0x2E, 0x24),
    track: Color32::from_rgb(0xE8, 0xEA, 0xEE),
};

pub fn palette(pref: crate::prefs::ThemePref, system_dark: bool) -> Palette {
    use crate::prefs::ThemePref;
    let dark = match pref {
        ThemePref::System => system_dark,
        ThemePref::Dark => true,
        ThemePref::Light => false,
    };
    if dark { DARK } else { LIGHT }
}

/// Thermal ramp: cool blue → amber → orange → red, keyed on temperature °C.
pub fn thermal_color(temp: f64) -> Color32 {
    let stops: [(f64, [u8; 3]); 4] = [
        (45.0, [0x4D, 0xA3, 0xFF]), // cool
        (65.0, [0xFF, 0xB0, 0x20]), // amber
        (80.0, [0xFF, 0x78, 0x47]), // orange
        (95.0, [0xFF, 0x45, 0x3A]), // red
    ];
    let t = temp.clamp(stops[0].0, stops[3].0);
    for w in stops.windows(2) {
        let (t0, c0) = w[0];
        let (t1, c1) = w[1];
        if t <= t1 {
            let f = ((t - t0) / (t1 - t0)).clamp(0.0, 1.0) as f32;
            let mix = |a: u8, b: u8| (a as f32 + (b as f32 - a as f32) * f) as u8;
            return Color32::from_rgb(mix(c0[0], c1[0]), mix(c0[1], c1[1]), mix(c0[2], c1[2]));
        }
    }
    Color32::from_rgb(stops[3].1[0], stops[3].1[1], stops[3].1[2])
}

/// Load ramp for CPU / memory percentages (0-100).
pub fn load_color(pct: f64, pal: Palette) -> Color32 {
    if pct >= 85.0 {
        pal.danger
    } else if pct >= 60.0 {
        thermal_color(66.0)
    } else {
        pal.accent
    }
}

/// Apply the palette to egui's style: quiet widgets, rounded corners,
/// accent-driven interactivity.
pub fn apply(ctx: &Context, pal: Palette) {
    let mut style = Style::default();
    style.visuals = Visuals {
        dark_mode: pal.bg != LIGHT.bg,
        override_text_color: Some(pal.text),
        panel_fill: pal.bg,
        window_fill: pal.bg,
        extreme_bg_color: pal.bg,
        faint_bg_color: pal.panel,
        window_stroke: egui::Stroke::new(1.0, pal.hairline),
        window_corner_radius: egui::CornerRadius::same(14),
        widgets: widget_styles(pal),
        selection: egui::style::Selection {
            bg_fill: pal.accent.gamma_multiply(0.35),
            stroke: egui::Stroke::new(1.0, pal.accent),
        },
        ..Visuals::default()
    };
    style.interaction.selectable_labels = false;
    style.spacing.item_spacing = egui::vec2(8.0, 8.0);
    style.text_styles = [
        (egui::TextStyle::Heading, FontId::proportional(18.0)),
        (egui::TextStyle::Body, FontId::proportional(13.0)),
        (egui::TextStyle::Button, FontId::proportional(13.0)),
        (egui::TextStyle::Small, FontId::proportional(10.0)),
    ]
    .into_iter()
    .collect();
    ctx.all_styles_mut(|s| *s = style.clone());
}

fn widget_styles(pal: Palette) -> egui::style::Widgets {
    use egui::style::{WidgetVisuals, Widgets};
    Widgets {
        noninteractive: WidgetVisuals {
            bg_fill: pal.panel,
            weak_bg_fill: pal.panel,
            bg_stroke: egui::Stroke::new(1.0, pal.hairline),
            fg_stroke: egui::Stroke::new(1.0, pal.text_secondary),
            corner_radius: egui::CornerRadius::same(8),
            expansion: 0.0,
        },
        inactive: WidgetVisuals {
            bg_fill: pal.panel,
            weak_bg_fill: pal.panel,
            bg_stroke: egui::Stroke::new(1.0, pal.hairline),
            fg_stroke: egui::Stroke::new(1.0, pal.text_secondary),
            corner_radius: egui::CornerRadius::same(8),
            expansion: 0.0,
        },
        hovered: WidgetVisuals {
            bg_fill: pal.panel_hover,
            weak_bg_fill: pal.panel_hover,
            bg_stroke: egui::Stroke::new(1.0, pal.accent.gamma_multiply(0.6)),
            fg_stroke: egui::Stroke::new(1.0, pal.text),
            corner_radius: egui::CornerRadius::same(8),
            expansion: 0.0,
        },
        active: WidgetVisuals {
            bg_fill: pal.panel_hover,
            weak_bg_fill: pal.panel_hover,
            bg_stroke: egui::Stroke::new(1.0, pal.accent),
            fg_stroke: egui::Stroke::new(1.0, pal.text),
            corner_radius: egui::CornerRadius::same(8),
            expansion: 0.0,
        },
        open: WidgetVisuals {
            bg_fill: pal.panel,
            weak_bg_fill: pal.panel,
            bg_stroke: egui::Stroke::new(1.0, pal.hairline),
            fg_stroke: egui::Stroke::new(1.0, pal.text_secondary),
            corner_radius: egui::CornerRadius::same(8),
            expansion: 0.0,
        },
    }
}
