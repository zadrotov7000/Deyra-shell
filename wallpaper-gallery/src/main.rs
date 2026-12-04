use std::{
    cell::{Cell, RefCell},
    env,
    fs,
    path::{Path, PathBuf},
    rc::Rc,
    sync::mpsc::{self, Receiver, Sender, TryRecvError},
    thread,
    time::{Duration, Instant},
};

use cairo::{
    Context, FontSlant, FontWeight, Format, ImageSurface, Operator,
};
use gtk::{
    gdk, gio, glib,
    prelude::*,
    Application, ApplicationWindow, DrawingArea,
};
use image::imageops::FilterType;
use gtk4_layer_shell::{Edge, KeyboardMode, Layer, LayerShell};

const APP_ID: &str = "io.github.deyraniri.WallpaperGallery";
const WINDOW_TITLE: &str = "DEYRA Wallpaper Gallery";
const ANIMATION_TIME: Duration = Duration::from_millis(280);
const IMAGE_EXTENSIONS: &[&str] = &["jpg", "jpeg", "png", "webp"];

#[derive(Clone, Copy)]
struct Color(f64, f64, f64);

const MUTED: Color = Color(0.84, 0.81, 0.91);
const ACCENT: Color = Color(0.78, 0.55, 0.96);

struct Wallpaper {
    path: PathBuf,
    surface: Option<ImageSurface>,
    width: f64,
    height: f64,
    palette: [Color; 5],
    loading: bool,
    failed: bool,
}

struct DecodedWallpaper {
    width: i32,
    height: i32,
    pixels: Vec<u8>,
    palette: [Color; 5],
}

#[derive(Clone, Copy)]
struct HitBox {
    x: f64,
    y: f64,
    width: f64,
    height: f64,
    index: usize,
    selected: bool,
    angle: f64,
}

struct Model {
    wallpapers: Vec<Wallpaper>,
    position: f64,
    target: f64,
    animation_from: f64,
    animation_started: Instant,
    animation_generation: u64,
    hit_boxes: Vec<HitBox>,
    reveal: f64,
    closing: bool,
    load_tx: Sender<usize>,
}

fn collect_images(directory: &Path, output: &mut Vec<PathBuf>) -> std::io::Result<()> {
    for entry in fs::read_dir(directory)? {
        let entry = entry?;
        let path = entry.path();
        if path.is_dir() {
            collect_images(&path, output)?;
        } else if path.is_file() {
            let extension = path
                .extension()
                .and_then(|value| value.to_str())
                .unwrap_or("")
                .to_ascii_lowercase();
            if IMAGE_EXTENSIONS.contains(&extension.as_str()) {
                output.push(path);
            }
        }
    }
    Ok(())
}

fn decode_image(path: &Path) -> Result<DecodedWallpaper, String> {
    let decoded = image::open(path)
        .map_err(|error| format!("Cannot decode {}: {error}", path.display()))?;
    let resized = decoded.resize(480, 320, FilterType::Triangle).to_rgba8();
    let (width, height) = resized.dimensions();
    let mut cairo_data = vec![0_u8; (width * height * 4) as usize];

    // Decode and resize off the GTK thread. Cairo surfaces are created later
    // on the GTK thread because they are not safe to transfer between threads.
    for (source, target) in resized
        .as_raw()
        .chunks_exact(4)
        .zip(cairo_data.chunks_exact_mut(4))
    {
        let alpha = source[3] as u16;
        target[0] = ((source[2] as u16 * alpha + 127) / 255) as u8;
        target[1] = ((source[1] as u16 * alpha + 127) / 255) as u8;
        target[2] = ((source[0] as u16 * alpha + 127) / 255) as u8;
        target[3] = source[3];
    }

    let mut palette = [ACCENT; 5];
    let fractions = [0.12, 0.30, 0.50, 0.70, 0.88];
    for (slot, fraction) in palette.iter_mut().zip(fractions) {
        let x = ((width as f64 * fraction) as u32).min(width.saturating_sub(1));
        let y = ((height as f64 * 0.48) as u32).min(height.saturating_sub(1));
        let pixel = resized.get_pixel(x, y);
        *slot = Color(
            (0.18 + pixel[0] as f64 / 255.0 * 0.82).min(1.0),
            (0.18 + pixel[1] as f64 / 255.0 * 0.82).min(1.0),
            (0.18 + pixel[2] as f64 / 255.0 * 0.82).min(1.0),
        );
    }

    Ok(DecodedWallpaper {
        width: width as i32,
        height: height as i32,
        pixels: cairo_data,
        palette,
    })
}

