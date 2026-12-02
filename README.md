# genA

A quiet, fast macOS media player with Liquid Glass surfaces, a MetalFX picture
pipeline, optical-flow motion smoothing, an HRTF listening stage, and a bespoke
display face drawn entirely in vectors.

genA is named for the generation of detail it tries to recover: the frame you
did not have, the sound stage you did not record, the last few hundred lines of
resolution your display was waiting for.

---

## Design

The interface is built around warm paper, hairlines, one accent, and generous
space. Three surfaces:

- **Library** — searchable, droppable, with artwork-derived colour.
- **Stage** — artwork or film, title set in New York, a live spectrum ribbon.
- **Studio** — every control that changes the picture, the sound, or the mood.

Two hand-drawn faces ship inside the app, as vector skeletons, not fonts:

- `InkFace` — the `genA` logotype: a two-storey `g` with a long tail, an open
  `e`, a shoulder `n`, and a high-contrast `A`, on a 1000-unit em, drawn through
  Catmull–Rom curves so it stays crisp at any size.
- Tabular numerals `0–9` plus `:` for the transport clock.

Because this toolchain cannot load SwiftUI's macro plugin, local view state lives
in tiny `ObservableObject` holders (`HoverFlag`, `ScrubState`, `SidebarHover`)
rather than `@State`.

Palette is lifted from artwork through Core Image: an area average, a vivid pixel
pick, then a gentle pull toward genA's terracotta arc. With no artwork, a
deterministic warm palette is derived from the title.

---

## Picture pipeline

```
AVPlayer ──► AVPlayerItemVideoOutput (BGRA, IOSurface, Metal compatible)
          │
          ▼
CVMetalTextureCache (zero copy, no readback)
          │
          ├─ current frame ──┐
          ├─ next frame ─────┤  LK optical flow (quarter-res luma, 8×8 blocks)
          │                  ▼
          │        motion-compensated mix →  blend texture
          │                  │
          ▼                  ▼
     MetalFX spatial scaler (auto ≤ 2×, or always 2×)
          │
          ▼
  present pass, aspect-fit quad, letterboxed
```

- **Zero-copy textures.** Frames never leave the GPU; `CVMetalTextureCache`
  wraps each IOSurface directly.
- **Motion smoothing.** A compute kernel builds quarter-resolution luma, then a
  Lucas–Kanade style solver per 8×8 block produces a motion field. A fragment
  shader warps the two neighbouring frames along that field and blends with the
  display phase, falling back to a plain cross-fade wherever the warped samples
  disagree (cuts, occlusion, grainy areas).
- **Occasional paths.** Smoothing is only attempted when a second decoded frame
  is already available; otherwise the current frame is presented untouched.
- **Upscaling.** MetalFX spatial scaling is driven from the drawable size:
  `Auto` reconstructs only when the window is larger than the source,
  `Maximum` always reconstructs at 2× (capped where sane).
- **Energy.** `MTKView` pauses when nothing is playing, and the interpolation
  path is skipped entirely when disabled.

## Sound

Two paths, one spectrum.

- **Audio files** run through `AVAudioEngine`:
  `player → timePitch → 10-band EQ → mixer → HRTF environment → main mixer`.
  The mixer downmixes to mono for the environment node, which spatialises with
  `.HRTFHQ`; four profiles trim EQ and room geometry. Spectrum comes from a tap
  on the main mixer.
- **Films** play through `AVPlayer` with spatialisation enabled and a
  post-effects `MTAudioProcessingTap` that only mirrors samples into the
  analyser. No second decode, no extra graph.
- The analyser is a 1024-point `vDSP` FFT, 64 log-spaced bands, smoothing and
  peak decay, published to a dedicated feed so only the visualiser redraws.

For video, the equaliser and the interactive profile trims are not applied
because AVPlayer's audio is not routed through the engine; the spectrum is live
from the tap, and spatial audio is enabled per item.

---

## Build

Requires macOS 26 and the Swift 6.4 command line tools. SwiftUI macros are not
available in this toolchain, so the project is macro-free by design.

```sh
cd genA
make app          # release build + build/genA.app
open build/genA.app
```

or directly:

```sh
swift build --build-system native -c release
Scripts/build-app.sh release
```

`swift build` without `--build-system native` fails on this toolchain
(`SessionFailedError … property list`), so the Makefile always passes the flag.

## Shortcuts

| Action | Shortcut |
| --- | --- |
| Open media | ⌘O |
| Add media | ⇧⌘O |
| Play / pause | Space |
| Next / previous | ⌘→ / ⌘← |
| Toggle Studio | ⇧⌘S |

---

## Limitations, honestly

- Frame interpolation is an approximation: a single-scale Lucas–Kanade field with
  occlusion rejection, not a learned multi-scale model. Busy shots can show
  shimmer; turning smoothing off returns untouched frames.
- There is no HDR end-to-end path; MetalFX runs in perceptual mode on BGRA8.
- Video EQ and profile trims are not applied (see Sound above); audio files get
  the full chain.
- The app is packaged with ad-hoc signing for local use, not notarised.
- Only built and linked on this machine; the interactive playback path has not
  been exercised here (no media selected, no screen interaction), so treat the
  first launch as the real test.
- `.mkv`/`.avi` support depends on what AVFoundation can demux on the installed
  system.

## Layout

```
Sources/genA/
  App/      GenAApp, AppModel
  Core/     Models, Theme, Settings, Library, Artwork
  Media/    MediaEngine, VideoRenderer, Shaders, SpectrumScan
  Sound/    SoundEngine, Spectrum, VideoAudioTap
  UI/       RootView, Sidebar, NowPlaying, Transport, Studio, Components,
            Backdrop, Typeface
```

MIT licensed.
