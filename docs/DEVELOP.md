# Development Guide

Developer-facing notes for building, releasing, and understanding this repository.
For end-user installation and usage, see the [README](../README.md).

## Overview & Requirements

This is a monorepo for one product shipped as two artifacts:

- [`cli/`](../cli/) — the `marklip` CLI, a Rust binary (edition 2024, so Rust 1.85+).
- [`launcher/`](../launcher/) — "Marklip Launcher", a macOS status bar app in Swift,
  built with Swift Package Manager (there is no Xcode project). Deployment target
  macOS 13.0+ (`launcher/Package.swift`).

The launcher **embeds the CLI** in its app bundle at `Contents/Resources/bin/marklip`.
That is what lets a single Homebrew cask install both, and it removes the launcher's
dependence on `marklip` being on `PATH` — a GUI app launched from Finder or a
LaunchAgent inherits a minimal one. It deliberately does **not** live in
`Contents/MacOS`; see [ISSUE.ja.md](ISSUE.ja.md).

- **Xcode requirement:** compiling the Swift code only needs the Command Line
  Tools, but building the **app icon** requires a full **Xcode (actool >= 26)**.
  See [App Bundle & Icon Build](#app-bundle--icon-build).

## Build & Development Commands

All workflows go through the [Makefile](../Makefile) and are run from the
repository root:

| Command | Description |
| --- | --- |
| `make build` | Build the CLI and the release `.app` (CLI embedded, signed) via `launcher/Scripts/bundle-app.sh`. Output: `launcher/.build/release/Marklip Launcher.app` |
| `make build-cli` | Build the CLI alone for `aarch64-apple-darwin` |
| `make notarize` | Build, then notarize and staple the `.app` (needs a Developer ID signature and `NOTARY_*` env — see [Code Signing & Distribution](#code-signing--distribution)) |
| `make install` | Build and copy the `.app` to `~/Applications/` |
| `make run` | Build and `open` the app |
| `make debug` | `swift build` (debug) and run the raw executable — no bundle, so the launcher falls back to `marklip` on `PATH` |
| `make clean` | `cargo clean`, `swift package clean`, and remove the built `.app` |
| `make uninstall` | Remove the `.app` from `~/Applications/` |
| `make check` | `cargo fmt --check` + `cargo clippy -D warnings` + `swift-format lint --strict` — identical to CI |
| `make check-rust` / `make check-swift` | Either half on its own |
| `make fix` | `cargo fmt` + `swift-format format --in-place` |

Run `make check` before pushing; CI runs the same checks and will fail otherwise.

## Architecture

The CLI is a single file, [cli/src/main.rs](../cli/src/main.rs); see
[SPEC.md](SPEC.md) and [IMPLEMENTATION.md](IMPLEMENTATION.md).

Launcher dependency flow:

```
main.swift
  └─> AppDelegate
       └─> StatusBarController
            ├─> MarklipExecutor ──> NotificationManager
            └─> LaunchAgentManager ─> NotificationManager
```

Components (`launcher/Sources/MarklipLauncher/`):

- **main.swift** — entry point; creates an `NSApplication` with `.accessory`
  activation policy (no Dock icon).
- **AppDelegate** — app lifecycle; wires up managers and the controller.
- **StatusBarController** — builds the status bar menu and handles interactions.
- **MarklipExecutor** — resolves and runs `marklip` via `Process`; reports
  process-level failures as notifications.
- **LaunchAgentManager** — creates/removes the LaunchAgent plist in `~/Library/LaunchAgents/`.
- **NotificationManager** — wraps the `UserNotifications` framework (permission
  handling + foreground delivery via `UNUserNotificationCenterDelegate`).
- **Constants** — app name, command name, and the bundle id, which is read from
  [launcher/Resources/Info.plist](../launcher/Resources/Info.plist) via
  `Bundle.main.bundleIdentifier` rather than hardcoded. It is `nil` for unbundled
  builds, which is why `LaunchAgentManager` treats "no bundle" as "not registered".
  See [Constants.swift](../launcher/Sources/MarklipLauncher/Constants.swift).

## marklip Integration

The three conversion menu items map to marklip subcommands:

- **Auto** → `marklip auto`
- **Convert to HTML** → `marklip to-html`
- **Convert to markdown** → `marklip to-md`

Key point: **the launcher does not pipe data through stdin/stdout.** marklip reads
and writes the system clipboard directly, and is invoked with `--notify` so it posts
its own success/failure notifications. The launcher's only responsibilities are to
locate and run the command, detect spawn failures, and notify the user about those.

Menu items are enabled/disabled dynamically based on clipboard contents
(HTML present / non-empty text) each time the menu opens.

`MarklipExecutor` resolves the executable next to its own — i.e. the copy embedded
in the bundle — and caches it. Unbundled development builds (`make debug`) have no
such neighbour, so there it falls back to `/usr/bin/which marklip`.

## App Bundle & Icon Build

`make build` runs [launcher/Scripts/bundle-app.sh](../launcher/Scripts/bundle-app.sh),
which:

1. Reads the version from the root `Cargo.toml` (see [Versioning & Release](#versioning--release)).
2. `swift build -c release --package-path launcher` and copies the executable into the bundle.
3. `cargo build --release` and copies `marklip` into `Contents/Resources/bin/`.
4. Copies `launcher/Resources/Info.plist` into `Contents/` and stamps the version into it.
5. Compiles the app icon and merges the icon keys into the bundle plist.
6. Codesigns the embedded CLI, then the bundle — last, because codesign seals the
   bundle contents.

Resulting structure:

```
Marklip Launcher.app/
└── Contents/
    ├── MacOS/marklip-launcher    (executable)
    ├── Resources/bin/marklip     (embedded CLI)
    ├── Resources/Assets.car      (compiled app icon)
    └── Info.plist
```

The icon source is `launcher/icons/AppIcon.icon`, an **Icon Composer** document.
`actool` compiles it into `Assets.car`, and its partial plist is merged via
`PlistBuddy`.

**Non-obvious pitfalls:**

- Requires a **full Xcode with actool >= 26** (Icon Composer support). Command Line
  Tools alone will fail.
- The icon compile uses `--minimum-deployment-target 26.0` — intentionally separate
  from the app's own macOS 13 target. With an older target, actool emits **no icon
  and still exits 0** (silent failure).
- The script runs `killall ibtoold` first to clear a stuck actool daemon that can
  otherwise silently produce nothing.
- The embedded CLI is **nested code**, which signing the bundle does not cover. It
  is signed first and separately, with the hardened runtime as well; notarization
  rejects any unsigned executable inside the bundle. `--deep` would do this in one
  step but Apple deprecates it.
- It must stay out of `Contents/MacOS`. From there `NSBundle` resolves the
  enclosing `.app`, and `marklip --notify` then hangs forever inside its
  notification backend instead of exiting — see [ISSUE.ja.md](ISSUE.ja.md).

## Versioning & Release

**Single source of truth:** `version` under `[workspace.package]` in the root
[Cargo.toml](../Cargo.toml). It covers the CLI and the app alike —
`launcher/Resources/Info.plist` carries a `0.0.0` placeholder that
`bundle-app.sh` overwrites at build time, so the two cannot drift apart.

Anything that needs the version reads it the same way:

```bash
cargo metadata --no-deps --format-version 1 \
  | jq -r '.packages[] | select(.name == "marklip") | .version'
```

Release process:

1. On `main` with a clean tree, run [scripts/bump-version.sh](../scripts/bump-version.sh)
   with a version (`0.4.0`) or a keyword (`patch` / `minor` / `major`). It creates a
   `bump-version-vX.Y.Z` branch, bumps `Cargo.toml` and `Cargo.lock`, and opens a PR
   via `gh`.
2. Merge the PR into `main`. That triggers
   [.github/workflows/release.yml](../.github/workflows/release.yml), which reads the
   version, and if no matching tag exists: builds and notarizes the `.app` (job `app`),
   cross-builds standalone CLI archives for Linux and Windows (job `cli`), publishes a
   GitHub Release with all of them, and updates the Homebrew tap
   (`dayflower/homebrew-tap`).

Run the workflow manually with the **`dry-run`** input to exercise everything up to
notarization without tagging or publishing — useful after touching the pipeline.

The invariant this relies on is that the version on `main` is always the last one
released *from this repository*, so an untagged version means "not released yet".
`v0.3.0` is the one tag here with no GitHub Release behind it: it was released as
Marklip Launcher from the separate repository that later became `launcher/`, and is
recorded so the workflow does not mistake it for a pending release.

The tag is **not** pushed up front — `gh release create --target "$GITHUB_SHA"` creates
it at the very end. A failure part-way through (notarization is the slow, flaky step)
therefore leaves no tag behind, and the run can simply be retried.

Ordering constraint: `stapler` writes the ticket **into** the bundle, so the
distributable zip has to be created after notarization, not before.

The `app` job runs on the **`macos-26`** runner because of the actool >= 26
requirement above. On ordinary pushes (version unchanged), the workflow exits early.

## Homebrew Distribution

A single cask, `dayflower/tap/marklip`, installs both artifacts:

```ruby
app "Marklip Launcher.app"
binary "#{appdir}/Marklip Launcher.app/Contents/Resources/bin/marklip"
```

The `binary` stanza points at the **installed** location, not the staged one, which
is how Homebrew exposes an app-embedded executable on `PATH`. The template lives at
[.github/homebrew/marklip.rb.mustache](../.github/homebrew/marklip.rb.mustache) and is
rendered into `Casks/marklip.rb` by `dayflower/brew-up`.

`brew install dayflower/tap/marklip` works without `--cask` because the tap holds no
formula by that name. The tap also carries `cask_renames.json`
(`marklip-launcher` → `marklip`) and `tap_migrations.json` for the retired CLI
formula, so existing installs migrate on `brew upgrade`.

## Code Signing & Distribution

Releases are signed with a **Developer ID Application** certificate, built with the
**hardened runtime** (`--options runtime --timestamp`), then **notarized and stapled**,
so downloaded copies pass Gatekeeper with no `xattr` workaround.

[launcher/Scripts/bundle-app.sh](../launcher/Scripts/bundle-app.sh) picks the signing
mode from the environment:

| Environment | Signature |
| --- | --- |
| `CODESIGN_IDENTITY` set (CI) | Developer ID + hardened runtime + secure timestamp |
| `SIGN_ID` set | that identity (e.g. a self-signed cert), no hardened runtime |
| neither (default) | ad-hoc (`-`) |

**No entitlements file is needed.** The hardened runtime gates protected resources on
entitlements even outside the sandbox, but this app only touches the pasteboard, posts
local notifications, and spawns `marklip` via `Process` — none of which are gated.

[launcher/Scripts/notarize-app.sh](../launcher/Scripts/notarize-app.sh) submits the
signed bundle to the notary service with an App Store Connect API key, staples the
ticket, and verifies with `stapler validate` + `spctl --assess`. It needs
`NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`, and `NOTARY_KEY_PATH` (path to an `AuthKey_*.p8`).

Repository secrets used by the release workflow:

| Secret | Purpose |
| --- | --- |
| `MACOS_CERTIFICATE_P12` | base64 of the Developer ID Application `.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | password of that `.p12` |
| `APPLE_API_KEY_ID` | App Store Connect API key id → `NOTARY_KEY_ID` |
| `APPLE_API_ISSUER_ID` | App Store Connect issuer id → `NOTARY_ISSUER_ID` |
| `APPLE_API_KEY_P8` | base64 of the `AuthKey_*.p8` private key |
| `HOMEBREW_TAP_GITHUB_TOKEN` | pushes the cask update to `dayflower/homebrew-tap` |

The certificate is imported into a throwaway keychain by
`Apple-Actions/import-codesign-certs`, and the identity is passed to the build by its
**SHA-1 hash** (`security find-identity`), so no certificate common name is hardcoded.

## CI

[.github/workflows/ci.yml](../.github/workflows/ci.yml) runs on every pull request and
push to `main`: a `rust` job (`make check-rust` + `cargo build --workspace`) and a
`swift` job (`make check-swift` + `swift build`).
[.github/workflows/pinact.yml](../.github/workflows/pinact.yml) keeps GitHub Actions
references pinned to commit SHAs on pull requests.
