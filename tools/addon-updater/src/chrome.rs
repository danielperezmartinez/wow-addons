//! Window chrome for the frameless window: dragging, resizing, minimize, maximize.
//! The title bar and its buttons are drawn by the UI (ui/components/window-bar.slint).

use std::time::Duration;

use slint::ComponentHandle;
use slint::platform::{PointerEventButton, WindowEvent};
use slint::winit_030::{WinitWindowAccessor, winit::window::ResizeDirection};

/// Starts moving the window with the mouse. Call it on a left-button press.
pub fn start_drag<C: ComponentHandle + 'static>(component: &C) {
    component.window().with_winit_window(|w| {
        let _ = w.drag_window();
    });
    release_after_os_grab(component);
}

/// Starts resizing from an edge. `edge` follows the UI's numbering:
/// 0 N, 1 S, 2 E, 3 W, 4 NE, 5 NW, 6 SE, 7 SW.
pub fn start_resize<C: ComponentHandle + 'static>(component: &C, edge: i32) {
    let direction = match edge {
        0 => ResizeDirection::North,
        1 => ResizeDirection::South,
        2 => ResizeDirection::East,
        3 => ResizeDirection::West,
        4 => ResizeDirection::NorthEast,
        5 => ResizeDirection::NorthWest,
        6 => ResizeDirection::SouthEast,
        _ => ResizeDirection::SouthWest,
    };
    component.window().with_winit_window(|w| {
        let _ = w.drag_resize_window(direction);
    });
    release_after_os_grab(component);
}

/// While the system moves or resizes the window it keeps the mouse, so the app
/// never sees the button go up. Slint would then think the press on the title
/// bar is still going on and send every later click there (the whole window
/// would only drag). Tell it the button was released, once the press handler
/// has returned.
fn release_after_os_grab<C: ComponentHandle + 'static>(component: &C) {
    let weak = component.as_weak();
    slint::Timer::single_shot(Duration::ZERO, move || {
        if let Some(c) = weak.upgrade() {
            let window = c.window();
            window.dispatch_event(WindowEvent::PointerExited);
            window.dispatch_event(WindowEvent::PointerReleased {
                position: slint::LogicalPosition::new(-1.0, -1.0),
                button: PointerEventButton::Left,
            });
        }
    });
}

pub fn minimize<C: ComponentHandle>(component: &C) {
    component.window().set_minimized(true);
}

pub fn toggle_maximize<C: ComponentHandle>(component: &C) {
    let window = component.window();
    window.set_maximized(!window.is_maximized());
}