fn spawn_image_loader(
    paths: Vec<PathBuf>,
) -> (Sender<usize>, Receiver<(usize, Result<DecodedWallpaper, String>)>) {
    let (request_tx, request_rx) = mpsc::channel::<usize>();
    let (result_tx, result_rx) = mpsc::channel();

    thread::Builder::new()
        .name("deyra-wallpaper-loader".to_string())
        .spawn(move || {
            while let Ok(index) = request_rx.recv() {
                let Some(path) = paths.get(index) else {
                    continue;
                };
                let result = decode_image(path);
                if result_tx.send((index, result)).is_err() {
                    break;
                }
            }
        })
        .expect("failed to start wallpaper image loader thread");

    (request_tx, result_rx)
}

fn attach_image_loader(
    model: Rc<RefCell<Model>>,
    area: DrawingArea,
    receiver: Receiver<(usize, Result<DecodedWallpaper, String>)>,
) {
    glib::timeout_add_local(Duration::from_millis(24), move || {
        let mut changed = false;

        loop {
            match receiver.try_recv() {
                Ok((index, result)) => {
                    let mut state = model.borrow_mut();
                    if let Some(wallpaper) = state.wallpapers.get_mut(index) {
                        wallpaper.loading = false;
                        match result {
                            Ok(decoded) => {
                                let stride = decoded.width * 4;
                                match ImageSurface::create_for_data(
                                    decoded.pixels,
                                    Format::ARgb32,
                                    decoded.width,
                                    decoded.height,
                                    stride,
                                ) {
                                    Ok(surface) => {
                                        wallpaper.width = decoded.width as f64;
                                        wallpaper.height = decoded.height as f64;
                                        wallpaper.palette = decoded.palette;
                                        wallpaper.surface = Some(surface);
                                    }
                                    Err(error) => {
                                        wallpaper.failed = true;
                                        eprintln!(
                                            "Cannot create wallpaper surface for {}: {error}",
                                            wallpaper.path.display()
                                        );
                                    }
                                }
                            }
                            Err(error) => {
                                wallpaper.failed = true;
                                eprintln!("{error}");
                            }
                        }
                    }
                    changed = true;
                }
                Err(TryRecvError::Empty) => break,
                Err(TryRecvError::Disconnected) => return glib::ControlFlow::Break,
            }
        }

        if changed {
            area.queue_draw();
        }
        glib::ControlFlow::Continue
    });
}

fn rounded_rectangle(cr: &Context, x: f64, y: f64, width: f64, height: f64, radius: f64) {
    let radius = radius.min(width / 2.0).min(height / 2.0);
    cr.new_sub_path();
    cr.arc(
        x + width - radius,
        y + radius,
        radius,
        -std::f64::consts::FRAC_PI_2,
        0.0,
    );
    cr.arc(
        x + width - radius,
        y + height - radius,
        radius,
        0.0,
        std::f64::consts::FRAC_PI_2,
    );
    cr.arc(
        x + radius,
        y + height - radius,
        radius,
        std::f64::consts::FRAC_PI_2,
        std::f64::consts::PI,
    );
    cr.arc(
        x + radius,
        y + radius,
        radius,
        std::f64::consts::PI,
        std::f64::consts::PI * 1.5,
    );
    cr.close_path();
}

fn source_color(cr: &Context, color: Color, alpha: f64) {
    cr.set_source_rgba(color.0, color.1, color.2, alpha);
}

fn draw_text(
    cr: &Context,
    text: &str,
    x: f64,
    y: f64,
    size: f64,
    color: Color,
    bold: bool,
    centered: bool,
    canvas_width: f64,
) {
    cr.select_font_face(
        "JetBrainsMono Nerd Font",
        FontSlant::Normal,
        if bold { FontWeight::Bold } else { FontWeight::Normal },
    );
    cr.set_font_size(size);
    let extents = match cr.text_extents(text) {
        Ok(value) => value,
        Err(_) => return,
    };
    let draw_x = if centered {
        (canvas_width - extents.width()) / 2.0 - extents.x_bearing()
    } else {
        x
    };

    cr.save().ok();
    cr.move_to(draw_x + 1.0, y + 2.0);
    cr.set_source_rgba(0.0, 0.0, 0.0, 0.62);
    cr.show_text(text).ok();
    cr.restore().ok();

    cr.move_to(draw_x, y);
    source_color(cr, color, 1.0);
    cr.show_text(text).ok();
}

