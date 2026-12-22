use super::{Library, State};

pub(super) fn catalog_requested() -> bool {
    if std::env::args().any(|a| a == "--catalog-test") {
        println!("{} entries", Library::defaults()[0].fetch().unwrap().len());
        return true;
    }
    false
}

pub(super) fn open_test_page(state: &mut State) {
    if std::env::var_os("ARFAN_TEST").is_some() {
        let index = state
            .apps
            .iter()
            .position(|a| a.name == "Contrast")
            .expect("Contrast test page");
        state.open(index, None);
    }
}
