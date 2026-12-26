<div align="center">

<img src="scripts/AppIcon.svg" width="128" alt="CCM icon">

# CCM: Claude Code Monitor

**Your Claude subscription limits, live in the macOS menu bar.**

<img src="docs/menubar.png" width="300" alt="CCM in the menu bar: 2%/232m 15%/15%">

</div>

CCM shows how much of your 5-hour session and your weekly limits you have used, and how long until
the session resets. It takes most of its numbers from Claude Code itself, so it rarely has to ask
Anthropic's server.

- **Always visible:** session, time to reset, week for all models and week for Fable
- **Color at a glance:** green, amber, red, then red on black as the session fills up
- **Light on requests:** a scheduled request every 5 minutes while you work, every 15 when
  you are away
- **Private:** no telemetry, no third-party servers, and your token is never stored or logged
- **Small and native:** Swift and SwiftUI, no dependencies, builds without Xcode

> [!NOTE]
> CCM is an unofficial tool, not affiliated with or endorsed by Anthropic. It uses an endpoint that
> is not a documented public API and may change or stop working at any time.

## Contents

[Reading the numbers](#reading-the-numbers) ·
[Install](#install) ·
[Connect Claude Code](#connect-claude-code) ·
[Settings](#settings) ·
[How it works](#how-it-works) ·
[Privacy](#privacy) ·
[Troubleshooting](#troubleshooting) ·
[Uninstall](#uninstall) ·
[Development](#development) ·
[Credits](#credits-and-license)

## Reading the numbers

```
12%/275m  15%/15%
```

| Part | Meaning |
| --- | --- |
| `12%` | 5-hour session used |
| `275m` | minutes until the session resets |
| first `15%` | week used, all models |
| second `15%` | week used, Fable only (`—` if your plan reports no Fable limit) |

The background of the session part changes with its usage:

| Session used | Color |
| --- | --- |
| below 50% | 🟩 green |
| 50% to below 70% | 🟧 amber |
| 70% to below 90% | 🟥 red |
| 90% and more | ⬛ red text on black |

Dimmed numbers are the last known ones: CCM could not refresh them.

Click the numbers for the full breakdown. The bars use the same color thresholds.

<img src="docs/dropdown.png" width="292" alt="CCM dropdown with the session, the week for all models and the week for Fable">

## Install

You need:

- macOS 14 (Sonoma) or later
- [Claude Code](https://code.claude.com/docs/en/overview), installed and signed in with a Claude
  subscription
- the Xcode Command Line Tools (`xcode-select --install`); Xcode itself is not required

There is no ready-made download. Build the app from source:

```sh
git clone https://github.com/lukaszbryzek/CC-Monitor.git
cd CC-Monitor
./scripts/make-app.sh
ditto CCM.app /Applications/CCM.app
open /Applications/CCM.app
```

The numbers appear on the right side of the menu bar. CCM has no Dock icon and no main window. On
first start it turns on **Launch at login**, which you can switch off in its settings.

<details>
<summary><b>The build fails with a missing <code>SwiftUIMacros</code> plugin</b></summary>

<br>

This happens with the macOS 27 SDK when only the Command Line Tools are installed. Build against an
older SDK. List the installed ones and use the one that starts with `MacOSX26`:

```sh
ls /Library/Developer/CommandLineTools/SDKs
SDKROOT=/Library/Developer/CommandLineTools/SDKs/MacOSX26.5.sdk ./scripts/make-app.sh
```

</details>

**To update,** quit CCM from its dropdown, run `git pull`, then repeat the last three commands. Your
settings are kept.

## Connect Claude Code

This step is optional but recommended. Without it CCM asks the server every 15 minutes. With it, the
session and the week update while Claude Code works, at no cost in requests.

Start CCM once before you begin, so that its data folder exists. Both additions go into
`~/.claude/settings.json`. If you already have a `hooks` or `statusLine` entry, merge them instead of
replacing yours. Neither addition uses the network.

### 1. Prompt hook

It tells CCM that you are working by updating the time of an empty file. It does not read your
message.

```json
{
  "hooks": {
    "UserPromptSubmit": [
      {
        "hooks": [
          {
            "type": "command",
            "timeout": 5,
            "command": "/usr/bin/touch \"$HOME/Library/Application Support/CCM/last-message\" 2>/dev/null || true"
          }
        ]
      }
    ]
  }
}
```

### 2. Status line

Claude Code passes your session and weekly limits to the status line command. This script saves them
for CCM and prints a short status line. It needs `jq`. Save it as `~/.claude/statusline.sh`:

```bash
#!/bin/bash
input=$(cat)
limits_file="$HOME/Library/Application Support/CCM/status-line-limits.json"
transcript=$(jq -r '.transcript_path // ""' <<<"$input")

# Save only after the conversation moved on: CCM treats every save as activity.
if [ "$transcript" -nt "$limits_file" ]; then
  limits=$(jq -c '.rate_limits // empty' <<<"$input")
  [ -n "$limits" ] && printf '%s' "$limits" > "$limits_file"
fi

jq -r '"\(.model.display_name)  ctx \(.context_window.used_percentage // 0 | round)%"' <<<"$input"
```

Make it executable with `chmod +x ~/.claude/statusline.sh` and add it to the settings:

```json
{
  "statusLine": {
    "type": "command",
    "command": "~/.claude/statusline.sh"
  }
}
```

If you already have a status line script, add only the part that saves the limits.

## Settings

Open them with **Settings…** in the dropdown.

| Setting | What it does |
| --- | --- |
| **5-hour %**, **Countdown to reset**, **Weekly %** | Choose what the menu bar shows. The dropdown always shows everything |
| **Text color** | Color of the weekly part: automatic, light or dark. Pick light if your wallpaper makes the menu bar dark, because macOS does not report that case |
| **Launch at login** | Start CCM with your Mac |

## How it works

```mermaid
flowchart LR
    CC[Claude Code] -->|hook and status line| F[(Local files)]
    F -->|activity, session, week| CCM[CCM]
    CCM <-->|session, week, Fable| API[Anthropic usage endpoint]
    CCM --> M[Menu bar]
```

| Source | Provides | Cost |
| --- | --- | --- |
| Claude Code status line | session, week for all models | none |
| `GET https://api.anthropic.com/api/oauth/usage` | the same, plus the Fable limit, extra usage credits and usage outside Claude Code on this Mac | one request |

The server's answer always wins. A status line reading can only raise a number within the same limit
window, because an idle conversation may still report an old value.

### When CCM asks the server

| Situation | Next request |
| --- | --- |
| Active in the last 15 minutes | after 5 minutes |
| No activity for longer than 15 minutes | after 15 minutes |
| App started, dropdown opened, Mac woke up or network returned | at once, unless CCM is waiting after an error |
| **Refresh** clicked | at once, always |

"Active" means that you sent a message in Claude Code or the status line saved new limits.

If the server answers with HTTP 429 (too many requests), CCM waits **5, 10, 15, 30, then 60 minutes**,
one step for each 429 in a row. One successful answer resets the steps. If the regular interval is
longer than the step, the regular interval applies.

## Privacy

- CCM contacts only `api.anthropic.com`, and only to read your usage.
- It reads the access token that Claude Code keeps in the macOS Keychain. It uses Apple's
  `/usr/bin/security` tool, so rebuilding the app should not bring up a Keychain prompt.
- It never stores, logs or renews the token. An expired token is not sent.
- Everything it saves stays in `~/Library/Application Support/CCM`: the last known numbers, the limits
  from the status line and the time of your last message.

## Troubleshooting

| Problem | What to do |
| --- | --- |
| Nothing in the menu bar | Run `open /Applications/CCM.app`. If it is already running, the menu bar may be full: quit another menu bar app |
| "Sign in to Claude Code" | Run `claude` in Terminal, sign in, then click **Refresh** |
| "Claude Code token expired" | Run `claude`. Only the command line version renews the token. CCM notices within about 30 seconds |
| Dimmed numbers | Check your connection. CCM retries on its own, or click **Refresh** |
| CCM does not start at login | Allow it in **System Settings → General → Login Items** |

To see the logs:

```sh
log show --last 10m --style compact --predicate 'subsystem == "local.ccm.menubar"'
```

## Uninstall

Turn off **Launch at login** in the settings, quit CCM, then run:

```sh
rm -rf /Applications/CCM.app "$HOME/Library/Application Support/CCM"
defaults delete local.ccm.menubar
```

If you connected Claude Code, also remove the hook and the status line from `~/.claude/settings.json`.

## Development

```sh
swift build
swift run CCMCoreTests
```

The tests are a plain executable, because XCTest and Swift Testing need Xcode.

| Path | Content |
| --- | --- |
| `Sources/CCMCore` | Parsing, Keychain and HTTP access, refresh rules, saved numbers |
| `Sources/CCM` | Menu bar, dropdown, settings, file watching |
| `Sources/CCMCoreTests` | Tests |
| `scripts` | App bundle script, `Info.plist`, icon |

## Credits and license

CCM is a fork of [Claude Usage — macOS Menu Bar](https://github.com/przemekrudzki/claude-usage-menubar)
by Przemek Rudzki, developed independently. Reading the token, the usage client and the base of the
interface come from there.

Released under the [MIT License](LICENSE).
