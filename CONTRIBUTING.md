# Contributing

Thanks for helping improve **OrbitIsland·环屿** (based on the open-source [`codex-pacer`](https://github.com/RyanZhangNTU/codex-pacer) project), a native macOS app written in SwiftUI and AppKit.

## Before you start

- Read [README.md](README.md) (or [README.en.md](README.en.md)) to understand the 8-module panoramic Dynamic Island architecture and local setup.
- For larger changes, open an issue first so we can align on the approach.

## Local Build & Packaging (macOS 14+, Swift 6+)

```sh
# Optional: create a persistent local signing certificate so Accessibility permissions survive rebuilds
bash scripts/native/setup-local-signing.sh

# Build release app bundle -> dist/OrbitIsland·环屿.app
bash scripts/native/build-fast.sh

# Package distributable DMG -> dist/OrbitIsland-1.0.0-macOS.dmg
bash scripts/native/build-dmg.sh
```

You can also run `--demo` on the built binary to launch with sample data.

## Privacy

Never include credentials, account identifiers, or private task content in issues, logs, or screenshots. Use synthetic data.

## Reporting problems

Report bugs with the app version, macOS version, architecture (Apple Silicon / Intel), reproduction steps, and redacted screenshots. Report security vulnerabilities privately as described in [SECURITY.md](SECURITY.md).
