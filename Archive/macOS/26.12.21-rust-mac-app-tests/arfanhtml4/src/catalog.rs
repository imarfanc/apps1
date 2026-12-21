use percent_encoding::percent_decode_str;
use serde::Deserialize;
use std::{collections::HashSet, time::Duration};
use url::Url;
#[derive(Clone, Debug, Default, PartialEq, serde::Serialize, Deserialize)]
pub struct Library {
    pub name: String,
    pub port: u16,
    pub preview: String,
    pub folder: std::path::PathBuf,
}
impl Library {
    pub fn name(&self) -> &str {
        if self.name.is_empty() {
            "Add a library"
        } else {
            &self.name
        }
    }
    pub fn port(&self) -> u16 {
        self.port
    }
    fn identity(&self) -> &str {
        &self.preview
    }
    pub fn base(&self) -> String {
        format!("http://127.0.0.1:{}", self.port)
    }
    pub fn fetch(&self) -> Result<Vec<Entry>, String> {
        let config = ureq::Agent::config_builder()
            .proxy(None)
            .max_redirects(0)
            .timeout_global(Some(Duration::from_secs(8)))
            .build();
        let mut res = ureq::Agent::new_with_config(config)
            .get(format!("{}/catalog.json", self.base()))
            .call()
            .map_err(|_| format!("No catalog on port {}", self.port()))?;
        let h = res.headers();
        if res.status() != 200
            || h.get("x-preview").and_then(|v| v.to_str().ok()) != Some(self.identity())
            || !h
                .get("content-type")
                .and_then(|v| v.to_str().ok())
                .is_some_and(|v| v.split(';').next() == Some("application/json"))
        {
            return Err("Unexpected library server".into());
        }
        let bytes = res
            .body_mut()
            .with_config()
            .limit(8 * 1024 * 1024)
            .read_to_vec()
            .map_err(|_| "Cannot read catalog")?;
        let c: Catalog = serde_json::from_slice(&bytes).map_err(|_| "Invalid catalog")?;
        let mut ids = HashSet::new();
        let mut urls = HashSet::new();
        if c.schema_version != 1
            || c.server.port != self.port()
            || c.server.preview != self.identity()
            || !c.rows.iter().all(|a| {
                !a.id.is_empty()
                    && !a.name.is_empty()
                    && ids.insert(&a.id)
                    && urls.insert(&a.url)
                    && valid_path(&a.url)
                    && a.links.iter().all(|l| valid_path(&l.url))
            })
        {
            return Err("Invalid library entries".into());
        }
        Ok(c.rows)
    }
}
#[derive(Deserialize)]
struct Catalog {
    schema_version: u32,
    server: Server,
    rows: Vec<Entry>,
}
#[derive(Deserialize)]
struct Server {
    port: u16,
    preview: String,
}
#[derive(Deserialize, serde::Serialize, Debug)]
pub struct Entry {
    pub id: String,
    pub name: String,
    pub url: String,
    pub about: String,
    pub tags: Vec<String>,
    pub group: String,
    pub links: Vec<Link>,
}
#[derive(Deserialize, serde::Serialize, Debug)]
pub struct Link {
    pub label: String,
    pub url: String,
}
fn valid_path(path: &str) -> bool {
    let Ok(decoded) = percent_decode_str(path).decode_utf8() else {
        return false;
    };
    path.starts_with("/HTML/")
        && !path.contains(['?', '#'])
        && !decoded.contains(['\\', '\0'])
        && !decoded.split('/').any(|p| p.starts_with('.'))
        && !decoded
            .as_bytes()
            .windows(3)
            .any(|b| b[0] == b'%' && b[1].is_ascii_hexdigit() && b[2].is_ascii_hexdigit())
}
pub fn allowed(raw: &str, port: u16) -> bool {
    Url::parse(raw).is_ok_and(|u| {
        u.scheme() == "http"
            && u.host_str() == Some("127.0.0.1")
            && u.port_or_known_default() == Some(port)
            && u.username().is_empty()
            && u.password().is_none()
            && valid_path(u.path())
    })
}

#[cfg(test)]
#[path = "../tests/unit/catalog.rs"]
mod tests;
