# marklip

A lightning-fast clipboard utility for seamless Markdown ⇄ HTML conversion.

Copy Markdown, convert to HTML with one command. Copy HTML, convert back to Markdown just as easily. No files, no pipes—just your clipboard.

This repository holds both halves of the product:

- **`marklip`** — the CLI ([`cli/`](cli/)), written in Rust
- **Marklip Launcher** — a macOS status bar app ([`launcher/`](launcher/)), written in Swift, which ships the CLI inside its app bundle

## Why marklip?

When you're writing in Markdown but need to paste into rich text editors, email clients, or CMSs, you're constantly context-switching. marklip eliminates that friction:

- **One command**: `marklip auto`, `marklip to-html`, or `marklip to-md`
- **Clipboard-native**: No intermediate files or stdin/stdout juggling
- **Fast**: Built in Rust with native clipboard backends
- **Scriptable**: Clean exit codes for automation

Perfect for technical writers, developers, and anyone who lives in Markdown but works across multiple platforms.

## Quick Start

```bash
# Install via Homebrew (macOS): installs both the CLI and the status bar app
brew install dayflower/tap/marklip

# Or download a release binary (macOS/Linux/Windows)
# [Releases page](https://github.com/dayflower/marklip/releases/latest)

# Or install the CLI from source
git clone https://github.com/dayflower/marklip.git
cd marklip && cargo install --path cli

# Copy some Markdown, then:
marklip to-html

# Copy some HTML, then:
marklip to-md --notify

# Let marklip decide based on clipboard:
marklip auto
```

## Usage Examples

### Basic Conversion

```bash
# Write Markdown in your editor → Copy → Convert
marklip to-html

# Now paste rich text into Gmail, Notion, etc.
```

### With Notifications

```bash
# Get visual feedback when conversion completes
marklip to-md --notify
```

## Installation

### Homebrew (macOS)

```bash
brew install dayflower/tap/marklip
```

One cask installs everything: `Marklip Launcher.app` goes to `/Applications`, and the `marklip` CLI embedded in that bundle is linked into your Homebrew prefix, so it is on your `PATH` too. The app is signed with a Developer ID and notarized, so Gatekeeper lets it run without a manual override.

<details>
<summary>Upgrading from the separate <code>marklip</code> formula / <code>marklip-launcher</code> cask</summary>

The CLI formula and the launcher cask were replaced by this single cask. `brew upgrade` should migrate automatically; if the CLI's `bin/marklip` symlink gets in the way, remove the old packages first:

```bash
brew uninstall --cask marklip-launcher
brew uninstall marklip
brew install dayflower/tap/marklip
```

</details>

### Download Binaries (GitHub Releases)

