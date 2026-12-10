# YTM Menubar

A small menu bar player for [ytm-rs](https://github.com/grapedjuice/ytm-rs), in Swift and
AppKit with no other dependencies. Click the menu bar icon for a popup with the
controls, the song, a seek bar and the Up next list. ytm-rs still does all the
playing: this app only talks to it over ytm-rs's local remote-control WebSocket
(`ws://127.0.0.1:26540`).

<img src="docs/popup.png" width="360" alt="The popup: play controls, Bohemian Rhapsody by Queen with a seek bar, and the Up next list">

It uses about 13 MB before you first open it, about 24 MB after,
and about 40 MB while the popup is open.

## Build

Needs the Xcode command line tools (Swift 5.9 or later), macOS 13 or later.

```sh
./build.sh          # makes build/YTM Menubar.app (ad-hoc signed)
swift test          # protocol and cover tests
```

## Run

1. In ytm-rs, turn on **Settings › Stream Deck** (the remote control).
2. Open `build/YTM Menubar.app`. It shows up only in the menu bar, not in the Dock.
   Until ytm-rs answers, the popup says so and the app retries every 2 seconds.

To start it at login, add the app in **System Settings › General › Login Items**.

## How it stays small

- While the popup is closed, nothing runs but the socket read: no timers, no views.
  The popup's views are built when it opens and thrown away when it closes.
- Each part of the popup (header, seek row, each list row) is its own view, so a
  snapshot redraws only the part that changed. Once a second that is the seek row.
- Views draw on the CPU into a small bitmap that becomes their layer's contents.
  Plain `draw(_:)` views, once redrawn, make AppKit draw on the GPU, which cost
  about 120 MB of graphics memory here.
- Covers are fetched at 80 px (the size they're shown at), only for rows on screen,
  and kept in a 4 MB in-memory cache.

## License

GPL-3.0, the same as ytm-rs. See [LICENSE](LICENSE).
