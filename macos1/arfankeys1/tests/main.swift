import AppKit

_ = NSApplication.shared
do {
    try selfTest()
} catch {
    fputs("SELFTEST FAILED: \(error)\n", stderr)
    exit(1)
}
