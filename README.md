<picture>
  <source media="(prefers-color-scheme: dark)" srcset="docs/brand/banner-dark.png">
  <source media="(prefers-color-scheme: light)" srcset="docs/brand/banner-light.png">
  <img src="docs/brand/banner-dark.png" width="100%" alt="A glowing orb on a dark field, half full of ember-orange liquid whose waterline reads as a dusk horizon">
</picture>

<p align="center">
  <img src="docs/brand/icon/app-icon-256.png" width="128" height="128" alt="Fumes app icon: a glass orb with an ember waterline">
</p>

<h1 align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark/fumes-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/wordmark/fumes-light.svg">
    <img src="docs/brand/wordmark/fumes-light.svg" width="240" alt="Fumes">
  </picture>
</h1>

<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="docs/brand/wordmark/tagline-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="docs/brand/wordmark/tagline-light.svg">
    <img src="docs/brand/wordmark/tagline-light.svg" width="330" alt="Know before you're running on fumes.">
  </picture>
  <br><br>
  A menu bar meter for your Claude session and weekly limits, and the time you'll run out.
</p>

<p align="center">
  <img src="https://img.shields.io/badge/macOS-15%2B-1a1714?style=flat-square&logo=apple&logoColor=e8e2d6" alt="macOS 15 or later">
  <img src="https://img.shields.io/badge/Swift-6-FF5B1F?style=flat-square&logo=swift&logoColor=white" alt="Swift 6">
  <a href="LICENSE"><img src="https://img.shields.io/badge/license-MIT-8a857d?style=flat-square" alt="MIT license"></a>
  <a href="https://github.com/harshpreet931/fumes/releases/latest"><img src="https://img.shields.io/github/v/release/harshpreet931/fumes?style=flat-square&color=1a1714&label=release" alt="Latest release"></a>
  <a href="https://github.com/harshpreet931/fumes/stargazers"><img src="https://img.shields.io/github/stars/harshpreet931/fumes?style=flat-square&color=1a1714" alt="GitHub stars"></a>
</p>

<p align="center">
  <a href="../../releases/latest"><b>Download</b></a>
  &nbsp;·&nbsp;
  <a href="#install"><b>Install</b></a>
  &nbsp;·&nbsp;
  <a href="#how-it-works"><b>How it works</b></a>
</p>

<br>

<p align="center">
  <img src="docs/preview.png" width="760" alt="The Fumes popover in light and dark mode, showing session and weekly usage with a pace line">
</p>

A tiny, native menu bar app for Claude Pro & Max. It shows the same numbers as Claude Code's `/usage` (your 5-hour session and your weekly limit) and tells you whether you're on pace or about to hit the wall.

- **Glanceable.** A circle that fills like a glass, plus the percent. Turns red at 90%.
- **Pace, not just percent.** "On pace", "13% under pace", or **"Runs out ~20:45"** when you're burning faster than the window allows.
- **Actually current.** Refreshes seconds after Claude Code does something, when you open it, every 2 min in the background, and on wake.
- **Native and light.** SwiftUI, system materials, light and dark mode. ~300 KB, ~18 MB RAM, 0% idle CPU. No Electron, no dependencies.
- **Private.** Talks only to `api.anthropic.com`. No analytics, no accounts, no servers.

<table>
  <tr>
    <td align="center" width="50%">
      <img src="docs/brand/card-runs-out.png" width="380" alt="Card reading 'Runs out ~20:45' above a segmented usage ring filling from grey to ember orange">
    </td>
    <td align="center" width="50%">
      <img src="docs/brand/card-resets.png" width="380" alt="Card showing an empty glass orb with a last ember of light at its base, waiting for the limit to reset">
    </td>
  </tr>
  <tr>
    <td align="center">
      <b>Know <i>when</i>, not just how much</b><br>
      <sub>At your current pace, it projects the minute you'll hit the cap.</sub>
    </td>
    <td align="center">
      <b>Every limit resets. See exactly when.</b><br>
      <sub>Session and weekly windows, each with its own countdown.</sub>
    </td>
  </tr>
</table>

## Why this one?

There are plenty of usage trackers. This one is deliberately small.

| | |
|---|---|
| **Tells you *when*, not just *how much*** | Projects when you'll hit the limit at your current pace |
| **Updates when you work** | Refreshes off Claude Code activity instead of polling blindly; recovers after sleep |
| **Claude only** | No multi-provider dashboard, no browser cookies, no cost tracking |
| **Tiny** | ~300 KB app, ~18 MB RAM, 0% idle CPU, zero dependencies, ~900 lines of Swift |

