use super::{Library, State};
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
        .join("Library/Application Support/ArfanHtml4/libraries.json")
}
impl Library {
    pub fn read(folder: &Path) -> Result<Self, String> {
        let folder = folder.canonicalize().map_err(|_| "Folder unavailable")?;
        let path = folder.join("_library.yaml");
        if !fs::symlink_metadata(&path).is_ok_and(|m| m.is_file() && m.len() < 65536) {
            return Err("Choose a library containing _library.yaml".into());
        }
        let m: Manifest =
            serde_yaml_ng::from_slice(&fs::read(path).map_err(|_| "Cannot read manifest")?)
                .map_err(|_| "Invalid _library.yaml")?;
        if m.server.port == 0
            || m.library.name.trim().is_empty()
            || m.server.preview.is_empty()
            || !m.server.preview.bytes().all(|b| b.is_ascii_graphic())
            || m.library.name.chars().any(char::is_control)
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
    fn restore(data: &[u8]) -> Result<Vec<Self>, String> {
        // Persisted metadata is not authoritative: only canonical folders are references.
        #[derive(Deserialize)]
        struct Reference {
            folder: PathBuf,
        }
        let refs: Vec<Reference> =
            serde_json::from_slice(data).map_err(|_| "Invalid saved library list")?;
        let mut libs = Vec::<Self>::new();
        for item in refs {
            if !item.folder.is_absolute() {
                continue;
            }
            let Ok(lib) = Self::read(&item.folder) else {
                continue;
            };
            if lib.folder != item.folder
                || libs.iter().any(|other| {
                    other.folder == lib.folder || other.port == lib.port || other.name == lib.name
                })
            {
                continue;
            }
            libs.push(lib);
        }
        Ok(libs)
    }
    pub fn saved() -> Vec<Self> {
        match fs::symlink_metadata(file()) {
            Err(e) if e.kind() == std::io::ErrorKind::NotFound => Self::defaults(),
            Ok(m) if m.is_file() && m.len() <= 1024 * 1024 => fs::read(file())
                .ok()
                .and_then(|d| Self::restore(&d).ok())
                .unwrap_or_default(),
            _ => Vec::new(),
        }
    }
    fn launcher(&self) -> Result<(&'static str, PathBuf), String> {
        if Self::read(&self.folder)? != *self {
            return Err("Library changed. Re-add it before launching.".into());
        }
        for (name, cmd) in [("serve.py", "uv run serve.py"), ("serve.sh", "./serve.sh")] {
            let path = self.folder.join(name);
            match fs::symlink_metadata(&path) {
                Err(e) if e.kind() == std::io::ErrorKind::NotFound => continue,
                Ok(m) if m.is_file() && path.canonicalize().ok().as_ref() == Some(&path) => {
                    return Ok((cmd, path));
                }
                _ => return Err(format!("Expected a regular {name} inside the library")),
            }
        }
        Err("No serve.py or serve.sh in this folder".into())
    }
    fn start(&self) -> Result<String, String> {
        if Self::read(&self.folder)? != *self {
            return Err("Library changed. Re-add it before launching.".into());
        }
        if self.fetch().is_ok() {
            return Ok(format!("{} is already running", self.name));
        }
        if std::net::TcpStream::connect((std::net::Ipv4Addr::LOCALHOST, self.port)).is_ok() {
            return Err("Port already in use".into());
        }
        let (command, path) = self.launcher()?;
        let confirm = r#"on run argv
 display dialog ("Run " & (item 1 of argv) & " in Rex?" & return & (item 2 of argv)) buttons {"Cancel", "Run"} default button "Cancel" cancel button "Cancel"
end run"#;
        let response = Command::new("/usr/bin/osascript")
            .args(["-e", confirm, command])
            .arg(&self.folder)
            .output()
            .map_err(|e| e.to_string())?;
        if !response.status.success() {
            return Err("Server launch cancelled".into());
        }
        if self.launcher()? != (command, path) {
            return Err("Launcher changed during confirmation".into());
        }
        let script = r#"on run argv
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
        let wait = if command == "./serve.sh" { 120 } else { 30 };
        let deadline = std::time::Instant::now() + std::time::Duration::from_secs(wait);
        while std::time::Instant::now() < deadline {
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
    pub(super) fn add(&mut self) {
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
    pub(super) fn remove(&mut self, i: usize) {
        let mut libs = self.libs.clone();
        let old = libs.remove(i);
        if self.save(libs) {
            self.note = format!("Removed {} from the list only", old.name);
            if self.lib == old {
                self.switch(self.libs.first().cloned().unwrap_or_default())
            }
        }
    }
    pub(super) fn run_server(&mut self, i: usize) {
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
}

#[cfg(test)]
#[path = "../tests/unit/settings.rs"]
mod tests;
