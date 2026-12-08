//! GUI entry point: eframe window, font setup (CJK fallback) and app start.

use fan_control::ui::FanControlApp;

fn main() -> eframe::Result<()> {
    let simulate = std::env::args().any(|a| a == "--simulate");

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("Fan Control")
            .with_inner_size([620.0, 840.0])
            .with_min_inner_size([520.0, 660.0]),
        ..Default::default()
    };

    eframe::run_native(
        "Fan Control",
        options,
        Box::new(|cc| {
            setup_fonts(&cc.egui_ctx);
            Ok(Box::new(FanControlApp::new(simulate)))
        }),
    )
}

/// egui's built-in fonts lack CJK glyphs. Load a system Chinese font as a
/// fallback for both the proportional and monospace families.
fn setup_fonts(ctx: &egui::Context) {
    const CANDIDATES: &[&str] = &[
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
    ];
    for path in CANDIDATES {
        let Ok(bytes) = std::fs::read(path) else {
            continue;
        };
        let mut fonts = egui::FontDefinitions::default();
        fonts
            .font_data
            .insert("cjk".to_owned(), egui::FontData::from_owned(bytes).into());
        for family in [egui::FontFamily::Proportional, egui::FontFamily::Monospace] {
            fonts.families.entry(family).or_default().push("cjk".to_owned());
        }
        ctx.set_fonts(fonts);
        eprintln!("[fonts] CJK fallback loaded from {path}");
        return;
    }
    eprintln!("[fonts] no CJK font found; Chinese text may render as boxes");
}