fn draw_card(
    cr: &Context,
    wallpaper: &Wallpaper,
    center_x: f64,
    center_y: f64,
    card_width: f64,
    card_height: f64,
    angle: f64,
    alpha: f64,
) {
    cr.save().ok();
    cr.translate(center_x, center_y);
    cr.rotate(angle);

    let x = -card_width / 2.0;
    let y = -card_height / 2.0;

    // The image itself is the sticker: no opaque backing, letterbox bars,
    // or offset rectangular shadow. Keep the original aspect ratio.
    if let Some(surface) = wallpaper.surface.as_ref() {
        let factor = (card_width / wallpaper.width).min(card_height / wallpaper.height);
        cr.save().ok();
        rounded_rectangle(cr, x, y, card_width, card_height, 9.0);
        cr.clip();
        cr.scale(factor, factor);
        cr.set_source_surface(surface, -wallpaper.width / 2.0, -wallpaper.height / 2.0).ok();
        cr.paint_with_alpha(alpha).ok();
        cr.restore().ok();
    }

    cr.restore().ok();
}

// Reuse the thumbnail palette already decoded by the image worker.
fn platform_tint(wallpaper: &Wallpaper) -> Color {
    let (mut r, mut g, mut b, mut total) = (0.0, 0.0, 0.0, 0.0);
    for Color(red, green, blue) in wallpaper.palette {
        let chroma = red.max(green).max(blue) - red.min(green).min(blue);
        let weight = 0.2 + chroma * 3.0;
        r += red * weight;
        g += green * weight;
        b += blue * weight;
        total += weight;
    }
    Color(r / total, g / total, b / total)
}

fn draw_platform(cr: &Context, model: &Model, width: f64, height: f64) {
    if width <= 32.0 || height <= 16.0 {
        return;
    }
    let count = model.wallpapers.len() as isize;
    let left = model.position.floor();
    let fraction = model.position - left;
    let a = platform_tint(&model.wallpapers[(left as isize).rem_euclid(count) as usize]);
    let b = platform_tint(&model.wallpapers[(left as isize + 1).rem_euclid(count) as usize]);
    let tint = Color(
        a.0 + (b.0 - a.0) * fraction,
        a.1 + (b.1 - a.1) * fraction,
        a.2 + (b.2 - a.2) * fraction,
    );
    // A restrained dark tint keeps the cards and light hints legible even
    // over a bright desktop. The color follows the carousel's animation.
    let surface = Color(
        0.07 + tint.0 * 0.24,
        0.07 + tint.1 * 0.24,
        0.09 + tint.2 * 0.24,
    );
    // Follow the same elliptical trajectory as the wallpaper cards.
    // A thick, rounded arc leaves the inside and corners transparent.
    let center_x = width * 0.5;
    let radius_x = (width * 0.36).min(325.0);
    let radius_y = (height * 0.46).min(154.0);
    let base_height = (height * 0.42).min(142.0);
    let top = base_height * 0.5 + 15.0;
    let thickness = (base_height + 12.0).min(width * 0.20);
    cr.save().ok();
    cr.new_path();
    for step in 0..=48 {
        let theta = -1.48_f64 + 2.96 * f64::from(step) / 48.0;
        let x = center_x + theta.sin() * radius_x;
        let y = top + (1.0 - theta.cos()) * radius_y;
        if step == 0 {
            cr.move_to(x, y);
        } else {
            cr.line_to(x, y);
        }
    }
    cr.set_line_cap(cairo::LineCap::Round);
    cr.set_line_join(cairo::LineJoin::Round);
    cr.set_line_width(thickness);
    source_color(cr, surface, 0.92);
    cr.stroke().ok();

    // A separate small pill keeps the swatches and keyboard hints readable
    // without filling the open center of the carousel.
    let pill_width = width.min(340.0) - 16.0;
    rounded_rectangle(cr, (width - pill_width) * 0.5, height - 59.0,
                      pill_width, 55.0, 26.0);
    source_color(cr, surface, 0.92);
    cr.fill().ok();
    cr.restore().ok();
}

