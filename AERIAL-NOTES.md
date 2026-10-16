# The native aerial pipeline, and why LiveDesk exists

Investigated on a MacBook Air M4, macOS Sequoia **15.7.3** (build 24G419),
2560x1664 display. Everything below was verified on that machine, not inferred
from documentation.

## The short version

macOS will not animate a video wallpaper on the desktop. `WallpaperAgent`
pauses playback the instant the presentation mode leaves `locked`, and there is
no setting, plist key, or entitlement-free API that changes it.

## The evidence

The causal chain, verbatim from `log show`:

```
19:30:09.689  WallpaperAgent           [coordinator]  Presentation mode did change: 'locked' -> 'default'
19:30:09.690  WallpaperVideoExtension  [extension]    update: Presentation Mode: 'locked' -> 'default'
19:30:09.690  WallpaperVideoExtension  [video-player] Pause Called
        ... ramp down over ~13s ...
19:30:22                                              rate 1.00 -> 0.00 at timebase t=53.409
```

Across ten lock/unlock cycles in a six-hour log this was **100% deterministic**:
`'default' -> 'locked'` is always followed by `Play Called`, and
`'locked' -> 'default'` always by `Pause Called`.

`PresentationMode` has exactly four cases -- `default`, `idle`, `locked`,
`screenSaver` -- resolved by `PresentationModeResolver` inside `WallpaperAgent`
from assertions that **`loginwindow`** takes and releases. `default` is the only
one that doesn't animate.

### It is not the file ending

A tempting theory is that playback simply runs out of video. It doesn't. The
installed file is exactly **301.75 s**, and in six hours of logs the furthest
any actively-decoding queue reached was **t = 53.4 s** -- 18% of one pass. The
pause fires mid-clip, wherever playback happens to be when you unlock.

So the desktop never "plays one pass and freezes". It plays for exactly as long
as the screen is locked, then stops.

By the same token, the lock screen isn't "looping" either -- it is simply still
in `locked` mode with nothing telling it to stop. Every locked interval observed
was 2-35 seconds, so **whether the wrap at 301.75 s actually works was never
demonstrated.** Given the known loop-boundary bug (`Error copying sample buffer.
Buffer was nil.`), treat that as untested rather than working.

One trap worth recording: an abandoned extension instance can leave a timebase
free-running at `rate=1.00` long past the file duration (one read 699.9 s). That
is not playback. Check `frames enqueued` and `max PTS` -- if they are `0` and
`nan`, the queue is empty and the clock is meaningless.

### Every route around it is closed

| Route | Status |
|---|---|
| A loop/playback key in `entries.json` | No such key. Assets carry only `id`, `url-*`, `previewImage`, `categories`, `pointsOfInterest`. |
| A per-surface key in `Store/Index.plist` | No. Only two providers exist: `com.apple.wallpaper.choice.image` and `default`. |
| `WallpaperForcedOverride` | Substitutes *which* wallpaper (`override-picture-path`), not whether it plays. |
| `ScreenSaverEngine -background` | The string does not exist in the Sequoia binary. Removed. |
| Write your own wallpaper extension | Extension point `com.apple.wallpaper` requires **`com.apple.private.wallpaper.extension`**. Apple-only. |

That last row is why Phosphene is Tahoe 26+ only, and why no third-party
extension can register on 15.7.3.

### Reproduce it yourself

```bash
log stream --predicate 'subsystem == "com.apple.wallpaper"' --style compact \
  | grep -E "Presentation mode did change|Pause Called|Play Called"
```

## The byte-swap (what still works, and what it's for)

macOS resolves an aerial UUID to a path and plays whatever `.mov` is there --
nothing re-validates the bytes. So replacing the file while keeping the filename
makes the system play a custom video believing it is still Apple's.

This gets you animation on **lock, wake and unlock** only. It cannot animate the
desktop, for the reasons above. That is the job LiveDesk does.

Three pieces are involved:

- **A short source clip.** Plain 1080p H.264 is fine. The same file feeds both
  the aerial encoder and LiveDesk.
