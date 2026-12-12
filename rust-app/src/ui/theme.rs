//! Visual language — macOS-native restraint.
//!
//! Neutral system surfaces (light: #F5F5F7 / white cards; dark: #1C1C1E /
//! #2C2C2E), Apple's system accent and status colors, and SF typography
//! loaded in `main.rs`. Hierarchy comes from size, color and whitespace —
//! not from borders, gradients or decorative chrome.

use egui::{Color32, Context, FontId, Style, Visuals};

/// Type scale (pt). Kept in one place so the whole UI stays rhythmic.
pub const FONT_DISPLAY: f32 = 33.0;
pub const FONT_STAT: f32 = 25.0;
pub const FONT_TITLE: f32 = 14.5;
pub const FONT_BODY: f32 = 12.5;
pub const FONT_LABEL: f32 = 11.5;
pub const FONT_MICRO: f32 = 10.0;

#[derive(Clone, Copy)]
pub struct Palette {
    pub dark: bool,
    pub bg: Color32,
    pub surface: Color32,
    pub hairline: Color32,
    pub text: Color32,
    pub text_secondary: Color32,
    pub text_tertiary: Color32,
    pub accent: Color32,
    pub on_accent: Color32,
    pub good: Color32,
    pub warning: Color32,
    pub danger: Color32,
    pub track: Color32,
}

pub const LIGHT: Palette = Palette {
    dark: false,
    bg: Color32::from_rgb(0xF5, 0xF5, 0xF7),
    surface: Color32::from_rgb(0xFF, 0xFF, 0xFF),
    hairline: Color32::from_rgb(0xE4, 0xE4, 0xE8),
    text: Color32::from_rgb(0x1D, 0x1D, 0x1F),
    text_secondary: Color32::from_rgb(0x6E, 0x6E, 0x73),
    text_tertiary: Color32::from_rgb(0xAE, 0xAE, 0xB2),
    accent: Color32::from_rgb(0x00, 0x71, 0xE3),
    on_accent: Color32::from_rgb(0xFF, 0xFF, 0xFF),
    good: Color32::from_rgb(0x34, 0xC7, 0x59),
    warning: Color32::from_rgb(0xFF, 0x95, 0x00),
    danger: Color32::from_rgb(0xFF, 0x3B, 0x30),
    track: Color32::from_rgb(0xE8, 0xE8, 0xEC),
};

pub const DARK: Palette = Palette {
    dark: true,
    bg: Color32::from_rgb(0x1C, 0x1C, 0x1E),
    surface: Color32::from_rgb(0x2C, 0x2C, 0x2E),
    hairline: Color32::from_rgb(0x3A, 0x3A, 0x3C),
    text: Color32::from_rgb(0xF5, 0xF5, 0xF7),
    text_secondary: Color32::from_rgb(0x98, 0x98, 0x9D),
    text_tertiary: Color32::from_rgb(0x63, 0x63, 0x66),
    accent: Color32::from_rgb(0x0A, 0x84, 0xFF),
    on_accent: Color32::from_rgb(0xFF, 0xFF, 0xFF),
    good: Color32::from_rgb(0x30, 0xD1, 0x58),
    warning: Color32::from_rgb(0xFF, 0x9F, 0x0A),
    danger: Color32::from_rgb(0xFF, 0x45, 0x3A),
    track: Color32::from_rgb(0x3A, 0x3A, 0x3C),
};

pub fn palette(pref: crate::prefs::ThemePref, system_dark: bool) -> Palette {
    use crate::prefs::ThemePref;
    let dark = match pref {
        ThemePref::System => system_dark,
        ThemePref::Dark => true,
        ThemePref::Light => false,
    };
    if dark {
        DARK
    } else {
        LIGHT
    }
}