fn draw_gallery(model: &mut Model, cr: &Context, width: i32, height: i32) {
    let width = width as f64;
    let height = height as f64;
    if model.wallpapers.is_empty() {
        return;
    }

    // Clear the layer so only the rounded platform and carousel are visible.
    cr.save().ok();
    cr.set_operator(Operator::Clear);
    cr.paint().ok();
    cr.set_operator(Operator::Over);
    cr.restore().ok();

    let count = model.wallpapers.len() as isize;
    let nearest = model.position.round() as isize;
    let selected_index = nearest.rem_euclid(count) as usize;

    // Keep only nearby thumbnails, even for very large wallpaper collections.
    // The animation uses the presentation clock, independent of image polling.
    let len = model.wallpapers.len();
    let mut pending = 0;
    for (index, wallpaper) in model.wallpapers.iter_mut().enumerate() {
        let distance = index.abs_diff(selected_index);
        if distance.min(len - distance) > 4 {
            wallpaper.surface = None;
        }
        if wallpaper.loading {
            pending += 1;
        }
    }
    for offset in [0_isize, -1, 1, -2, 2, -3, 3] {
        let index = (nearest + offset).rem_euclid(count) as usize;
        let wallpaper = &mut model.wallpapers[index];
        if pending < 7 && wallpaper.surface.is_none() && !wallpaper.loading && !wallpaper.failed {
            wallpaper.loading = model.load_tx.send(index).is_ok();
            if wallpaper.loading {
                pending += 1;
            } else {
                wallpaper.failed = true;
            }
        }
    }

    // The upper part of an ellipse: cards roll along it rather than
    // sliding horizontally. The selected card is drawn last.
    let center_x = width * 0.5;
    let radius_x = (width * 0.36).min(325.0);
    let radius_y = (height * 0.46).min(154.0);
    let base_width = (width * 0.255).min(236.0);
    let base_height = (height * 0.42).min(142.0);
    let top = base_height * 0.5 + 15.0;
    let drop = (1.0 - model.reveal) * (height + 30.0);
    let roll = (1.0 - model.reveal) * -0.65;
    model.hit_boxes.clear();
    cr.save().ok();
    cr.translate(0.0, drop);
    draw_platform(cr, model, width, height);
    let mut cards = Vec::new();
    let mut seen = std::collections::HashSet::new();
    for offset in [0_isize, -1, 1, -2, 2, -3, 3] {
        let virtual_index = nearest + offset;
        let index = virtual_index.rem_euclid(count) as usize;
        if !seen.insert(index) { continue; }
        let delta = virtual_index as f64 - model.position;
        if delta.abs() >= 2.75 { continue; }
        cards.push((delta, index));
    }
    cards.sort_by(|a,b| b.0.abs().total_cmp(&a.0.abs()));
    for (delta, index) in cards {
        let distance = delta.abs();
        let focus = (1.0 - distance).max(0.0);
        let theta = (delta * 0.53 + roll).clamp(-1.48, 1.48);
        let scale = 0.65 + 0.35 * focus;
        let wallpaper = &model.wallpapers[index];
        // Fit the actual image, not a fixed-aspect frame. Hit boxes use
        // these same dimensions so clicks in transparent space do nothing.
        let fit = (base_width * scale / wallpaper.width)
            .min(base_height * scale / wallpaper.height);
        let card_width = wallpaper.width * fit;
        let card_height = wallpaper.height * fit;
        let x = center_x + theta.sin() * radius_x;
        let y = top + (1.0 - theta.cos()) * radius_y;
        let angle = theta * 0.29;
        let fade = ((2.75 - distance) / 0.50).clamp(0.0, 1.0);
        let alpha = (0.76 + 0.24 * focus) * fade;
        draw_card(cr, &model.wallpapers[index], x, y, card_width, card_height, angle, alpha);
        if wallpaper.surface.is_some() && alpha > 0.35 && model.reveal > 0.95 && !model.closing {
            model.hit_boxes.push(HitBox {
                x: x - card_width / 2.0,
                y: y + drop - card_height / 2.0,
                width: card_width, height: card_height, index,
                selected: distance < 0.5, angle,
            });
        }
    }

    let wallpaper = &model.wallpapers[selected_index];
    let swatch_size = 12.0;
    let gap = 7.0;
    let start = (width - (5.0 * swatch_size + 4.0 * gap)) / 2.0;
    for (position, color) in wallpaper.palette.iter().enumerate() {
        let x = start + position as f64 * (swatch_size + gap);
        rounded_rectangle(cr, x, height - 46.0, swatch_size, swatch_size, 4.0);
        source_color(cr, *color, 0.96);
        cr.fill().ok();
    }
    draw_text(cr, "← / →  ·  scroll  ·  enter apply  ·  esc close", 0.0,
        height - 15.0, 10.0, MUTED, false, true, width);
    cr.restore().ok();
}