- **The encode** -- the source looped to ~5 minutes and re-encoded with HEVC
  temporal sub-layers, which is what makes it ~450 MB. Produced by
  [AlexisBCD's encoder](https://github.com/AlexisBCD/macos-custom-video-wallpaper-fix);
  no public tool can emit these layers.
- **The install slot** -- an existing aerial's UUID under
  `/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS/`.
  The encode is copied over that filename. `6D6834A4-...` is Sequoia Sunrise,
  the system default.

The encode only ever lives at the install slot once it's in place, so there's
no need to keep a second copy around.

### The recipe

```bash
# 1. crop/prepare source to 16:9
ffmpeg -i source.mp4 -an -vf "crop=1920:1080" \
  -c:v libx264 -crf 18 -pix_fmt yuv420p qingxiao.mov

# 2. encode with HEVC temporal sub-layers (17 loops ~ 5 min, 12 Mbps)
cd ~/Downloads/macos-custom-video-wallpaper-fix
./encode_temporal ~/Downloads/qingxiao.mov ~/Downloads/qingxiao-aerial.mov 17 12

# 3. verify -- need sgpd 'tscl', sgpd 'tsas', csgm 'tscl', csgm 'tsas'
python3 groups.py ~/Downloads/qingxiao-aerial.mov

# 4. install over an existing aerial's UUID
cd "/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS/"
sudo cp ~/Downloads/qingxiao-aerial.mov 6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.mov
sudo xattr -c 6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.mov
sudo chown root:wheel 6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.mov
pkill -x WallpaperAgent
```

### Why the temporal sub-layers are mandatory

Apple's aerials are HEVC with **temporal scalability** -- multiple sub-layers
described by `tscl`/`tsas` sample groups. The unlock ramp-down slows the video
by dropping the higher temporal layer. With no temporal layers there is nothing
to drop, so `WallpaperExtensionKit.VideoSampleReadingErrors Code=4`
(`noTemporalInfo`) fires and the desktop composites nothing -- the black-screen
bug.

No public encoder emits this. Not ffmpeg (`libx265` or `hevc_videotoolbox`), not
Apple's `avconvert`. It requires driving `VTCompressionSession` directly with
`kVTCompressionPropertyKey_BaseLayerFrameRate`. Credit:
<https://github.com/AlexisBCD/macos-custom-video-wallpaper-fix>

10-bit (Main 10) isn't needed for playback, only for the System Settings
thumbnail to render correctly.

**None of this applies to LiveDesk**, which uses plain AVFoundation.

### Restore Apple's original

No local backup is needed -- every aerial's real download URL is in the
`url-4K-SDR-240FPS` field of `entries.json`, so the original can always be
re-fetched:

```bash
SLOT="/Library/Application Support/com.apple.idleassetsd/Customer/4KSDR240FPS/6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.mov"

python3 -c "
import json
d = json.load(open('/Library/Application Support/com.apple.idleassetsd/Customer/entries.json'))
print(next(a['url-4K-SDR-240FPS'] for a in d['assets'] if a['id'].startswith('6D6834A4')))
" | xargs curl -L -o /tmp/aerial-original.mov

sudo cp /tmp/aerial-original.mov "$SLOT"
sudo xattr -c "$SLOT"
sudo chown root:wheel "$SLOT"
pkill -x WallpaperAgent
```

## The System Settings thumbnail

Swapping the `.mov` does **not** change the preview image or the name -- those
are separate assets. The pane keeps saying "Sequoia Sunrise" over a redwood
photo. The preview lives at:

```
/Library/Application Support/com.apple.idleassetsd/snapshots/asset-preview-6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.jpg
```

214x130, and despite the `.jpg` extension it is actually **PNG data**.

```bash
SNAP="/Library/Application Support/com.apple.idleassetsd/snapshots/asset-preview-6D6834A4-2F0F-479A-B053-7D4DC5CB8EB7.jpg"

ffmpeg -y -ss 3 -i ~/Downloads/qingxiao.mov -vframes 1 \
  -vf "scale=214:130:force_original_aspect_ratio=increase,crop=214:130" \
  /tmp/qingxiao-preview.png

sudo cp "$SNAP" ~/Downloads/aerial-preview-backup.jpg     # back up Apple's first
sudo cp /tmp/qingxiao-preview.png "$SNAP"
sudo xattr -c "$SNAP"
sudo chown root:wheel "$SNAP"
pkill -x WallpaperAgent
```

Quit and reopen System Settings to see it refresh. Purely cosmetic, and
`entries.json` still holds a remote `previewImage` URL
(`sylvan.apple.com/.../A007_C0001.png`), so macOS may re-download and clobber it.

The **name** comes from `localizedNameKey: A007_C0001_NAME` in
`TVIdleScreenStrings.bundle` (44 language directories). Changeable, but messier
than it's worth.

## After a macOS update

An update rebuilds the aerial folder and restores Apple's files. LiveDesk is
unaffected -- it touches nothing the installer owns. To restore the aerial half:

1. Re-run step 4 of the recipe (the `.mov` swap).
2. Optionally re-run the thumbnail swap.

## Dead ends

Verified not to matter, mine and the encoder author's -- recorded so nobody
retries them:

- Container / filename / UUID / catalog entry changes
- Colour atom `colr` / BT.709, track aperture `tapt`, `sdtp` / `cslg`
- 8-bit vs 10-bit (irrelevant to the black screen)
- Frame rate 24 -> 240 fps, timescale 240000
- B-frames / `ctts`
- Re-encoding with Apple's `avconvert`
- Hand-matching Apple's specs via ffmpeg (hevc, 3840x2160, yuv420p10le,
  240 fps) -- still black, because ffmpeg cannot emit temporal layers
- Lengthening the file alone (fixes the loop freeze, not the black screen)
- `killall WallpaperVideoExtension` (the Proton0 fix)
- Reduce Motion

## Apps evaluated

| App | Result |
|---|---|
| **Wallnetic** (free, MIT) | Desktop loops continuously. Overlay app; pauses on lock. Rewrites `Index.plist` with still-frame JPGs -- 429 stale entries were left behind after uninstall. |
| **VideoPaper** | Same overlay approach; macOS filed the video as a *photo*, no play badge. |
| **WallSpace** | Gallery pane never loaded. Local drag-and-drop worked. Uninstalled. |
| **Customized Aerial Screen Saver** | Source-only, no releases. Doesn't address the encoding problem. |
| **Phosphene** (free, MIT) | Best-in-class, but **Tahoe 26+ only** -- it needs the private wallpaper extension point. |
| **Wallper / Backdrop** (paid) | Claim desktop + lock screen, Sonoma->Tahoe. Untested. |

## The key distinction

Continuous desktop motion requires a process decoding video the whole time.
Apple's aerial pipeline is built for motion-on-transition-then-freeze. These are
different systems with different rules, and they can run together: the aerial
for lock and wake, LiveDesk for the desktop.
