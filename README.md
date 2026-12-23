# YTM Menubar

A small menu bar player for [ytm-rs](https://github.com/grapedjuice/ytm-rs), in Swift and
AppKit with no other dependencies. Click the menu bar icon for a popup with two cards, in
the style of Control Center: Now Playing (the song, a like button, a seek bar, and play
controls with shuffle and repeat) and Up next. It sits on Liquid Glass on macOS 26 and
later, and follows light and dark mode and your accent color. ytm-rs still does all the
playing: this app only talks to it over ytm-rs's local remote-control WebSocket
(`ws://127.0.0.1:26540`).

<p>
<img src="docs/popup-dark.png" width="320" alt="The popup in dark mode: a Now Playing card with Sweet Child O' Mine by Guns N' Roses, a like button, a seek bar and play controls, and an Up next card listing the next songs">
<img src="docs/popup-light.png" width="320" alt="The same popup in light mode">
</p>

When ytm-rs isn't running, the popup says so, with a button that opens it and one that tries to connect again:

<img src="docs/not-running.png" width="320" alt="The popup when ytm-rs isn't running: a message, an Open ytm-rs button, and a Retry button">

It uses about 14 MB before you first open it, about 29 MB after,
and about 37 MB while the popup is open.

**It needs a change in ytm-rs first.** ytm-rs's remote control doesn't yet send the Up
next list or take seek and jump commands. A follow-up pull request to ytm-rs adds them;
until it's merged, this app needs a ytm-rs built with that change.

## Build

Building needs the Xcode 27 command line tools (the macOS 27 SDK). The app runs on macOS 13 or later.

```sh
./build.sh          # builds YTM Menubar.app (ad-hoc signed), installs it in /Applications, restarts it
swift test          # protocol and cover tests
swift scripts/make-icon.swift   # redraws AppIcon.icns, only if you change the icon
```

## Run

1. In ytm-rs, turn on **Settings › Stream Deck** (the remote control).
2. `./build.sh` installs and starts `/Applications/YTM Menubar.app`. It shows up only in the menu bar, not in the Dock.
   Until ytm-rs answers, the popup says so, and offers to open it. The app tries to connect
   when it starts, each time you open the popup, and when you click **Retry**.

To start it at login, add the app in **System Settings › General › Login Items**.

## How it stays small

- While the popup is closed, nothing runs but the socket read: no timers, no views.
  The popup's views are built when it opens and thrown away when it closes.
- Each part of the popup (header, seek row, each list row) is its own view, so a
  snapshot redraws only the part that changed. Once a second that is the seek row.
- Views draw on the CPU into a small bitmap that becomes their layer's contents.
  Plain `draw(_:)` views, once redrawn, make AppKit draw on the GPU, which cost
  about 120 MB of graphics memory here.
- The views draw with transparent backgrounds over the system's glass (or a blur before
  macOS 26), so the glass, light and dark mode, and Reduce Transparency are the system's job.
- Covers are fetched at 96 px (the largest size shown, 48 pt at 2x), only for rows on screen,
  and kept in a 4 MB in-memory cache.

## License

GPL-3.0, the same as ytm-rs. See [LICENSE](LICENSE).