fn animate_visibility(model: &Rc<RefCell<Model>>, area: &DrawingArea, window: &ApplicationWindow, closing: bool) {
    let from = {
        let mut state = model.borrow_mut();
        if state.closing { return; }
        state.closing = closing;
        state.reveal
    };
    let model = Rc::clone(model);
    let window = window.clone();
    let started = Instant::now();
    area.add_tick_callback(move |widget, _| {
        let mut state = model.borrow_mut();
        if !closing && state.closing { return glib::ControlFlow::Break; }
        let t = (started.elapsed().as_secs_f64() / 0.30).clamp(0.0, 1.0);
        let eased = if closing { t * t } else { 1.0 - (1.0 - t).powi(3) };
        let target = if closing { 0.0 } else { 1.0 };
        state.reveal = from + (target - from) * eased;
        widget.queue_draw();
        if t >= 1.0 {
            drop(state);
            if closing { window.close(); }
            glib::ControlFlow::Break
        } else { glib::ControlFlow::Continue }
    });
}

fn animate_to(model: &Rc<RefCell<Model>>, area: &DrawingArea, destination: f64) {
    let generation = {
        let mut state = model.borrow_mut();
        state.animation_from = state.position;
        state.target = destination;
        state.animation_started = Instant::now();
        state.animation_generation = state.animation_generation.wrapping_add(1);
        state.animation_generation
    };

    let model = Rc::clone(model);
    let last_frame_time = Cell::new(0_i64);
    let frame_time_remainder = Cell::new(0_i64);

    // Use GTK's presentation clock, not a free-running timer. Render at a
    // maximum of 60 FPS while keeping cadence aligned with the monitor's
    // refresh (including 75/120/144 Hz displays).
    area.add_tick_callback(move |widget, frame_clock| {
        let now = frame_clock.frame_time();
        let previous = last_frame_time.replace(now);
        if previous != 0 {
            let elapsed_frame_time = (now - previous).max(0);
            let accumulated = frame_time_remainder.get() + elapsed_frame_time;
            if accumulated < 16_666 {
                frame_time_remainder.set(accumulated);
                return glib::ControlFlow::Continue;
            }
            frame_time_remainder.set(accumulated % 16_666);
        }

        let mut state = model.borrow_mut();
        if state.animation_generation != generation {
            return glib::ControlFlow::Break;
        }

        let elapsed = state.animation_started.elapsed().as_secs_f64();
        let progress = (elapsed / ANIMATION_TIME.as_secs_f64()).clamp(0.0, 1.0);
        let eased = 1.0 - (1.0 - progress).powi(3);
        state.position =
            state.animation_from + (state.target - state.animation_from) * eased;

        widget.queue_draw();
        if progress >= 1.0 {
            state.position = state.target;
            glib::ControlFlow::Break
        } else {
            glib::ControlFlow::Continue
        }
    });
}

fn shortest_target(current_target: f64, index: usize, count: usize) -> f64 {
    let count = count as f64;
    let current_mod = current_target.rem_euclid(count);
    let delta = (index as f64 - current_mod + count / 2.0).rem_euclid(count) - count / 2.0;
    current_target + delta
}

