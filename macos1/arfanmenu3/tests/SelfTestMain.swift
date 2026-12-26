import Foundation

@main
enum SelfTestMain {
    @MainActor
    static func main() {
        signal(SIGPIPE, SIG_IGN) // As in the app: script stdin writes may hit a closed pipe.
        if CommandLine.arguments.contains(AppPaletteMenuItemsSelfTest.fixtureArgument) { AppPaletteMenuItemsSelfTest.runFixture() }
        exit(SelfTest.run() ? 0 : 1)
    }
}
