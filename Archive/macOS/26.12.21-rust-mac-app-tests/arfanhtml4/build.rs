use std::{env, fs, process::Command};
fn main() {
    println!("cargo:rerun-if-changed=Sources");
    let out = env::var("OUT_DIR").unwrap();
    let mut swift = Command::new("swiftc");
    swift.args([
        "-emit-library",
        "-module-name",
        "NativeLibrary",
        "-Xlinker",
        "-install_name",
        "-Xlinker",
        "@rpath/libNativeLibrary.dylib",
        "-o",
        &format!("{out}/libNativeLibrary.dylib"),
    ]);
    for file in fs::read_dir("Sources").unwrap() {
        let p = file.unwrap().path();
        if p.extension().is_some_and(|e| e == "swift") {
            swift.arg(p);
        }
    }
    println!("cargo:rerun-if-changed=tests/live/WebKit.swift");
    if env::var_os("CARGO_FEATURE_LIVE_TESTS").is_some() {
        swift.args(["-D", "LIVE_TESTS", "tests/live/WebKit.swift"]);
    }
    assert!(swift.status().unwrap().success());
    println!("cargo:rustc-link-search=native={out}");
    println!("cargo:rustc-link-lib=dylib=NativeLibrary");
    println!("cargo:rustc-link-arg=-Wl,-rpath,@executable_path/../Frameworks");
    println!("cargo:rustc-env=BRIDGE_DIR={out}");
}