fn build_window(
    app: &Application,
    wallpaper_paths: Vec<PathBuf>,
    current: Option<PathBuf>,
    selected: Rc<RefCell<Option<PathBuf>>>,
) {
    let initial_index = current
        .as_ref()
        .and_then(|path| wallpaper_paths.iter().position(|wallpaper| wallpaper == path))
        .unwrap_or(0);

    let (load_tx, load_rx) = spawn_image_loader(wallpaper_paths.clone());
    let wallpapers = wallpaper_paths
        .into_iter()
        .map(|path| Wallpaper {
            path,
            surface: None,
            width: 720.0,
            height: 480.0,
            palette: [ACCENT; 5],
            loading: false,
            failed: false,
        })
        .collect();

    let model = Rc::new(RefCell::new(Model {
        wallpapers,
        position: initial_index as f64,
        target: initial_index as f64,
        animation_from: initial_index as f64,
        animation_started: Instant::now(),
        animation_generation: 0,
        hit_boxes: Vec::new(),
        reveal: 0.0,
        closing: false,
        load_tx,
    }));

    let area = DrawingArea::new();
    area.set_content_width(900);
    area.set_content_height(340);
    area.set_hexpand(true);
    area.set_vexpand(true);
    area.set_focusable(true);

    let draw_model = Rc::clone(&model);
    area.set_draw_func(move |_area, cr, width, height| {
        draw_gallery(&mut draw_model.borrow_mut(), cr, width, height);
    });
    attach_image_loader(Rc::clone(&model), area.clone(), load_rx);

    let window = ApplicationWindow::builder()
        .application(app)
        .title(WINDOW_TITLE)
        .default_width(900)
        .default_height(340)
        .decorated(false)
        .build();

    // This is a Wayland layer surface, not an xdg_toplevel managed as an app window.
    // The overlay layer sits above normal desktop surfaces while transparent pixels
    // continue to show the wallpaper and panels underneath.
    window.init_layer_shell();
    window.set_namespace("deyra-wallpaper-gallery");
    window.set_layer(Layer::Overlay);
    // Bottom-only anchor centers the compact overlay horizontally.
    window.set_anchor(Edge::Bottom, true);
    window.set_exclusive_zone(-1);
    window.set_keyboard_mode(KeyboardMode::Exclusive);

    window.set_css_classes(&["deyra-transparent-wallpaper-gallery"]);
    window.set_child(Some(&area));

    let key = gtk::EventControllerKey::new();
    let key_model = Rc::clone(&model);
    let key_area = area.clone();
    let key_selected = Rc::clone(&selected);
    let key_window = window.clone();
    key.connect_key_pressed(move |_controller, keyval, _keycode, _modifier| {
        if key_model.borrow().closing { return glib::Propagation::Stop; }
        let handled = match keyval {
            gdk::Key::Left | gdk::Key::h => {
                let destination = key_model.borrow().target - 1.0;
                animate_to(&key_model, &key_area, destination);
                true
            }
            gdk::Key::Right | gdk::Key::l => {
                let destination = key_model.borrow().target + 1.0;
                animate_to(&key_model, &key_area, destination);
                true
            }
            gdk::Key::Home => {
                animate_to(&key_model, &key_area, 0.0);
                true
            }
            gdk::Key::Return | gdk::Key::KP_Enter => {
                let state = key_model.borrow();
                let index = (state.position.round() as isize)
                    .rem_euclid(state.wallpapers.len() as isize) as usize;
                *key_selected.borrow_mut() = Some(state.wallpapers[index].path.clone());
                drop(state);
                animate_visibility(&key_model, &key_area, &key_window, true);
                true
            }
            gdk::Key::Escape => {
                animate_visibility(&key_model, &key_area, &key_window, true);
                true
            }
            _ => false,
        };

        if handled {
            glib::Propagation::Stop
        } else {
            glib::Propagation::Proceed
        }
    });
    area.add_controller(key);

    let scroll = gtk::EventControllerScroll::new(
        gtk::EventControllerScrollFlags::VERTICAL | gtk::EventControllerScrollFlags::DISCRETE,
    );
    let scroll_model = Rc::clone(&model);
    let scroll_area = area.clone();
    scroll.connect_scroll(move |_controller, _dx, dy| {
        if scroll_model.borrow().closing || dy == 0.0 { return glib::Propagation::Stop; }
        let destination = if dy < 0.0 {
            scroll_model.borrow().target - 1.0
        } else {
            scroll_model.borrow().target + 1.0
        };
        animate_to(&scroll_model, &scroll_area, destination);
        glib::Propagation::Stop
    });
    area.add_controller(scroll);

    let click = gtk::GestureClick::new();
    click.set_button(1);
    let click_model = Rc::clone(&model);
    let click_area = area.clone();
    let click_selected = Rc::clone(&selected);
    let click_window = window.clone();
    click.connect_pressed(move |_gesture, _presses, x, y| {
        let hit = {
            let state = click_model.borrow();
            state.hit_boxes.iter().rev().find(|hit| {
                let dx = x - (hit.x + hit.width / 2.0);
                let dy = y - (hit.y + hit.height / 2.0);
                let local_x = dx * hit.angle.cos() + dy * hit.angle.sin();
                let local_y = -dx * hit.angle.sin() + dy * hit.angle.cos();
                local_x.abs() <= hit.width / 2.0 && local_y.abs() <= hit.height / 2.0
            }).copied()
        };

        if let Some(hit) = hit {
            if hit.selected {
                let state = click_model.borrow();
                *click_selected.borrow_mut() = Some(state.wallpapers[hit.index].path.clone());
                drop(state);
                animate_visibility(&click_model, &click_area, &click_window, true);
            } else {
                let target = {
                    let state = click_model.borrow();
                    shortest_target(state.target, hit.index, state.wallpapers.len())
                };
                animate_to(&click_model, &click_area, target);
            }
        }
    });
    area.add_controller(click);

    let css = gtk::CssProvider::new();
    css.load_from_data(
        "window.deyra-transparent-wallpaper-gallery, \
         window.deyra-transparent-wallpaper-gallery > * { \
             background: transparent; \
             background-color: transparent; \
             background-image: none; \
             border: none; \
             box-shadow: none; \
         }",
    );
    if let Some(display) = gdk::Display::default() {
        gtk::style_context_add_provider_for_display(
            &display,
            &css,
            gtk::STYLE_PROVIDER_PRIORITY_APPLICATION,
        );
    }

    let signal_model = Rc::clone(&model);
    let signal_area = area.clone();
    let signal_window = window.clone();
    glib::unix_signal_add_local(libc::SIGTERM, move || {
        animate_visibility(&signal_model, &signal_area, &signal_window, true);
        glib::ControlFlow::Continue
    });
    window.present();
    area.grab_focus();
    animate_visibility(&model, &area, &window, false);
}

