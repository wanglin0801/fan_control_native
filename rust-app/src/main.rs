//! GUI entry point: eframe window, font setup (CJK fallback) and app start.

use fan_control::ui::FanControlApp;

fn main() -> eframe::Result<()> {
    let simulate = std::env::args().any(|a| a == "--simulate");

    let options = eframe::NativeOptions {
        viewport: egui::ViewportBuilder::default()
            .with_title("Fan Control")
            .with_inner_size([620.0, 900.0])
            .with_min_inner_size([520.0, 620.0]),
        ..Default::default()
    };

    // Visual-regression harness: render a few frames, dump the framebuffer
    // as a PPM, then quit. Purely for development (FC_CAPTURE=<path>).
    if let Ok(path) = std::env::var("FC_CAPTURE") {
        return eframe::run_native(
            "Fan Control",
            options,
            Box::new(move |cc| {
                setup_fonts(&cc.egui_ctx);
                Ok(Box::new(Capture {
                    inner: FanControlApp::new(simulate),
                    path,
                    frames: 0,
                }))
            }),
        );
    }

    eframe::run_native(
        "Fan Control",
        options,
        Box::new(|cc| {
            setup_fonts(&cc.egui_ctx);
            Ok(Box::new(FanControlApp::new(simulate)))
        }),
    )
}

/// Wraps the app, grabs one screenshot after the layout has settled, writes
/// it as binary PPM and closes the window.
struct Capture {
    inner: FanControlApp,
    path: String,
    frames: u32,
}

impl eframe::App for Capture {
    fn ui(&mut self, ui: &mut egui::Ui, frame: &mut eframe::Frame) {
        self.inner.ui(ui, frame);
        let ctx = ui.ctx().clone();
        self.frames += 1;
        if self.frames == 8 {
            let ctx2 = ctx.clone();
            let path = self.path.clone();
            ctx.send_viewport_cmd(egui::ViewportCommand::Screenshot(
                egui::ScreenshotCallback::new(move |img: std::sync::Arc<egui::ColorImage>| {
                    let [w, h] = img.resolution();
                    let mut buf = Vec::with_capacity(15 + w * h * 3);
                    buf.extend_from_slice(format!("P6\n{w} {h}\n255\n").as_bytes());
                    for p in img.pixels() {
                        buf.push(p.r());
                        buf.push(p.g());
                        buf.push(p.b());
                    }
                    let _ = std::fs::write(&path, &buf);
                    ctx2.send_viewport_cmd(egui::ViewportCommand::Close);
                }),
            ));
        }
    }
}

/// Build the font stack: San Francisco (system UI face) and SF Mono (stable
/// digits for live readouts), with a system CJK face appended as fallback.
fn setup_fonts(ctx: &egui::Context) {
    let mut fonts = egui::FontDefinitions::default();

    let push = |fonts: &mut egui::FontDefinitions, key: &str, path: &str, family: egui::FontFamily| {
        match std::fs::read(path) {
            Ok(bytes) => {
                fonts
                    .font_data
                    .insert(key.to_owned(), egui::FontData::from_owned(bytes).into());
                fonts
                    .families
                    .entry(family)
                    .or_default()
                    .insert(0, key.to_owned());
                eprintln!("[fonts] {key} <- {path}");
            }
            Err(_) => eprintln!("[fonts] missing {path}; keeping default for {key}"),
        }
    };
    push(&mut fonts, "sf", "/System/Library/Fonts/SFNS.ttf", egui::FontFamily::Proportional);
    push(&mut fonts, "sfmono", "/System/Library/Fonts/SFNSMono.ttf", egui::FontFamily::Monospace);

    // CJK fallback appended behind the Latin faces.
    const CJK: &[&str] = &[
        "/System/Library/Fonts/PingFang.ttc",
        "/System/Library/Fonts/Hiragino Sans GB.ttc",
        "/System/Library/Fonts/STHeiti Light.ttc",
        "/System/Library/Fonts/Supplemental/Arial Unicode.ttf",
    ];
    for path in CJK {
        let Ok(bytes) = std::fs::read(path) else {
            continue;
        };
        fonts
            .font_data
            .insert("cjk".to_owned(), egui::FontData::from_owned(bytes).into());
        for family in [egui::FontFamily::Proportional, egui::FontFamily::Monospace] {
            fonts.families.entry(family).or_default().push("cjk".to_owned());
        }
        eprintln!("[fonts] CJK fallback <- {path}");
        break;
    }

    ctx.set_fonts(fonts);
}
