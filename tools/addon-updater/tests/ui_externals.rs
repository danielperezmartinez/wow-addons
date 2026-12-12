//! External addons sit in their own section: their button asks (install-external),
//! never the plain install of ours, and the question dialog has its own
//! accept / cancel / link. Runs the real UI on Slint's testing backend.

use std::cell::RefCell;
use std::rc::Rc;

use i_slint_backend_testing::ElementHandle;
use slint::platform::PointerEventButton;
use slint::{ComponentHandle, ModelRc, VecModel};

slint::include_modules!();

fn item(name: &str, action: &str) -> AddonItem {
    AddonItem {
        name: name.into(),
        installed: "1.0".into(),
        available: "1.1".into(),
        state: AddonState::Outdated,
        state_text: "Versión nueva".into(),
        action: action.into(),
    }
}

fn buttons(window: &MainWindow, label: &str) -> Vec<ElementHandle> {
    let mut found: Vec<ElementHandle> = ElementHandle::find_by_accessible_label(window, label)
        .filter(|b| b.accessible_role() == Some(i_slint_backend_testing::AccessibleRole::Button))
        .collect();
    found.sort_by(|a, b| a.absolute_position().y.total_cmp(&b.absolute_position().y));
    found
}

#[test]
fn external_rows_and_question() {
    i_slint_backend_testing::init_no_event_loop();
    let window = MainWindow::new().unwrap();
    window.window().set_size(slint::LogicalSize::new(820.0, 620.0));
    window.set_addons(ModelRc::new(VecModel::from(vec![item("RaidStyleFrames", "Actualizar")])));
    window.set_externals(ModelRc::new(VecModel::from(vec![item("ForeverMogIt", "Actualizar")])));
    window.show().unwrap();

    let log = Rc::new(RefCell::new(Vec::<String>::new()));
    { let l = log.clone(); window.on_install(move |n| l.borrow_mut().push(format!("install {n}"))); }
    { let l = log.clone(); window.on_install_external(move |n| l.borrow_mut().push(format!("ask {n}"))); }
    { let l = log.clone(); window.on_update_all(move || l.borrow_mut().push("all".into())); }
    { let l = log.clone(); window.on_dialog_accepted(move || l.borrow_mut().push("accepted".into())); }
    { let l = log.clone(); window.on_dialog_closed(move || l.borrow_mut().push("closed".into())); }
    { let l = log.clone(); window.on_dialog_link_clicked(move || l.borrow_mut().push("link".into())); }

    let rows = buttons(&window, "Actualizar");
    assert_eq!(rows.len(), 2, "one button per row");
    rows[0].mock_single_click(PointerEventButton::Left);
    rows[1].mock_single_click(PointerEventButton::Left);
    buttons(&window, "Actualizar todo")[0].mock_single_click(PointerEventButton::Left);
    assert_eq!(*log.borrow(), ["install RaidStyleFrames", "ask ForeverMogIt", "all"]);
    assert!(buttons(&window, "Cancelar").is_empty(), "no question yet");

    // The question: its accept button, "Cancelar" and the link.
    log.borrow_mut().clear();
    window.set_dialog_title("¿Actualizar Forever MogIt 1.1?".into());
    window.set_dialog_text("texto".into());
    window.set_dialog_accept("Confirmar".into());
    window.set_dialog_link("Abrir su página en CurseForge".into());
    buttons(&window, "Confirmar")[0].mock_single_click(PointerEventButton::Left);
    buttons(&window, "Cancelar")[0].mock_single_click(PointerEventButton::Left);
    buttons(&window, "Abrir su página en CurseForge")[0].mock_single_click(PointerEventButton::Left);
    assert_eq!(*log.borrow(), ["accepted", "closed", "link"]);

    // A plain message keeps its single "Aceptar".
    window.set_dialog_accept("".into());
    window.set_dialog_link("".into());
    assert_eq!(buttons(&window, "Aceptar").len(), 1);
    assert!(buttons(&window, "Cancelar").is_empty());
}
