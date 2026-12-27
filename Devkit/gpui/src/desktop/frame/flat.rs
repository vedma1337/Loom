use super::{Part, Shape};
use gpui::{
    BorderStyle, Bounds, Corners, CursorStyle, HitboxBehavior, HitboxId, Hsla, PathBuilder, Pixels, Point, Window, WindowButton,
    WindowControlArea, WindowControls, fill, outline, point, px, rgba, size,
};

pub const HEIGHT: f32 = 24.;
const WIDTH: f32 = 36.;

pub type Areas = Vec<(WindowControlArea, HitboxId)>;

fn buttons(width: Pixels, controls: WindowControls) -> impl Iterator<Item = (WindowButton, Bounds<Pixels>)> {
    let shown = [(WindowButton::Close, true), (WindowButton::Maximize, controls.maximize), (WindowButton::Minimize, controls.minimize)];
    shown.into_iter().filter(|(_, is_shown)| *is_shown).enumerate().map(move |(i, (button, _))| {
        (button, Bounds::new(point(width - px(WIDTH * (i + 1) as f32), px(0.)), size(px(WIDTH), px(HEIGHT))))
    })
}

pub fn part(position: Point<Pixels>, width: Pixels, controls: WindowControls) -> Option<Part> {
    let button = buttons(width, controls).find(|(_, bounds)| bounds.contains(&position));
    button.map(|(button, _)| Part::Button(button)).or((position.y < px(HEIGHT)).then_some(Part::Bar))
}

pub fn areas(window: &mut Window) -> Areas {
    let (width, controls) = (window.viewport_size().width, window.window_controls());
    let bar = Bounds::new(Point::default(), size(width, px(HEIGHT)));
    let buttons = buttons(width, controls).map(|(button, bounds)| match button {
        WindowButton::Close => (WindowControlArea::Close, bounds),
        WindowButton::Maximize => (WindowControlArea::Max, bounds),
        WindowButton::Minimize => (WindowControlArea::Min, bounds),
    });
    let places: Vec<_> = std::iter::once((WindowControlArea::Drag, bar)).chain(buttons).collect();
    places.into_iter().map(|(area, bounds)| (area, window.insert_hitbox(bounds, HitboxBehavior::Normal).id)).collect()
}

