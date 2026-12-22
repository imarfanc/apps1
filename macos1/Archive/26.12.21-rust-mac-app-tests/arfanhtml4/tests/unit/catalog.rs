use super::*;
#[test]
fn library_only() {
    assert!(allowed(
        "http://127.0.0.1:8123/HTML/example%20app/?x=1",
        8123
    ));
    for s in [
        "data:text/html,x",
        "about:blank",
        "blob:http://localhost/x",
        "http://127.0.0.1:8124/HTML/x",
        "https://example.com/HTML/a",
        "http://127.0.0.1:8123/HTML/%252e%252e/private",
    ] {
        assert!(!allowed(s, 8123))
    }
}
#[test]
fn reject_bad_paths() {
    for s in [
        "//example.com/HTML/a",
        "/HTML/../x",
        "/HTML/%2e%2e/x",
        "/HTML/.hidden",
        "/HTML/a?x",
    ] {
        assert!(!valid_path(s))
    }
}
#[test]
fn default_http_port() {
    assert!(allowed("http://127.0.0.1/HTML/app/", 80));
    assert!(allowed("http://127.0.0.1:80/HTML/app/", 80));
    assert!(!allowed("http://127.0.0.1/HTML/app/", 8123));
}
