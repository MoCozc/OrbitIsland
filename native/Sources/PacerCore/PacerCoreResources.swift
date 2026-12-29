import Foundation

/// Resolves PacerCore's resource bundle across both Xcode and SwiftPM CommandLineTools `.app` builds.
/// SwiftPM's generated `Bundle.module` on CommandLineTools looks at `Bundle.main.bundleURL` rather than
/// `Contents/Resources`, so checking `Bundle.main.url(forResource:withExtension:)` first avoids crashing
/// when packaged inside a macOS `.app` bundle.
public enum PacerCoreResources {
    public static let bundle: Bundle = {
        for name in ["CodexPacerIsland_PacerCore", "CodexPacerPortable_PacerCore"] {
            if let url = Bundle.main.url(forResource: name, withExtension: "bundle"),
               let found = Bundle(url: url) {
                return found
            }
            let rootCandidate = Bundle.main.bundleURL.appendingPathComponent("\(name).bundle")
            if let found = Bundle(url: rootCandidate) {
                return found
            }
        }
        return Bundle.module
    }()
}
