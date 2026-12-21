use super::{Library, State};
use rune::{Cx, El, ScrollSpec, SharedWindowSpec, Tx, col, row, text, tok};
use serde::Deserialize;
use std::{
    fs,
    path::{Path, PathBuf},
    process::Command,
};
#[derive(Deserialize)]
struct Manifest {
    library: Name,
    server: Server,
}
#[derive(Deserialize)]
struct Name {
    name: String,
}
#[derive(Deserialize)]
struct Server {
    port: u16,
    preview: String,
}
fn file() -> PathBuf {
    PathBuf::from(std::env::var_os("HOME").unwrap())
        .join("Library/Application Support/ArfanHtml3/libraries.json")
}
impl Library {
    pub fn read(folder: &Path) -> Result<Self, String> {
        let folder = folder.canonicalize().map_err(|_| "Folder unavailable")?;
        let path = folder.join("_library.yaml");
        if !fs::metadata(&path).is_ok_and(|m| m.is_file() && m.len() < 65536) {
            return Err("Choose a library containing _library.yaml".into());
        }
        let m: Manifest =
            serde_yaml_ng::from_slice(&fs::read(path).map_err(|_| "Cannot read manifest")?)
                .map_err(|_| "Invalid _library.yaml")?;
        if m.server.port == 0
            || m.library.name.trim().is_empty()
            || m.server.preview.is_empty()
            || !m.server.preview.is_ascii()
        {
            return Err("Invalid library name, port or preview identity".into());
        }
        Ok(Self {
            folder,
            name: m.library.name,
            port: m.server.port,
            preview: m.server.preview,
        })
    }
    pub fn defaults() -> Vec<Self> {
        let base = PathBuf::from(std::env::var_os("HOME").unwrap()).join("Documents/github1");
        ["html-library1", "html-library2pr"]
            .iter()
            .filter_map(|name| Self::read(&base.join(name)).ok())
            .collect()
    }
    pub fn saved() -> Vec<Self> {
        match fs::read(file()) {
            Ok(data) => serde_json::from_slice(&data).unwrap_or_default(),
            Err(_) => Self::defaults(),
        }
    }
    fn start(&self) -> Result<String, String> {
        if self.fetch().is_ok() {
            return Ok(format!("{} is already running", self.name));
        }
        if std::net::TcpStream::connect((std::net::Ipv4Addr::LOCALHOST, self.port)).is_ok() {
            return Err("Port already in use".into());
        }
        let command = if self.folder.join("serve.sh").is_file() {
            "./serve.sh"
        } else if self.folder.join("serve.py").is_file() {
            "uv run serve.py"
        } else {
            return Err("No serve.sh or serve.py in this folder".into());
        };
        let script = r#"on run argv
 display dialog ("Run " & item 1 of argv & " in Rex?" & return & item 2 of argv) buttons {"Cancel", "Run"} default button "Run" cancel button "Cancel"
 tell application "Rex"
 activate
 run command (item 1 of argv) at (item 2 of argv)
 end tell
end run"#;
        let out = Command::new("/usr/bin/osascript")
            .args(["-e", script, command])
            .arg(&self.folder)
            .output()
            .map_err(|e| e.to_string())?;
        if !out.status.success() {
            return Err(String::from_utf8_lossy(&out.stderr).trim().to_string());
        }
        for _ in 0..20 {
            std::thread::sleep(std::time::Duration::from_millis(400));
            if self.fetch().is_ok() {
                return Ok(format!("{} is running", self.name));
            }
        }
        Err("Check Rex for startup progress, then refresh the catalog".into())
    }
}
impl State {
    fn save(&mut self, libs: Vec<Library>) -> bool {
        let dest = file();
        let temp = dest.with_extension("tmp");
        if let Err(e) = fs::create_dir_all(dest.parent().unwrap())
            .and_then(|_| fs::write(&temp, serde_json::to_vec_pretty(&libs)?))
            .and_then(|_| fs::rename(&temp, dest))
        {
            self.note = e.to_string();
            return false;
        }
        self.libs = libs;
        true
    }
    fn add(&mut self) {
        let Ok(out) = Command::new("/usr/bin/osascript")
            .args([
                "-e",
                "POSIX path of (choose folder with prompt \"Choose an HTML library folder\")",
            ])
            .output()
        else {
            return;
        };
        if !out.status.success() {
            return;
        }
        let folder = String::from_utf8_lossy(&out.stdout);
        match Library::read(Path::new(folder.trim_end())) {
            Ok(lib) => {
                if self
                    .libs
                    .iter()
                    .any(|l| l.folder == lib.folder || l.port == lib.port || l.name == lib.name)
                {
                    self.note = "Folder, name or port already registered".into();
                    return;
                }
                let mut libs = self.libs.clone();
                libs.push(lib.clone());
                if self.save(libs) {
                    self.note = format!("Added {}", lib.name);
                    if self.libs.len() == 1 {
                        self.switch(lib)
                    }
                }
            }
            Err(e) => self.note = e,
        }
    }
    fn remove(&mut self, i: usize) {
        let mut libs = self.libs.clone();
        let old = libs.remove(i);
        if self.save(libs) {
            self.note = format!("Removed {} from the list only", old.name);
            if self.lib == old {
                self.switch(self.libs.first().cloned().unwrap_or_default())
            }
        }
    }
    fn run_server(&mut self, i: usize) {
        if self.launch.is_some() {
            return;
        }
        let lib = self.libs[i].clone();
        let wake = self.wake.clone().unwrap();
        let (tx, rx) = std::sync::mpsc::channel();
        self.launch = Some(rx);
        self.note = format!("Checking {}…", lib.name);
        std::thread::spawn(move || {
            let result = lib.start();
            let _ = tx.send((lib, result));
            wake()
        });
    }
    pub fn settings(&mut self, tx: &mut Tx) {
        if let Some(handle) = &self.settings
            && !handle.is_closed()
        {
            handle.focus();
            return;
        }
        self.settings = Some(
            tx.open_shared_window(
                SharedWindowSpec::new("settings", "Library Settings", (590., 400.), view)
                    .min_size((490., 320.))
                    .centered(),
            ),
        );
    }
}
fn view(s: &State, cx: &mut Cx<State>) -> El {
    let t = tok::theme(cx.system_dark());
    let font = tok::type_::BODY;
    let button = |key: String, title: &'static str| {
        row()
            .key(key)
            .role("button")
            .label(title)
            .focusable(true)
            .px(11.)
            .h(30.)
            .radius(7.)
            .center()
            .fill(t.hover)
            .hover(t.control_off)
            .child(text(title).font(font).color(t.text))
    };
    let mut list = col()
        .grow(1.)
        .min_h(0.)
        .gap(10.)
        .scroll(ScrollSpec::default());
    for (i, l) in s.libs.iter().enumerate() {
        list = list.child(
            col()
                .gap(5.)
                .px(12.)
                .py(10.)
                .border(1., t.separator)
                .radius(10.)
                .child(
                    row()
                        .center_y()
                        .gap(8.)
                        .child(
                            text(format!("{}  ·  {}", l.name, l.port))
                                .grow(1.)
                                .truncate()
                                .font(font)
                                .color(t.text),
                        )
                        .child(
                            button(format!("run-{i}"), "Run in Rex")
                                .on_press(move |s: &mut State| s.run_server(i)),
                        )
                        .child(
                            button(format!("remove-{i}"), "Remove")
                                .on_press(move |s: &mut State| s.remove(i)),
                        ),
                )
                .child(
                    text(l.folder.display().to_string())
                        .font(font)
                        .color(t.text_secondary)
                        .truncate(),
                ),
        )
    }
    col()
        .w_full()
        .h_full()
        .fill(t.bg)
        .pt(40.)
        .px(20.)
        .pb(16.)
        .gap(14.)
        .child(
            row()
                .center_y()
                .child(
                    text("Libraries")
                        .font(tok::type_::TITLE)
                        .color(t.text)
                        .grow(1.),
                )
                .child(button("add".into(), "+ Add Library…").on_press(|s: &mut State| s.add())),
        )
        .child(list)
        .child(text(s.note.clone()).font(font).color(t.text_secondary))
}
