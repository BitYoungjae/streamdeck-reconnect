# streamdeck-reconnect

A small macOS login agent that brings an Elgato Stream Deck back when the
Stream Deck app loses it after sleep, wake or reconnecting a dock.

Unofficial; not affiliated with Elgato or Corsair.

## The problem

After the Mac wakes, the Stream Deck app starts, or a Thunderbolt dock is
reconnected, the deck freezes. The keys and screens keep showing what was on
them before, and pressing keys or turning dials does nothing. The Stream Deck
app is no longer connected to the deck. Unplugging and replugging the deck
fixes it. The app's log
(`~/Library/Logs/ElgatoStreamDeck/StreamDeck.log`) shows:

```
DeviceHIDNotifier  ADDED  unit @(1)[4057/132/...] waiting is over, reason to report now: failure
DeviceComm         err    [...]: Preheat  Read FW version: FAILED
ESDAppController          Problem with connecting HID device @(1)[4057/132/...]: -1
DeviceManager      CORE   device purged @(1)[4057/132/...]
```

On each of those events the app opens the deck once. If that first request
fails, it drops the deck and does not try again. The deck is still attached,
so no new attach event arrives, and the app waits until someone replugs the
deck. When a deck is newly attached, the app waits about five seconds before
opening it, and that open worked every time we saw it.

## What this does

It gives the app the fresh attach it needs:

1. It sleeps until the Stream Deck app writes to its log. The app logs every
   resume, attach and failure, so the agent wakes exactly when something
   happens. There is no polling.
2. It then reads the IOKit registry and checks four things: a Stream Deck is
   on USB, the app is running, the screen is unlocked with the display awake,
   and the app holds an HID connection to the deck.
3. If the app does not hold a deck it should hold, the agent waits 8 seconds,
   in case the app is still in its own attach wait. If the same deck is still
   not held, the agent re-enumerates that one USB device. This works like
   replugging it, without cutting power. The app sees a new attach and opens
   the deck about five seconds later.

It never touches other USB devices or other Elgato devices, such as cameras
and microphones. It does nothing while the screen is locked or the display is
asleep, because the app releases the deck on purpose then. It resets at most
3 times in 10 minutes, so a deck the app cannot open for another reason is
not reset over and over.

Typical recovery time is about 15 seconds after the failure. When idle, it
uses no CPU, has no wakeups and has about 3.5 MB memory footprint. It needs no
root and no special permissions.

## Install

You need macOS and the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/BitYoungjae/streamdeck-reconnect.git
cd streamdeck-reconnect
./install.sh
```

`install.sh` builds the binary into
`~/Library/Application Support/streamdeck-reconnect/` and loads a LaunchAgent
(`local.streamdeck-reconnect`) that starts at login and restarts if it exits.
Run it again to update.

To remove it:

```sh
./uninstall.sh
```

## Use

The agent writes one line when it starts and one line for each reset:

```sh
tail ~/Library/Logs/streamdeck-reconnect.log
```

```
2026-12-09T19:22:25+09:00 deck XXXXXXXXXXXX not held by the app; re-enumerated it
```

The binary also has two manual commands:

```sh
"$HOME/Library/Application Support/streamdeck-reconnect/streamdeck-reconnect" status
"$HOME/Library/Application Support/streamdeck-reconnect/streamdeck-reconnect" reset
```

- `status` shows whether the app holds each deck.
- `reset` re-enumerates every Stream Deck now.

## Tested with

- Stream Deck + (firmware 2.0.3.9) behind a CalDigit TS4 dock
- Stream Deck app 7.6.1
- macOS 27.2 on Apple silicon

Other Stream Deck models should work: the agent matches any USB device from
Elgato (vendor `0x0fd9`) whose product name contains "Stream Deck". It relies
on the app writing its log to `~/Library/Logs/ElgatoStreamDeck/StreamDeck.log`
and on the app's process being named `Stream Deck`; if a future app version
changes either, the agent stays idle rather than misbehaving.

## License

MIT
