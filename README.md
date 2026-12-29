# Claude Tasks

A macOS menu bar app, floating panel and desktop widget that show every Claude Code session you have running, and which ones are waiting on you.

[![Claude Tasks launch video](docs/media/brag.jpg)](docs/media/brag.mp4)

*Click the image to play the 22-second video.*

## What it does

- **Menu bar:** a count of sessions working and waiting on you (`✦ 3 · 1!`). Click it for the full list, grouped into Needs you, Working and Idle.
- **Floating panel:** a glass panel pinned above your windows on every Space. Sessions are sorted into Needs you, Working and Just finished, and each row shows how long it has been in that state. Archive sessions or mark them idle from the row menu.
- **One click to the chat:** clicking a session opens that chat in the Claude desktop app.
- **Scratch pad:** notes at the bottom of the panel, saved as you type.
- **Desktop widget:** small, medium and large sizes, with counts and the sessions that need you.

It reads the session files Claude Code already writes to `~/.claude/sessions/`. Nothing else needs setting up.

## Build and install

Requires macOS 14 or later and the Swift toolchain (Xcode or the Command Line Tools).

```bash
./build.sh            # builds build/ClaudeTasksBar.app
./build.sh install    # also copies it to ~/Applications and launches it
```

The widget needs a real code-signing certificate. `build.sh` uses the first Apple Development identity in your keychain, falls back to ad-hoc signing, and can be overridden with `SIGN_ID`.

The app turns on launch at login the first time it runs. You can switch that off from the menu.