fn main() {
    let args: Vec<String> = env::args().collect();
    if args.len() != 3 {
        eprintln!(
            "Usage: deyra-wallpaper-gallery WALLPAPER_DIR CURRENT_WALLPAPER_FILE"
        );
        std::process::exit(2);
    }

    let wallpaper_directory = PathBuf::from(&args[1]);
    let state_file = PathBuf::from(&args[2]);

    if !wallpaper_directory.is_dir() {
        eprintln!("Wallpaper directory not found: {}", wallpaper_directory.display());
        std::process::exit(1);
    }

    let mut paths = Vec::new();
    if let Err(error) = collect_images(&wallpaper_directory, &mut paths) {
        eprintln!("Cannot scan wallpaper directory: {error}");
        std::process::exit(1);
    }
    paths.sort_by_key(|path| {
        path.file_name()
            .and_then(|value| value.to_str())
            .unwrap_or("")
            .to_ascii_lowercase()
    });

    if paths.is_empty() {
        eprintln!("No supported images found in {}", wallpaper_directory.display());
        std::process::exit(1);
    }

    let current = fs::read_to_string(&state_file)
        .ok()
        .map(|value| PathBuf::from(value.trim()));

    let app = Application::builder()
        .application_id(APP_ID)
        .flags(gio::ApplicationFlags::NON_UNIQUE)
        .build();

    let selected: Rc<RefCell<Option<PathBuf>>> = Rc::new(RefCell::new(None));
    let activate_selected = Rc::clone(&selected);
    let paths_for_window = paths;

    app.connect_activate(move |application| {
        build_window(
            application,
            paths_for_window.clone(),
            current.clone(),
            Rc::clone(&activate_selected),
        );
    });

    // The directory and state-file arguments are parsed above. Do not pass them
    // to GApplication: it would treat them as files to open and reject them.
    app.run_with_args(&[args[0].as_str()]);

    let selected_path = selected.borrow().clone();
    if let Some(path) = selected_path {
        println!("{}", path.display());
    }
}
