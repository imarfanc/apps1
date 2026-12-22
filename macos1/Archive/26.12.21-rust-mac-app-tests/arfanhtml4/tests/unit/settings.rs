use super::*;
#[test]
fn saved_metadata_and_launchers_are_revalidated() {
    let folder = std::env::temp_dir().join(format!("arf4-library-{}", std::process::id()));
    fs::create_dir(&folder).unwrap();
    let folder = folder.canonicalize().unwrap();
    let manifest = folder.join("_library.yaml");
    fs::write(
        &manifest,
        "library:\n  name: demo\nserver:\n  port: 80\n  preview: good\n",
    )
    .unwrap();
    let record = serde_json::json!({"folder":folder,"name":"bad","preview":"bad","port":1234});
    let data = serde_json::to_vec(&[&record, &record]).unwrap();
    let libs = Library::restore(&data).unwrap();
    assert_eq!(libs.len(), 1);
    let lib = &libs[0];
    assert_eq!(lib.name, "demo");
    assert_eq!(lib.port, 80);
    assert_eq!(lib.preview, "good");
    let sh = folder.join("serve.sh");
    let py = folder.join("serve.py");
    std::os::unix::fs::symlink(&manifest, &sh).unwrap();
    assert!(lib.launcher().is_err());
    fs::remove_file(&sh).unwrap();
    fs::write(&sh, "").unwrap();
    assert_eq!(lib.launcher().unwrap().0, "./serve.sh");
    fs::write(py, "").unwrap();
    assert_eq!(lib.launcher().unwrap().0, "uv run serve.py");
    fs::remove_file(manifest).unwrap();
    assert!(lib.launcher().is_err());
    assert!(Library::restore(&data).unwrap().is_empty());
    fs::remove_dir_all(folder).unwrap();
}
