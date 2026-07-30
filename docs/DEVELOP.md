# Development Guide

Developer-facing notes for building, releasing, and understanding Marklip Launcher.
For end-user installation and usage, see the [README](../README.md).

## Overview & Requirements

Marklip Launcher is a macOS status bar app written in Swift. It is a thin GUI over
the [marklip](https://github.com/dayflower/marklip) CLI for clipboard-based
Markdown/HTML conversion.

- Built with Swift Package Manager — there is no Xcode project.
- Deployment target: macOS 13.0+ (`Package.swift`).
- Runtime dependency: the `marklip` command, installed separately via Homebrew
  (`brew install dayflower/tap/marklip`).
- **Xcode requirement:** compiling the Swift code only needs the Command Line
  Tools, but building the **app icon** requires a full **Xcode (actool >= 26)**.
  See [App Bundle & Icon Build](#app-bundle--icon-build).

## Build & Development Commands

All workflows go through the [Makefile](../Makefile):

| Command | Description |
| --- | --- |
| `make build` | Build and sign the release `.app` via `Scripts/bundle-app.sh`. Output: `.build/release/Marklip Launcher.app` |
| `make notarize` | Build, then notarize and staple the `.app` (needs a Developer ID signature and `NOTARY_*` env — see [Code Signing & Distribution](#code-signing--distribution)) |
| `make install` | Build and copy the `.app` to `~/Applications/` |
| `make run` | Build and `open` the app |
| `make debug` | `swift build` (debug) and run the raw executable |
| `make clean` | `swift package clean` and remove the built `.app` |
| `make uninstall` | Remove the `.app` from `~/Applications/` |
| `make check` | `swift-format lint --strict` — identical to CI |
| `make fix` | `swift-format format --in-place` |

Run `make check` before pushing; CI runs the same lint and will fail otherwise.

## Architecture

Dependency flow:

```
main.swift
  └─> AppDelegate
       └─> StatusBarController
            ├─> MarklipExecutor ──> NotificationManager
            └─> LaunchAgentManager ─> NotificationManager
```

Components (`Sources/MarklipLauncher/`):

- **main.swift** — entry point; creates an `NSApplication` with `.accessory`
  activation policy (no Dock icon).
- **AppDelegate** — app lifecycle; wires up managers and the controller.
- **StatusBarController** — builds the status bar menu and handles interactions.
- **MarklipExecutor** — runs `marklip` via `Process`; reports results as notifications.
- **LaunchAgentManager** — creates/removes the LaunchAgent plist in `~/Library/LaunchAgents/`.
- **NotificationManager** — wraps the `UserNotifications` framework (permission
  handling + foreground delivery via `UNUserNotificationCenterDelegate`).
- **Constants** — bundle id (`com.example.dayflower.marklipLauncher`), app name,
  and command name. See [Constants.swift](../Sources/MarklipLauncher/Constants.swift);
  the same identifiers live in [Resources/Info.plist](../Resources/Info.plist).

## marklip Integration

The three conversion menu items map to marklip subcommands:

- **Auto** → `marklip auto`
- **Convert to HTML** → `marklip to-html`
- **Convert to markdown** → `marklip to-md`

Key point: **the launcher does not pipe data through stdin/stdout.** marklip reads
and writes the system clipboard directly. The launcher's only responsibilities are
to locate and run the command, detect failures (exit status / stderr), and notify
the user.

Menu items are enabled/disabled dynamically based on clipboard contents
(HTML present / non-empty text) each time the menu opens.

`marklip` is located via `/usr/bin/which`; if it is not on `PATH`, conversions
fail with an error notification.

## App Bundle & Icon Build

`make build` runs [Scripts/bundle-app.sh](../Scripts/bundle-app.sh), which:

1. `swift build -c release` and copies the executable into the bundle.
2. Copies `Resources/Info.plist` into `Contents/`.
3. Compiles the app icon and merges the icon keys into the bundle plist.
4. Codesigns the bundle — last, because codesign seals the bundle contents.

Resulting structure:

```
Marklip Launcher.app/
└── Contents/
    ├── MacOS/marklip-launcher   (executable)
    ├── Resources/Assets.car     (compiled app icon)
    └── Info.plist
```

The icon source is `icons/AppIcon.icon`, an **Icon Composer** document. `actool`
compiles it into `Assets.car`, and its partial plist is merged via `PlistBuddy`.

**Non-obvious pitfalls:**

- Requires a **full Xcode with actool >= 26** (Icon Composer support). Command Line
  Tools alone will fail.
- The icon compile uses `--minimum-deployment-target 26.0` — intentionally separate
  from the app's own macOS 13 target. With an older target, actool emits **no icon
  and still exits 0** (silent failure).
- The script runs `killall ibtoold` first to clear a stuck actool daemon that can
  otherwise silently produce nothing.

## Versioning & Release

**Single source of truth:** `Resources/Info.plist` — keep
`CFBundleShortVersionString` and `CFBundleVersion` in sync (this project uses no
separate build number).

Release process:

1. On `main` with a clean tree, run [Scripts/bump-version.sh](../Scripts/bump-version.sh)
   with a version (`0.3.0`) or a keyword (`patch` / `minor` / `major`). It creates a
   `bump-version-vX.Y.Z` branch, bumps the plist, and opens a PR via `gh`.
2. Merge the PR into `main`. That triggers
   [.github/workflows/release.yml](../.github/workflows/release.yml), which reads the
   version, and if no matching tag exists: imports the Developer ID certificate, runs
   `make build`, notarizes and staples the `.app`, archives it with `ditto`, publishes
   a GitHub Release (auto-generated notes), and updates the Homebrew tap
   (`dayflower/homebrew-tap`).

The tag is **not** pushed up front — `gh release create --target "$GITHUB_SHA"` creates
it at the very end. A failure part-way through (notarization is the slow, flaky step)
therefore leaves no tag behind, and the run can simply be retried.

Ordering constraint: `stapler` writes the ticket **into** the bundle, so the
distributable zip has to be created after notarization, not before.

The release job runs on the **`macos-26`** runner because of the actool >= 26
requirement above. On ordinary pushes (version unchanged), the workflow exits early.

## Code Signing & Distribution

Releases are signed with a **Developer ID Application** certificate, built with the
**hardened runtime** (`--options runtime --timestamp`), then **notarized and stapled**,
so downloaded copies pass Gatekeeper with no `xattr` workaround.

[Scripts/bundle-app.sh](../Scripts/bundle-app.sh) picks the signing mode from the
environment:

| Environment | Signature |
| --- | --- |
| `CODESIGN_IDENTITY` set (CI) | Developer ID + hardened runtime + secure timestamp |
| `SIGN_ID` set | that identity (e.g. a self-signed cert), no hardened runtime |
| neither (default) | ad-hoc (`-`) |

**No entitlements file is needed.** The hardened runtime gates protected resources on
entitlements even outside the sandbox, but this app only touches the pasteboard, posts
local notifications, and spawns `marklip` via `Process` — none of which are gated.

[Scripts/notarize-app.sh](../Scripts/notarize-app.sh) submits the signed bundle to the
notary service with an App Store Connect API key, staples the ticket, and verifies with
`stapler validate` + `spctl --assess`. It needs `NOTARY_KEY_ID`, `NOTARY_ISSUER_ID`, and
`NOTARY_KEY_PATH` (path to an `AuthKey_*.p8`).

Repository secrets used by the release workflow:

| Secret | Purpose |
| --- | --- |
| `MACOS_CERTIFICATE_P12` | base64 of the Developer ID Application `.p12` |
| `MACOS_CERTIFICATE_PASSWORD` | password of that `.p12` |
| `APPLE_API_KEY_ID` | App Store Connect API key id → `NOTARY_KEY_ID` |
| `APPLE_API_ISSUER_ID` | App Store Connect issuer id → `NOTARY_ISSUER_ID` |
| `APPLE_API_KEY_P8` | base64 of the `AuthKey_*.p8` private key |
| `HOMEBREW_GITHUB_API_TOKEN` | pushes the cask update to `dayflower/homebrew-tap` |

The certificate is imported into a throwaway keychain by
`Apple-Actions/import-codesign-certs`, and the identity is passed to the build by its
**SHA-1 hash** (`security find-identity`), so no certificate common name is hardcoded.

## CI

[.github/workflows/ci.yml](../.github/workflows/ci.yml) runs `make check`
(swift-format lint) on every pull request and push to `main`.
