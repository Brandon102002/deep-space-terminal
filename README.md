# Deep Space Terminal

A space theme for **Windows Terminal** and **Claude Code** on Windows 10 and 11:

- **Rotating James Webb Space Telescope backgrounds**: 45 Webb images (Cosmic Cliffs, Pillars of Creation, the Horsehead, Crab and Southern Ring nebulae, Stephan's Quintet, the Whirlpool Galaxy and more), changing twice a week. That's a full cycle of about 5 months. Each image has its own opacity, measured so text stays readable on bright nebulae and dark deep fields alike.
- **A "Deep Space" color scheme**: near-black navy with aurora teal, nebula violet and solar amber.
- **`oxygen`, a Claude Code plugin**: a context-window gauge above the prompt, plus a small astronaut whose mood follows it and the name of the background now showing:

  ```
  ✦ CTX ▕██▍··········▏ 12%  116k / 1M   [•ᴗ•]✧ cruising   🔭 Cosmic Cliffs (Carina Nebula)
  ```

  The bar is teal below 60%, amber from 60% and red from 80%. A toast warns you at 75% and 90%.

## Requirements

- Windows 10 or 11, with Windows PowerShell 5.1 (built in) or PowerShell 7.
- [Windows Terminal](https://aka.ms/terminal) for the backgrounds and colors. Windows 11 has it already. On Windows 10: `winget install Microsoft.WindowsTerminal` or the Microsoft Store, then open it once.
- [Claude Code](https://claude.com/claude-code) for the `oxygen` gauge (optional).
- About 30 MB of disk space for the images.

## Install

```powershell
git clone https://github.com/Brandon102002/deep-space-terminal
cd deep-space-terminal
powershell -ExecutionPolicy Bypass -File .\install.ps1
```

`-ExecutionPolicy Bypass` lets this one script run without changing your machine's PowerShell policy. If you downloaded a ZIP instead of cloning, run `Get-ChildItem -Recurse | Unblock-File` in the folder first.

Options (combine freely):

| Option | What it does |
|---|---|
| `-Period daily\|semiweekly\|weekly\|monthly` | How often the background changes (default: `semiweekly`, Mon + Thu) |
| `-ProfileGuid "{...}"` | Which Windows Terminal profile to theme (default: your default profile) |
| `-NoSchedule` | Don't create the scheduled task |
| `-NoClaude` | Don't install the Claude Code plugin |
| `-NoTerminal` | Don't change Windows Terminal (plugin only) |

Running `install.ps1` again is safe. Use it to change options or to retry images that failed to download.

### Only the Claude Code plugin

At the prompt of a Claude Code terminal session:

```
/plugin install oxygen --marketplace Brandon102002/deep-space-terminal
```

Answer `y` to add the marketplace, then pick the **user** scope so every session loads it. From a shell instead:

```
claude plugin install oxygen --marketplace Brandon102002/deep-space-terminal
```

In the Claude desktop app, where `/plugin` doesn't run: click **+** next to the prompt box, then **Plugins**, **Add marketplace** with `Brandon102002/deep-space-terminal`, then **Add plugin**.

Inside Claude Code: `/o2` prints a one-line readout, and `/o2 pet` toggles the astronaut (`/o2 pet on` / `/o2 pet off`). The plugin works on any OS, but the background name only shows where this installer is set up.

## What it changes on your PC

Everything below is undone by the uninstaller.

- **`%LOCALAPPDATA%\DeepSpaceTerminal`**: the scripts, the images (downloaded from `cdn.esawebb.org`), and a small config and log.
- **Windows Terminal `settings.json`**:
  - adds the `Deep Space` scheme;
  - on one profile only, sets the color scheme, background image and opacity, window transparency (`opacity`, `useAcrylic`), the font (Cascadia Code 12, which ships with Windows Terminal), cursor shape and padding.
  - A timestamped backup (`settings.json.before-deep-space-*`) is written first, and the values it replaces are recorded so uninstall can put them back.
  - Comments and trailing commas in the file are dropped when it's rewritten; the backup keeps them.
- **A per-user scheduled task**, "Deep Space Terminal background". It runs `rotate.ps1` at logon and daily at 09:00, catching up if the PC was off. It runs hidden with `-ExecutionPolicy Bypass` for that one process, so it works even where the policy is `Restricted`.
- **Claude Code**: adds this repo as a plugin marketplace and installs `oxygen` for your user.

It sends no data anywhere: the only network traffic is downloading the images from ESA/Webb and, if you use Claude Code, fetching the plugin from GitHub.

## Using it

```powershell
$dst = "$env:LOCALAPPDATA\DeepSpaceTerminal"
& "$dst\scripts\rotate.ps1" -Status     # what's showing now and what's next
& "$dst\scripts\rotate.ps1" -Next       # skip ahead one image (remembered)
& "$dst\scripts\rotate.ps1" -Previous   # go back one
```

To adjust an image that's too bright or faint for you, edit its `opacity` in `%LOCALAPPDATA%\DeepSpaceTerminal\data\images.json`: lower is dimmer and more readable.

The image comes from the **date**, not from how often the script ran. So it never drifts, double-running is harmless, and a PC that was off for weeks shows the right image at the next logon.

## VS Code

VS Code's terminal can't show background images. [`vscode/terminal-colors.jsonc`](vscode/terminal-colors.jsonc) has the same Deep Space colors and font, for pasting into your VS Code user settings. The installer never edits VS Code settings. The `oxygen` gauge works in Claude Code sessions running in VS Code's terminal.

## Uninstall

```powershell
powershell -ExecutionPolicy Bypass -File "$env:LOCALAPPDATA\DeepSpaceTerminal\uninstall.ps1"
```

It removes the task, restores the Windows Terminal values it changed, removes the scheme if nothing else uses it, uninstalls the Claude Code plugin and deletes the install folder. Use `-KeepFiles` to keep the images, or `-KeepClaudePlugin` to keep the gauge.

## Credits and license

- **Images**: NASA, ESA, CSA, STScI, published by [ESA/Webb](https://esawebb.org) under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/). They are **not** stored in this repository: the installer downloads them from ESA/Webb. See [CREDITS.md](CREDITS.md) for each image.
- **Code**: [MIT](LICENSE).

This is an independent project, not affiliated with or endorsed by NASA, ESA, CSA, STScI, Microsoft or Anthropic.