Want every AI provider in one place? Use [CodexBar](https://github.com/steipete/CodexBar). Want Claude limits and nothing else? This is for you.

## Install

**Homebrew:**

```sh
brew install --cask harshpreet931/tap/fumes
```

The cask installs the latest GitHub release.

**Or download** `Fumes.zip` from the [latest release](../../releases/latest), unzip, and drag `Fumes.app` to Applications.

Requires macOS 15 or later and [Claude Code](https://docs.claude.com/en/docs/claude-code) signed in with a Claude Pro or Max account.

> [!NOTE]
> The app isn't notarized yet, so macOS blocks the first launch. Open it once, then go to **System Settings → Privacy & Security → Open Anyway**. (macOS 15+ no longer allows right-click → Open.) If you've read the source and trust the build, you can instead run:
>
> ```sh
> xattr -dr com.apple.quarantine /Applications/Fumes.app
> ```

### Build from source

Xcode 16+ / Swift 6:

```sh
git clone https://github.com/harshpreet931/fumes && cd fumes
./build.sh            # universal app in dist/Fumes.app
open dist/Fumes.app
```

<br>

<p align="center">
  <img src="docs/brand/hero-macro.png" width="760" alt="Macro shot of a glass orb, its ember-orange liquid meeting dark space at a glowing waterline, with a measurement scale along the edge">
</p>

## Privacy

Everything it touches, exhaustively:

- **Reads** the keychain item `Claude Code-credentials` (or `~/.claude/.credentials.json`): [`UsageService.swift`](Sources/Fumes/UsageService.swift)
- **Sends** that token to exactly one URL, `https://api.anthropic.com/api/oauth/usage`, and nowhere else
- **Watches** the *names* of changed files under `~/.claude/projects` to know when to refresh, never their contents: [`UsageStore.swift`](Sources/Fumes/UsageStore.swift)
- **Never** refreshes, stores, logs, or writes the token; makes no model calls; has no analytics or telemetry

## How it works

1. Reads the OAuth token Claude Code already keeps in your login keychain (`Claude Code-credentials`) via `/usr/bin/security`, the same way you could from Terminal. Falls back to `~/.claude/.credentials.json`.
2. Calls `GET https://api.anthropic.com/api/oauth/usage`, the endpoint behind `/usage`.
3. Shows the result. That's it.

It is **read-only**: it never refreshes, writes, or sends your token anywhere else. The token lives in memory only, and requests use an ephemeral session with no disk cache. If the token has expired, open Claude Code once and it renews itself.

**Fresh without spamming the API.** The app watches `~/.claude/projects` with FSEvents (zero cost when idle) and refetches a few seconds after Claude Code writes, at most every 30 s while busy. It also fetches:

- when you open the popover, then every 30 s while it's open
- every 2 min in the background, to catch claude.ai and desktop usage
- on wake

It never fetches more than once per 15 s and backs off on rate limits.

## Options

Pick a menu bar glyph: `level` (default), `ring`, `gauge`, or `ticks`. Then relaunch the app:

```sh
defaults write com.harshpreet931.fumes glyph ring
```

<p align="center">
  <img src="docs/glyphs.png" width="760" alt="The four menu bar glyph styles side by side: level, ring, gauge, and ticks">
</p>

## FAQ

**Does it work with an API key or Console account?**<br>
No. Usage limits only exist for Claude Pro/Max subscriptions signed in through Claude Code.

**Is the usage endpoint official?**<br>
It's what Claude Code itself uses, but it isn't documented and could change. If it does, the app shows an error until it's updated.

**Launch at login?**<br>
System Settings → General → Login Items → add Fumes.

**Can I check from the command line?**<br>
`/Applications/Fumes.app/Contents/MacOS/Fumes --check` prints your current numbers.

## Contributing

Issues and PRs welcome. The whole app is six files in `Sources/Fumes/`:

| File | What |
|---|---|
| `UsageService.swift` | Token lookup and the API call |
| `UsageStore.swift` | Refresh scheduling, Claude Code activity watcher |
| `PopoverView.swift` | The popover UI |
| `App.swift` | Menu bar item and glyphs |
| `Theme.swift` | Threshold colours |
| `Fonts.swift` | Paper Mono registration and helpers |

`./build.sh --native` for a fast local build. `--snapshot out.png` renders the popover with demo data; `--glyphs out.png` renders every glyph.

## License

[MIT](LICENSE). Not affiliated with or endorsed by Anthropic. "Claude" is a trademark of Anthropic, PBC.

Set in [Paper Mono](https://github.com/paper-design/paper-mono), licensed under the [SIL Open Font License 1.1](Resources/Fonts/OFL.txt).
