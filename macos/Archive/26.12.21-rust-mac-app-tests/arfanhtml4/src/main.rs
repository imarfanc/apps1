mod catalog;
#[cfg(feature = "live-tests")]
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
use rune::{AppSpec, Cx, El, Waker, col, el, row, text, tok};
use sha2::{Digest, Sha256};
use std::{
    ffi::{CStr, CString, c_char},
    sync::mpsc::{self, Receiver},
};
const WIDTH: f32 = 244.;
unsafe extern "C" {
    fn install_ui(callback: extern "C" fn(*const c_char), width: f64);
    fn update_ui(json: *const c_char);
    fn show_settings();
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
#[derive(serde::Deserialize)]
struct Action {
    action: String,
    #[serde(default)]
    id: String,
    link: Option<usize>,
    library: Option<String>,
}
static ACTIONS: std::sync::Mutex<Vec<Action>> = std::sync::Mutex::new(Vec::new());
extern "C" fn receive(raw: *const c_char) {
    // Swift provides a borrowed JSON string only from an authorized local document.
    if let Ok(action) = serde_json::from_slice(unsafe { CStr::from_ptr(raw) }.to_bytes()) {
        ACTIONS.lock().unwrap().push(action);
        if let Some(w) = WAKE.get() {
            w()
        }
    }
}
struct State {
    libs: Vec<Library>,
    note: String,
    launch: Option<Receiver<(Library, Result<String, String>)>>,
    lib: Library,
    apps: Vec<Entry>,
    active: Option<String>,
    hidden: bool,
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
            launch: None,
            apps: vec![],
            active: None,
            hidden: false,
            status: String::new(),
            wake: None,
            pending: None,
        }
    }
    fn publish(&self) {
        let state = serde_json::json!({"libraries":self.libs,"library":self.lib.name,"apps":self.apps,"active":self.active,"status":self.status,"note":self.note,"busy":self.launch.is_some(),"hidden":self.hidden});
        let json = CString::new(state.to_string()).unwrap();
        unsafe { update_ui(json.as_ptr()) }
    }
    fn handle(&mut self, a: Action) {
        let index = self.libs.iter().position(|lib| lib.name == a.id);
        match a.action.as_str() {
            "settings" => unsafe { show_settings() },
            "refresh" => self.refresh(),
            "add" => self.add(),
            "remove" => {
                if let Some(i) = index {
                    self.remove(i)
                }
            }
            "run" => {
                if let Some(i) = index {
                    self.run_server(i)
                }
            }
            "switch" => {
                if let Some(i) = index {
                    self.switch(self.libs[i].clone())
                }
            }
            "finder" if !self.libs.is_empty() => {
                let _ = std::process::Command::new("/usr/bin/open")
                    .arg(&self.lib.folder)
                    .spawn();
            }
            "open" if a.library.as_ref() == Some(&self.lib.name) => {
                if let Some(i) = self.apps.iter().position(|item| item.id == a.id)
                    && a.link.is_none_or(|j| j < self.apps[i].links.len())
                {
                    self.open(i, a.link)
                }
            }
            _ => {}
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
        if lib != self.lib {
            unsafe { page_clear() };
            self.lib = lib;
            self.active = None;
            self.apps.clear();
        }
        self.refresh()
    }
    fn poll(&mut self) -> bool {
        let mut changed = false;
        let actions = std::mem::take(&mut *ACTIONS.lock().unwrap());
        for action in actions {
            self.handle(action);
            changed = true;
        }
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
            if changed {
                self.publish()
            }
            return changed;
        };
        self.pending = None;
        match result {
            Ok(rows) => {
                self.status = format!("{} apps", rows.len());
                self.apps = rows;
            }
            Err(msg) => {
                // Don't close the page: it may contain unsaved edits.
                self.apps.clear();
                self.status = msg;
            }
        }
        self.publish();
        #[cfg(feature = "live-tests")]
        live_checks::open_test_page(self);
        true
    }
    fn inset(&self) -> f64 {
        if self.hidden { 0. } else { WIDTH as f64 }
    }
    fn toggle(&mut self) {
        self.hidden = !self.hidden;
        unsafe { page_width(self.inset()) };
        self.publish();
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
        root = root.child(el().w(WIDTH).h_full());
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
    #[cfg(feature = "live-tests")]
    if live_checks::catalog_requested() {
        return;
    }
    rune::App::new(AppSpec {
        min_size: Some((560., 360.)),
        setup: Some(|s: &mut State, w| {
            let _ = WAKE.set(w.clone());
            unsafe {
                install_controls(click);
                install_ui(receive, WIDTH as f64)
            };
            s.wake = Some(w);
            s.refresh();
            s.publish()
        }),
        poll: Some(|s, _, _| s.poll()),
        ..AppSpec::new("ArfanHtml4", (1180., 780.), State::new, view)
    })
    .chrome(rune::Chrome {
        full_size_content: true,
        traffic_lights: Some((9., 11.)),
        drag_regions: true,
    })
    .menu_item(
        MenuItem::new("Settings…", |_: &mut State, _: &mut Tx| unsafe {
            show_settings()
        })
        .id("settings")
        .key_equivalent("mod+,".parse::<Shortcut>().unwrap()),
    )
    .menu_item(
        MenuItem::new("Quit ArfanHtml4", |_: &mut State, tx: &mut Tx| tx.quit())
            .id("quit")
            .key_equivalent("mod+q".parse::<Shortcut>().unwrap()),
    )
    .run();
}