/// Thermal ramp on Apple's status colors: cool green → yellow → orange → red.
pub fn thermal_color(temp: f64) -> Color32 {
    const STOPS: [(f64, [u8; 3]); 4] = [
        (44.0, [0x30, 0xD1, 0x58]),
        (62.0, [0xFF, 0xD6, 0x0A]),
        (78.0, [0xFF, 0x9F, 0x0A]),
        (92.0, [0xFF, 0x45, 0x3A]),
    ];
    let t = temp.clamp(STOPS[0].0, STOPS[3].0);
    for w in STOPS.windows(2) {
        let (t0, c0) = w[0];
        let (t1, c1) = w[1];
        if t <= t1 {
            let f = ((t - t0) / (t1 - t0)).clamp(0.0, 1.0) as f32;
            let m = |a: u8, b: u8| (a as f32 + (b as f32 - a as f32) * f) as u8;
            return Color32::from_rgb(m(c0[0], c1[0]), m(c0[1], c1[1]), m(c0[2], c1[2]));
        }
    }
    Color32::from_rgb(STOPS[3].1[0], STOPS[3].1[1], STOPS[3].1[2])
}

/// Load ramp for CPU / memory percentages.
pub fn load_color(pct: f64, pal: Palette) -> Color32 {
    if pct >= 88.0 {
        pal.danger
    } else if pct >= 72.0 {
        pal.warning
    } else {
        pal.accent
    }
}

/// The one surface container: white card, 14 pt radius, whisper-soft
/// shadow on light, hairline on dark.
pub fn card(pal: &Palette) -> egui::Frame {
    let shadow = if pal.dark {
        egui::Shadow {
            offset: [0, 1],
            blur: 0,
            spread: 0,
            color: Color32::TRANSPARENT,
        }
    } else {
        egui::Shadow {
            offset: [0, 2],
            blur: 6,
            spread: 0,
            color: Color32::from_black_alpha(12),
        }
    };
    let stroke = if pal.dark {
        egui::Stroke::new(1.0, pal.hairline)
    } else {
        egui::Stroke::NONE
    };
    egui::Frame::new()
        .fill(pal.surface)
        .corner_radius(egui::CornerRadius::same(14))
        .stroke(stroke)
        .shadow(shadow)
        .inner_margin(egui::Margin::same(16))
}

pub fn apply(ctx: &Context, pal: Palette) {
    let mut style = Style::default();
    style.visuals = Visuals {
        dark_mode: pal.dark,
        override_text_color: Some(pal.text),
        panel_fill: pal.bg,
        window_fill: pal.surface,
        extreme_bg_color: pal.track,
        faint_bg_color: pal.surface,
        window_stroke: egui::Stroke::new(1.0, pal.hairline),
        window_corner_radius: egui::CornerRadius::same(14),
        widgets: widgets(pal),
        selection: egui::style::Selection {
            bg_fill: pal.accent.gamma_multiply(0.30),
            stroke: egui::Stroke::new(1.0, pal.accent),
        },
        ..Visuals::default()
    };
    style.interaction.selectable_labels = false;
    style.spacing.item_spacing = egui::vec2(8.0, 8.0);
    style.text_styles = [
        (egui::TextStyle::Heading, FontId::proportional(FONT_TITLE)),
        (egui::TextStyle::Body, FontId::proportional(FONT_BODY)),
        (egui::TextStyle::Button, FontId::proportional(FONT_BODY)),
        (egui::TextStyle::Small, FontId::proportional(FONT_MICRO)),
    ]
    .into_iter()
    .collect();
    ctx.all_styles_mut(|s| *s = style.clone());
}

fn widgets(pal: Palette) -> egui::style::Widgets {
    use egui::style::{WidgetVisuals, Widgets};
    let base = WidgetVisuals {
        bg_fill: pal.surface,
        weak_bg_fill: pal.surface,
        bg_stroke: egui::Stroke::new(1.0, pal.hairline),
        fg_stroke: egui::Stroke::new(1.0, pal.text_secondary),
        corner_radius: egui::CornerRadius::same(8),
        expansion: 0.0,
    };
    Widgets {
        noninteractive: base,
        inactive: base,
        hovered: WidgetVisuals {
            bg_fill: pal.track,
            weak_bg_fill: pal.track,
            bg_stroke: egui::Stroke::new(1.0, pal.hairline),
            fg_stroke: egui::Stroke::new(1.0, pal.text),
            ..base
        },
        active: WidgetVisuals {
            bg_fill: pal.track,
            weak_bg_fill: pal.track,
            bg_stroke: egui::Stroke::new(1.0, pal.accent),
            fg_stroke: egui::Stroke::new(1.0, pal.text),
            ..base
        },
        open: base,
    }
}
