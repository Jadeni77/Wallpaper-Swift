# LiveDesk

An animated desktop wallpaper for macOS Sequoia, in about 200 lines of Swift
with no third-party dependencies.

macOS cannot animate a video wallpaper on the desktop, and that is not a
configuration problem -- it is a deliberate, hard-coded policy with no way
around it. See [AERIAL-NOTES.md](AERIAL-NOTES.md) for the evidence. This app
is the remaining option: a process that draws the video itself.

## How this relates to your system wallpaper

LiveDesk does **not** change your wallpaper. It draws a window *on top of* it.
Bottom to top, your screen looks like this:

```
 4. app windows           (VS Code, Chrome, ...)
 3. desktop icons
 2. LiveDesk window       <-- the video plays here
 1. system wallpaper      <-- what System Settings controls
```

LiveDesk lives at layer 2. It hides layer 1 without touching it. Quit LiveDesk
and whatever System Settings has configured reappears instantly, unchanged.

That makes it a fundamentally different mechanism from byte-swapping a system
aerial, and the differences all favour this approach:

| | Aerial byte-swap | LiveDesk |
|---|---|---|
| Needs `sudo` | Yes | **No** |
| Modifies system files | Yes | **No** |
| Survives macOS updates | No -- reverts | **Yes** |
| Appears in System Settings | Yes, as "Sequoia Sunrise" | Never -- it doesn't know LiveDesk exists |
| Animates the desktop | No -- freezes on unlock | **Yes** |
| Animates lock / wake / unlock | **Yes** | No -- can't reach that surface |

The last two rows are why both are worth keeping. The aerial owns lock and
wake; LiveDesk owns the desktop. They never collide, because LiveDesk
deliberately pauses whenever the screen locks.

## Install

```bash
./install.sh ~/Downloads/qingxiao.mov
```

That single command does everything -- it calls `build.sh` itself, stops any
running copy, installs to `~/Applications`, copies the video to
`~/Library/Application Support/LiveDesk/wallpaper.mov`, and loads a LaunchAgent
so it starts at login. No Dock icon, nothing in the menu bar, no `sudo`.

Because the video is **copied**, the original is no longer load-bearing -- you
can clear `~/Downloads` freely afterwards.

### Which file to hand it

Use the plain source clip, **not** the aerial encode:

| File | Use it here? |
|---|---|
| `qingxiao.mov` (15 MB, 17.75 s) | **Yes** |
| `qingxiao-aerial.mov` (450 MB, 5 min) | No |

The big one is the HEVC encode with temporal sub-layers, which existed purely
to satisfy `WallpaperExtensionKit`. LiveDesk uses plain AVFoundation and needs
none of it -- the 17.75-second original loops seamlessly through
`AVPlayerLooper`. The large file would only cost disk and decode work for zero
benefit.

`.mp4` works too; AVFoundation handles H.264 and HEVC in either container, both
hardware-decoded on Apple silicon.

## Uninstall

```bash
launchctl bootout "gui/$UID/com.xiaobin.livedesk"
rm -rf ~/Applications/LiveDesk.app \
       ~/Library/LaunchAgents/com.xiaobin.livedesk.plist \
       ~/Library/Application\ Support/LiveDesk
```

## Battery behaviour

Playback stops whenever any of these is true. Pausing calls `player.pause()`,
which idles the VideoToolbox decode session rather than just hiding a layer
that keeps burning power.

| Condition | Source |
|---|---|
| Desktop covered, or you're on another Space | `NSWindow.occlusionState` |
| Low Power Mode on | `ProcessInfo.isLowPowerModeEnabled` |
| On battery at or below the threshold | `IOPowerSources` |
| Screen locked or screensaver running | `com.apple.screenIsLocked` / `screensaver.didstart` |
| Display asleep | `NSWorkspace.screensDidSleep` |

Each display gets its own window and player, so a covered screen pauses while
another keeps playing.

Measured at roughly **2.7% CPU / 33 MB** while decoding 1080p on an M4 Air.
To confirm the occlusion gate is doing its job, fully cover the desktop and
watch the CPU time stop advancing:

```bash
ps -o pcpu=,time= -p $(pgrep -x LiveDesk)
```

## If the video freezes

macOS's video decoder can deadlock with the player, leaving a still frame while
LiveDesk believes it is playing. A watchdog checks every 3 seconds that the
video is moving. After 4 misses in a row (within about 20 seconds) LiveDesk exits
with an error and launchd starts it again. Each restart is logged to
`~/Library/Logs/LiveDesk.log`.

It only restarts a video that has played at least once since launch, so an
unplayable file doesn't cause an endless restart loop.

To restart by hand:

```bash
launchctl kickstart -k "gui/$UID/com.xiaobin.livedesk"
```

## Settings

```bash
# pause on battery at or below this percentage (default 30)
defaults write com.xiaobin.livedesk BatteryThreshold -int 30

# 100 = only ever animate on AC;  0 = ignore battery level entirely
defaults write com.xiaobin.livedesk BatteryThreshold -int 100

# use a different video
defaults write com.xiaobin.livedesk VideoPath -string ~/Movies/other.mov

launchctl kickstart -k "gui/$UID/com.xiaobin.livedesk"   # apply
```

## Development

```bash
swift test      # the playback policy truth table
./build.sh      # produces dist/LiveDesk.app
```

`PlaybackPolicy.shouldPlay` is a pure function with no AppKit dependency. That
is where the entire gating decision lives, and where the tests point -- it is
the one place a battery bug could hide that is also the one place worth
unit-testing. The AppKit wiring is verified by running it.

Run a throwaway copy without installing anything:

```bash
./dist/LiveDesk.app/Contents/MacOS/LiveDesk -VideoPath ~/Downloads/qingxiao.mov
```

(AppKit reads `-Key value` pairs straight into `UserDefaults`, so this
overrides the setting without writing it to disk.)

## Known limitation

A 1920x1080 source on a 2560x1664 panel gets upscaled about 1.54x and cropped
roughly 13% horizontally by `resizeAspectFill`, so expect it slightly soft.

Only a taller master fixes this. A wider one doesn't help -- the original
MoeWalls asset is 2560x1080, wider but no taller -- and neither does
re-encoding: upscaling to 4K just interpolates the same 1080 rows of real
detail while multiplying the decode cost.
