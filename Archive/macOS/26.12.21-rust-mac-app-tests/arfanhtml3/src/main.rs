mod catalog;
#[path = "../tests/live/checks.rs"]
mod live_checks;
mod settings;
use rune::{MenuItem, Shortcut, Tx};
use std::sync::{
    OnceLock,
    atomic::{AtomicBool, Ordering},
};
static TOGGLE: AtomicBool = AtomicBool::new(false);
static WAKE: OnceLock<Waker> = OnceLock::new();
extern "C" fn click() {
    TOGGLE.fetch_xor(true, Ordering::Relaxed);
    if let Some(w) = WAKE.get() {
        w()
    }
}

use catalog::{Entry, Library};
use rune::{AppSpec, Cx, El, ScrollSpec, TextEdit, Waker, col, el, row, text, text_input, tok};
use sha2::{Digest, Sha256};
use std::{
    ffi::{CStr, CString, c_char},
    sync::mpsc::{self, Receiver},
};
const WIDTH: f32 = 244.;
unsafe extern "C" {
    fn install_controls(toggle: extern "C" fn());
    fn page_width(inset: f64);
    fn page_clear();
    fn page_open(
        address: *const c_char,
        id: *const c_char,
        port: u16,
        inset: f64,
        check: extern "C" fn(*const c_char, u16) -> bool,
    ) -> bool;
}
extern "C" fn check(ptr: *const c_char, port: u16) -> bool {
    // Swift lends a null-terminated URL for the duration of this callback.
    unsafe { CStr::from_ptr(ptr) }
        .to_str()
        .is_ok_and(|s| catalog::allowed(s, port))
}
struct State {
    libs: Vec<Library>,
    note: String,
    settings: Option<rune::WindowHandle>,
    launch: Option<Receiver<(Library, Result<String, String>)>>,
    lib: Library,
    apps: Vec<Entry>,
    active: Option<String>,
    query: TextEdit,
    hidden: bool,
    menu: bool,
    status: String,
    wake: Option<Waker>,
    pending: Option<Receiver<Result<Vec<Entry>, String>>>,
}
impl State {
    fn new() -> Self {
        let libs = Library::saved();
        Self {
            lib: libs.first().cloned().unwrap_or_default(),
            libs,
            note: "Removing a library leaves its files and server untouched.".into(),
            settings: None,
            launch: None,
            apps: vec![],
            active: None,
            query: TextEdit::new(""),
            hidden: false,
            menu: false,
            status: String::new(),
            wake: None,
            pending: None,
        }
    }
    fn refresh(&mut self) {
        let Some(wake) = self.wake.clone() else {
            return;
        };
        if self.libs.is_empty() {
            self.pending = None;
            self.status = "Open Settings to add a library".into();
            return;
        }
        let lib = self.lib.clone();
        self.status = "Checking library…".into();
        let (tx, rx) = mpsc::channel();
        self.pending = Some(rx);
        std::thread::spawn(move || {
            let _ = tx.send(lib.fetch());
            wake();
        });
    }
    fn switch(&mut self, lib: Library) {
        self.menu = false;
        if lib != self.lib {
            unsafe { page_clear() };
            self.lib = lib;
            self.active = None;
            self.apps.clear();
            self.query = TextEdit::new("");
        }
        self.refresh()
    }
    fn poll(&mut self) -> bool {
        let mut changed = false;
        if TOGGLE.swap(false, Ordering::Relaxed) {
            self.toggle();
            changed = true;
        }
        if let Some((lib, result)) = self.launch.as_ref().and_then(|rx| rx.try_recv().ok()) {
            self.launch = None;
            if result.is_ok() && lib == self.lib {
                self.refresh()
            }
            self.note = result.unwrap_or_else(|e| e);
            changed = true;
        }
        let Some(result) = self.pending.as_ref().and_then(|rx| rx.try_recv().ok()) else {
            return changed;
        };
        self.pending = None;
        match result {
            Ok(rows) => {
                self.status = format!("{} apps", rows.len());
                self.apps = rows;
            }
            Err(msg) => self.status = msg,
        }
        live_checks::open_test_page(self);
        true
    }
    fn inset(&self) -> f64 {
        if self.hidden { 0. } else { WIDTH as f64 }
    }
    fn toggle(&mut self) {
        self.hidden = !self.hidden;
        unsafe { page_width(self.inset()) }
    }
    fn open(&mut self, i: usize, link: Option<usize>) {
        let app = &self.apps[i];
        let path = link.map_or(&app.url, |n| &app.links[n].url);
        let address = CString::new(format!("{}{}", self.lib.base(), path)).unwrap();
        let hash = format!(
            "{:x}",
            Sha256::digest(format!("{}\0{}", self.lib.name(), app.id))
        );
        let id = CString::new(format!(
            "{}-{}-{}-{}-{}",
            &hash[..8],
            &hash[8..12],
            &hash[12..16],
            &hash[16..20],
            &hash[20..32]
        ))
        .unwrap();
        if unsafe {
            page_open(
                address.as_ptr(),
                id.as_ptr(),
                self.lib.port(),
                self.inset(),
                check,
            )
        } {
            self.active = Some(app.id.clone());
        } else {
            self.status = "Cannot open page".into()
        }
    }
}
fn view(s: &State, cx: &mut Cx<State>) -> El {
    let dark = cx.system_dark();
    let t = tok::theme(dark);
    let body = tok::type_::BODY;
    let icon = el()
        .key("toggle")
        .role("button")
        .label("Toggle sidebar")
        .focusable(true)
        .size(30., 26.)
        .absolute(77., 5.)
        .center()
        .radius(6.)
        .hover(t.hover)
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
        .on_press(|s: &mut State| s.toggle());
    let mut root = row().w_full().h_full().fill(t.bg);
    if !s.hidden {
        let mut side = col()
            .key("sidebar")
            .w(WIDTH)
            .h_full()
            .pt(44.)
            .px(10.)
            .pb(12.)
            .gap(7.)
            .border(1., t.separator);
        let line = |key: String, label: String| {
            row()
                .key(key)
                .role("button")
                .label(label.clone())
                .focusable(true)
                .w_full()
                .h(32.)
                .center_y()
                .px(9.)
                .radius(7.)
                .hover(t.hover)
                .child(text(label).font(body).color(t.text).truncate())
        };
        side = side.child(
            line("library".into(), format!("{}  ⌄", s.lib.name()))
                .on_press(|s: &mut State| s.menu = !s.menu),
        );
        if s.menu {
            for lib in s.libs.iter().cloned() {
                side = side.child(
                    line(lib.name().into(), lib.name().into())
                        .on_press(move |s: &mut State| s.switch(lib.clone())),
                )
            }
            side = side.child(
                line("settings".into(), "Library Settings…".into())
                    .on_press(|s: &mut State, tx: &mut Tx| s.settings(tx)),
            );
            if !s.libs.is_empty() {
                side = side.child(
                    line("finder".into(), "Show folder in Finder".into()).on_press(
                        |s: &mut State| {
                            let _ = std::process::Command::new("/usr/bin/open")
                                .arg(&s.lib.folder)
                                .spawn();
                        },
                    ),
                );
            }
        }
        side = side.child(
            text_input(&s.query, body)
                .key("search")
                .label("Search apps")
                .single_line()
                .h(32.)
                .px(9.)
                .radius(7.)
                .fill(t.hover)
                .color(t.text)
                .placeholder("Search apps", t.text_secondary)
                .on_edit(|s: &mut State| &mut s.query),
        );
        let q = s.query.text.to_lowercase();
        let mut list = col()
            .key("apps")
            .grow(1.)
            .min_h(0.)
            .scroll(ScrollSpec::default())
            .gap(3.);
        for (i, a) in s.apps.iter().enumerate() {
            if !format!(
                "{} {} {} {} {}",
                a.name,
                a.about,
                a.group,
                a.tags.join(" "),
                a.url
            )
            .to_lowercase()
            .contains(&q)
            {
                continue;
            }
            let selected = s.active.as_ref() == Some(&a.id);
            let mut item = line(format!("app:{}", a.id), a.name.clone())
                .on_press(move |s: &mut State| s.open(i, None));
            if selected {
                item = item.fill(t.control_off)
            }
            list = list.child(item);
            if selected {
                for (j, l) in a.links.iter().enumerate() {
                    list = list.child(
                        line(format!("link:{i}:{j}"), format!("   ↳ {}", l.label))
                            .on_press(move |s: &mut State| s.open(i, Some(j))),
                    )
                }
            }
        }
        side = side.child(list).child(
            line("refresh".into(), format!("↻  {}", s.status))
                .on_press(|s: &mut State| s.refresh()),
        );
        root = root.child(side);
    }
    if s.active.is_none() {
        root = root.child(
            col()
                .grow(1.)
                .h_full()
                .center()
                .gap(8.)
                .child(
                    text(s.lib.name().to_owned())
                        .font(tok::type_::TITLE)
                        .color(t.text),
                )
                .child(
                    text(
                        if s.apps.is_empty() {
                            s.status.as_str()
                        } else {
                            "Choose an app from the sidebar"
                        }
                        .to_owned(),
                    )
                    .font(body)
                    .color(t.text_secondary),
                ),
        );
    }
    root.child(icon)
}
fn main() {
    if live_checks::catalog_requested() {
        return;
    }
    rune::App::new(AppSpec {
        min_size: Some((560., 360.)),
        setup: Some(|s: &mut State, w| {
            let _ = WAKE.set(w.clone());
            unsafe { install_controls(click) };
            s.wake = Some(w);
            s.refresh()
        }),
        poll: Some(|s, _, _| s.poll()),
        ..AppSpec::new("ArfanHtml3", (1180., 780.), State::new, view)
    })
    .chrome(rune::Chrome {
        full_size_content: true,
        traffic_lights: Some((9., 11.)),
        drag_regions: false,
    })
    .menu_item(
        MenuItem::new("Settings…", |s: &mut State, tx: &mut Tx| s.settings(tx))
            .id("settings")
            .key_equivalent("mod+,".parse::<Shortcut>().unwrap()),
    )
    .menu_item(
        MenuItem::new("Quit ArfanHtml3", |_: &mut State, tx: &mut Tx| tx.quit())
            .id("quit")
            .key_equivalent("mod+q".parse::<Shortcut>().unwrap()),
    )
    .run();
}
