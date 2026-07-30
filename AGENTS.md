# Agent Guide for marklip

## Scope and intent

- This is a monorepo for one product in two languages: the `marklip` CLI in Rust
  (`cli/`) and "Marklip Launcher", a macOS status bar app in Swift (`launcher/`).
- marklip is a cross-platform CLI tool that converts clipboard content between Markdown and HTML via subcommands `to-html` and `to-md`; it has no stdin/stdout I/O path.
- Primary development happens on macOS, but the CLI is intended to run anywhere `clipboard-rs` and `notify-rust` have working backends (macOS, Linux, Windows). The launcher is macOS-only.
- The CLI is embedded in the app bundle at `Contents/Resources/bin/marklip`, so one Homebrew cask installs both and the launcher never depends on `PATH`. Do not reintroduce a `PATH`-only lookup as the primary path, and do not move the CLI into `Contents/MacOS` — from there its notification backend hangs instead of exiting (`docs/ISSUE.ja.md`).

## Error and messaging rules

- Exit codes: 1 when the required clipboard format is missing, 2 on conversion failure, 255 for all other errors.
- All user-visible messages must be English. Respect `--quiet` and `--notify` precedence (notifications win over quiet; on notification failure, fall back to stderr).

## Tech stack

- Rust; use `clipboard-rs` for clipboard access, `markdown` for Markdown→HTML, `strip_markdown` to derive plain text from Markdown, `htmd` for HTML→Markdown, and `notify-rust` (platform backends; mac uses `mac-notification-sys`).
- Clipboard encoding is assumed to be UTF-8.
- Swift Package Manager for the launcher — no Xcode project. AppKit + `UserNotifications`, no third-party dependencies.

## Build and checks

- Everything runs from the repository root via the `Makefile`: `make build`,
  `make check` (`cargo fmt`/`clippy` + `swift-format lint`), `make fix`.
- Building the app bundle needs a full Xcode 26+ (`actool` compiles the Icon
  Composer icon). See `docs/DEVELOP.md`.
- The version lives once, in `[workspace.package]` of the root `Cargo.toml`;
  `launcher/Resources/Info.plist` holds a `0.0.0` placeholder that the bundle
  script stamps at build time. Never hardcode a version anywhere else.

## Contribution notes

- Preserve the clipboard-only contract (no stdio data paths).
- Clear the clipboard before writing converted output to avoid mixed formats.
- `to-html` must write both HTML and plain text (the Markdown stripped via `strip_markdown`) to the clipboard so consumers can pick either flavor.
- When adding tests, prefer mocked clipboard interactions.
- The launcher invokes marklip with `--notify` and lets it post its own
  success/failure notifications; the launcher only reports spawn failures.
- codesign order in the bundle script matters: the embedded CLI is signed before
  the bundle. Anything written into the bundle after signing invalidates it.
