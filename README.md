# ClipClean

> Copy from terminal, paste clean text. No more broken line wraps.

When you copy text from a terminal (PowerShell, CMD, Claude CLI, etc.), the output is hard-wrapped at the terminal width. Pasting it into a document gives you ugly mid-sentence line breaks.

**ClipClean** runs silently in the background. Every time you `Ctrl+C`, it automatically cleans the clipboard: joins wrapped lines within paragraphs, while preserving real paragraph breaks.

## Before & After

```
BEFORE (raw copy from terminal):                AFTER (ClipClean):

The terminal blinked at 2 AM. Maya typed         The terminal blinked at 2 AM. Maya typed one last
one last desperate question about her             desperate question about her broken deployment
broken deployment pipeline,                       pipeline, half-expecting silence.
half-expecting silence.
                                                  Maya leaned back and stared at the ceiling.
Maya leaned back and stared at the
ceiling.
```

## Install

### One-liner (remote)

```powershell
irm https://raw.githubusercontent.com/YOUR_USER/clip-clean/main/install.ps1 | iex
```

### Local

```powershell
git clone https://github.com/YOUR_USER/clip-clean.git
cd clip-clean
.\install.bat
```

That's it. No admin rights needed. It starts immediately and auto-starts on every login.

## How it works

1. A lightweight PowerShell daemon polls the clipboard (default: every 300ms)
2. When new text is detected, it cleans terminal line wraps:
   - Lines within the same paragraph -> joined into one
   - Blank lines between paragraphs -> preserved
   - Lists (`-`, `*`, `1.`), headings (`#`), code fences (`` ``` ``) -> kept intact
   - CJK text joined without extra spaces
3. The cleaned text is written back to the clipboard
4. You paste as normal with `Ctrl+V`

## Configuration

After install, edit `config.json` in the same folder:

```json
{
    "pollingIntervalMs": 300,
    "enabled": true,
    "collapseMultipleSpaces": true,
    "smartCJK": true
}
```

| Option | Default | Description |
|--------|---------|-------------|
| `pollingIntervalMs` | `300` | How often to check the clipboard (ms) |
| `enabled` | `true` | Set to `false` to pause without uninstalling |
| `collapseMultipleSpaces` | `true` | Collapse `multiple   spaces` into one |
| `smartCJK` | `true` | Join CJK characters without adding spaces |

Changes take effect after re-running `install.bat` or rebooting.

## Uninstall

Double-click `uninstall.bat`, or:

```powershell
powershell -File uninstall.ps1
```

This removes the scheduled task. Files remain in the folder for easy re-install.

## Files

```
clip-clean/
  install.ps1       # Installer (also the single-file remote installer)
  install.bat       # Double-click to install
  uninstall.bat     # Double-click to uninstall
  config.json       # Your settings (created on first install)
  clip-daemon.ps1   # Background daemon (created on install)
  uninstall.ps1     # Uninstaller (created on install)
```

Only `install.ps1`, `install.bat`, and `uninstall.bat` are in the repo. The rest are generated at install time.

## Requirements

- Windows 10 / 11
- PowerShell 5.1+ (built into Windows)
- No admin rights required

## License

[MIT](LICENSE)
