use rune::{AppSpec, Cx, El, col, el, tok};
unsafe extern "C" {
    fn watch_window();
    fn toggle_sidebar();
    fn web_tests() -> i32;
}
#[derive(Default)]
struct Library;
fn view(_: &Library, _: &mut Cx<Library>) -> El {
    let t = tok::theme(false);
    let toolbar = el()
        .key("sidebar")
        .role("button")
        .label("Toggle Sidebar")
        .focusable(true)
        .size(30., 26.)
        .absolute(77., 5.)
        .center()
        .radius(6.)
        .child(
            el().size(17., 13.)
                .radius(3.)
                .fill(t.text)
                .child(
                    el().absolute(1.5, 1.5)
                        .size(14., 10.)
                        .radius(1.5)
                        .fill(t.bg),
                )
                .child(el().absolute(5., 1.).size(1.5, 11.).fill(t.text)),
        )
        .on_press(|_: &mut Library| unsafe { toggle_sidebar() });
    // AppKit covers the space below this row with the native split view.
    col().w_full().h_full().fill(t.bg).child(toolbar)
}
fn main() {
    if std::env::args().any(|a| a == "--selftest") {
        std::process::exit(unsafe { web_tests() });
    }
    unsafe { watch_window() };
    rune::run(AppSpec::new(
        "ArfanHtml2",
        (1180., 780.),
        Library::default,
        view,
    ));
}
