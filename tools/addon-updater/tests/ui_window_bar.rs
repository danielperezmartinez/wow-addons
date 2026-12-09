//! The frameless window's own buttons must receive clicks (not the drag area
//! under them). Runs the real UI on Slint's testing backend: no display needed.

use std::cell::Cell;
use std::rc::Rc;

use i_slint_backend_testing::ElementHandle;
use slint::platform::PointerEventButton;
use slint::ComponentHandle;

slint::include_modules!();

#[test]
fn window_bar_buttons_receive_clicks() {
    i_slint_backend_testing::init_no_event_loop();
    let window = MainWindow::new().unwrap();
    window.window().set_size(slint::LogicalSize::new(820.0, 560.0));
    window.show().unwrap();

    let minimized = Rc::new(Cell::new(0));
    let maximized = Rc::new(Cell::new(0));
    let closed = Rc::new(Cell::new(0));
    let dragged = Rc::new(Cell::new(0));
    { let c = minimized.clone(); window.on_minimize(move || c.set(c.get() + 1)); }
    { let c = maximized.clone(); window.on_toggle_maximize(move || c.set(c.get() + 1)); }
    { let c = closed.clone(); window.on_close_window(move || c.set(c.get() + 1)); }
    { let c = dragged.clone(); window.on_start_drag(move || c.set(c.get() + 1)); }

    for label in ["Minimizar", "Maximizar", "Cerrar"] {
        let button = ElementHandle::find_by_accessible_label(&window, label)
            .next()
            .unwrap_or_else(|| panic!("no button labelled {label}"));
        eprintln!("{label}: at {:?} size {:?}", button.absolute_position(), button.size());
        button.mock_single_click(PointerEventButton::Left);
    }

    assert_eq!(dragged.get(), 0, "a button press started a window drag");
    assert_eq!(minimized.get(), 1, "minimize not clicked");
    assert_eq!(maximized.get(), 1, "maximize not clicked");
    assert_eq!(closed.get(), 1, "close not clicked");
}