pub fn paint(shape: Shape, hover: Option<Part>, (background, text): (Hsla, Hsla), window: &mut Window) {
    let width = window.viewport_size().width;
    if hover.is_some() {
        window.set_window_cursor_style(CursorStyle::Arrow);
    }
    window.paint_quad(fill(Bounds::new(Point::default(), size(width, px(HEIGHT))), background));
    for (button, bounds) in buttons(width, window.window_controls()) {
        let is_over = hover == Some(Part::Button(button));
        let ink = match button {
            WindowButton::Close if is_over => rgba(0xffffffff).into(),
            _ => text.opacity(if is_over { 0.36 } else { 0.3 }),
        };
        if is_over {
            window.paint_quad(fill(bounds, if button == WindowButton::Close { rgba(0xe81123ff).into() } else { text.opacity(0.05) }));
        }
        let center = bounds.center();
        let at = |x: f32, y: f32| point(center.x + px(x), center.y + px(y));
        let place = |x: f32, y: f32, width: f32, height: f32| Bounds::new(at(x, y), size(px(width), px(height)));
        let square = |bounds| outline(bounds, ink, BorderStyle::Solid).corner_radii(Corners::all(px(1.)));
        match button {
            WindowButton::Minimize => window.paint_quad(fill(place(-5., 3., 10., 1.), ink)),
            WindowButton::Maximize if shape.maximized => {
                window.paint_quad(square(place(-5., -3., 8., 8.)));
                window.paint_quad(fill(place(-2., -5., 7., 1.), ink));
                window.paint_quad(fill(place(4., -4., 1., 6.), ink));
            }
            WindowButton::Maximize => window.paint_quad(square(place(-5., -5., 10., 10.))),
            WindowButton::Close => {
                let mut path = PathBuilder::stroke(px(1.));
                path.move_to(at(-4.5, -4.5));
                path.line_to(at(4.5, 4.5));
                path.move_to(at(4.5, -4.5));
                path.line_to(at(-4.5, 4.5));
                if let Ok(path) = path.build() {
                    window.paint_path(path, ink);
                }
            }
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    fn at(x: f32, y: f32, controls: WindowControls) -> Option<Part> {
        part(point(px(x), px(y)), px(900.), controls)
    }

    #[test]
    fn the_buttons_fill_the_corner_and_the_rest_of_the_bar_moves_the_window() {
        let all = WindowControls::default();
        for (x, part) in [(899., Part::Button(WindowButton::Close)), (863., Part::Button(WindowButton::Maximize)), (793., Part::Button(WindowButton::Minimize)), (791., Part::Bar)] {
            assert_eq!([at(x, 0., all), at(x, 23., all), at(x, 24., all)], [Some(part), Some(part), None], "{x}");
        }
        let fixed = WindowControls { maximize: false, ..all };
        assert_eq!(at(863., 5., fixed), Some(Part::Button(WindowButton::Minimize)));
        assert_eq!(at(2., 2., fixed), Some(Part::Bar));
    }

    #[cfg(feature = "capture")]
    #[test]
    fn the_system_moves_and_closes_a_window_by_the_bar_that_its_page_draws() {
        use crate::desktop::{media, panes, window, wm};
        use gpui::{AppContext, Modifiers, MouseButton, MouseDownEvent, MouseMoveEvent, MouseUpEvent, PlatformInput, TestAppContext};
        use std::cell::Cell;
        thread_local! {
            static COLOR: Cell<u32> = const { Cell::new(0) };
            static INSET: Cell<f32> = const { Cell::new(0.) };
            static PRESSES: Cell<u32> = const { Cell::new(0) };
        }
        extern "C" fn page(_: f32, _: f32, _: f32, _: f64) {
            INSET.set(super::super::loom_host_frame_inset(c"Loom".into(), COLOR.get()));
        }
        extern "C" fn mouse(kind: u32, _: f32, y: f32, _: u32, _: u32, _: u32) {
            if kind == 1 {
                assert!(y >= HEIGHT);
                PRESSES.set(PRESSES.get() + 1);
            }
        }
        extern "C" fn scroll(_: f32, _: f32, _: f32, _: f32, _: bool) {}
        extern "C" fn key(_: u32, _: u32, _: u32) {}
        let _guard = media::tests::exclusive();
        window::install_hooks(page, mouse, scroll, key);
        wm::loom_host_draw_title_bar(0, true);
        let mut cx = TestAppContext::builder().with_text_system(gpui_platform::current_text_system()).with_renderer_factory(gpui_platform::current_headless_renderer).build();
        let handle = cx.open_window(size(px(300.), px(60.)), window::screen_view);
        for (name, color, hover, corner) in [("day", 0xf1f1f1ff, 0xe81123, 282.), ("night", 0x242f3dff, 0x2f3946, 246.)] {
            COLOR.set(color);
            cx.update_window(handle.into(), |_, window, cx| {
                let modifiers = Modifiers::default();
                window.refresh();
                window.draw(cx).clear(cx);
                for x in [100., corner] {
                    let position = point(px(x), px(3.));
                    let events = [
                        PlatformInput::MouseMove(MouseMoveEvent { position, pressed_button: None, modifiers }),
                        PlatformInput::MouseDown(MouseDownEvent { button: MouseButton::Left, position, modifiers, click_count: 1, first_mouse: false }),
                        PlatformInput::MouseUp(MouseUpEvent { button: MouseButton::Left, position, modifiers, click_count: 1 }),
                    ];
                    for event in events {
                        assert!(window.dispatch_event(event, cx).propagate, "Windows moves, zooms and closes the window only if the event goes on");
                    }
                }
                window.draw(cx).clear(cx);
            })
            .unwrap();
            let picture = cx.capture_screenshot(handle.into()).unwrap();
            let width = i32::from(picture.size().width) as usize;
            let scale = width as f32 / 300.;
            let pixel = |x: f32, y: f32| picture.pixels()[(y * scale) as usize * width + (x * scale) as usize];
            let [r, g, b, _] = (color as u32).to_be_bytes();
            for (place, [_, red, green, blue]) in [((10., 10.), [0, r, g, b]), ((corner - 15., 3.), (hover as u32).to_be_bytes())] {
                let seen = pixel(place.0, place.1);
                assert!([blue, green, red].iter().zip(seen).all(|(wanted, seen)| wanted.abs_diff(seen) <= 2), "{name} {place:?} {seen:?}");
            }
            assert_eq!(INSET.get(), HEIGHT);
        }
        assert_eq!(PRESSES.get(), 0, "the page hears nothing of the bar");
        wm::loom_host_draw_title_bar(0, false);
        panes::closed(0);
        super::super::SHAPE.set(None);
        super::super::ASKED.set(false);
        window::forget();
    }
}