Every release also carries standalone CLI archives. Grab the tarball/zip for your platform from the [Releases page](https://github.com/dayflower/marklip/releases/latest), extract, and place `marklip` on your `PATH`. `Marklip-<version>.zip` is the macOS app bundle.

### From Source

```bash
git clone https://github.com/dayflower/marklip.git
cd marklip
cargo install --path cli          # CLI only
make install                      # app bundle (with the CLI embedded) into ~/Applications
```

Requirements:

- Rust 1.85+ (edition 2024) for the CLI
- macOS 13+ and a full Xcode 26+ for the app bundle — the app icon is an Icon Composer document and needs `actool` 26 or newer; see [docs/DEVELOP.md](docs/DEVELOP.md)
- A supported clipboard and notification backend (`clipboard-rs`, `notify-rust`) on your platform (macOS, Linux, Windows)

## Features

- **Three commands**: `auto`, `to-html`, and `to-md`
- **Clipboard-only workflow**: Reads from clipboard, writes back converted result
- **Clean output**: Clears clipboard before writing to avoid format mixing
- **Optional notifications**: Visual feedback via Notification Center
- **Quiet mode**: Perfect for scripting
- **Reliable exit codes**: Easy integration with shell scripts
- **macOS status bar app**: Run the same conversions from the menu bar, optionally at login

## Usage

### Commands

#### `marklip auto`

Automatically converts based on clipboard content:

- If HTML is present, converts to Markdown (same behavior as `to-md`).
- Else if plain text is present and not empty, converts to HTML (same as `to-html`).
- Otherwise, returns an error.

Uses the same options and exit codes as the explicit commands.

#### `marklip to-html`

Converts Markdown (plain text) to HTML.

**Options:**

- `-q, --quiet`: Suppress stderr
- `-n, --notify`: Show Notification Center alert

**Exit codes:**

- `0`: Success
- `1`: No Markdown text in clipboard
- `2`: Conversion failed

#### `marklip to-md`

Converts HTML to Markdown.

Same options and exit codes as `to-html`.

### Global Options

- `-h, --help`: Show help
- `-v, --version`: Show version

### Example Integrations

- Raycast extension example: see `examples/raycast/README.md` for setup and usage details.

## Marklip Launcher (macOS)

A lightweight status bar application (no Dock icon) that runs the same conversions from the menu bar. It executes the `marklip` binary embedded in its own app bundle, so it works regardless of the `PATH` the app was launched with.

### Menu Options

- **Auto**: Automatically detect format and convert (runs `marklip auto`)
- **Convert to HTML**: Convert Markdown from clipboard to HTML (runs `marklip to-html`)
- **Convert to markdown**: Convert HTML from clipboard to Markdown (runs `marklip to-md`)
- **Configuration**
  - **Register as Startup Item**: Create a LaunchAgent to start automatically at login
  - **Unregister as Startup Item**: Remove the LaunchAgent
- **Quit**: Exit the application

Menu items are enabled based on what the clipboard currently holds.

### Workflow

1. Copy text to your clipboard (Markdown or HTML)
2. Click the status bar icon
3. Select the desired conversion option
4. The converted content replaces your clipboard content
5. A notification indicates success or any errors

### LaunchAgent Registration

To start Marklip Launcher automatically at login, pick **Configuration → Register as Startup Item** from the status bar menu (and **Unregister as Startup Item** to undo it).

**Note**: The LaunchAgent stores the absolute path to the App Bundle's executable. If you move the `.app` bundle after registration, unregister and re-register.

## Development

```bash
make build        # build the CLI and the app bundle (ad-hoc signed)
make build-cli    # CLI only
make run          # build and launch the app
make debug        # run the launcher unbundled (falls back to marklip on PATH)
make check        # cargo fmt/clippy + swift-format lint
make fix          # apply formatting
make install      # install the app bundle into ~/Applications
```

See [docs/DEVELOP.md](docs/DEVELOP.md) for the release, signing and notarization pipeline, and [docs/SPEC.md](docs/SPEC.md) / [docs/IMPLEMENTATION.md](docs/IMPLEMENTATION.md) for the CLI's specification and design notes.

Releases are cut by bumping the version with `scripts/bump-version.sh <version|patch|minor|major>` and merging the resulting pull request.

## Troubleshooting

**Q: "Required clipboard format missing" error**  
A: Make sure you've copied the correct format—plain text for `to-html`, HTML for `to-md`.

**Q: Notification doesn't appear**  
A: Check System Settings → Notifications and ensure Terminal (or Marklip Launcher) has notification permissions.

**Q: The launcher reports that the marklip executable was not found**  
A: The CLI normally lives inside the app bundle at `Marklip Launcher.app/Contents/MacOS/marklip`. If it is missing, reinstall with `brew reinstall dayflower/tap/marklip`.

**Q: The LaunchAgent doesn't start the app**  
A: Check that `~/Library/LaunchAgents/com.example.dayflower.marklipLauncher.plist` exists and is loaded (`launchctl list | grep marklipLauncher`). Re-register from the menu if the app bundle has moved.

## License

MIT License - see [LICENSE](LICENSE) for details.

## Acknowledgments

Built with:

- [markdown](https://crates.io/crates/markdown) for Markdown parsing
- [htmd](https://crates.io/crates/htmd) for HTML to Markdown conversion
- [clipboard-rs](https://crates.io/crates/clipboard-rs) for clipboard access
