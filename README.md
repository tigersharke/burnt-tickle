# Burnt Tickle

Lightweight screenshot capture and annotation for X11, in Tcl/Tk (+ vendored tkpath).
Inspired by classic Flameshot-style workflows without Qt/Wayland requirements.

## Goals
- Very low dependency footprint (no Qt)
- Pure X11 focus (no Wayland requirements)
- Useful annotation tools (arrows, shapes, text, markers, privacy blur)
- Designed with FVWM 3.x in mind, but usable elsewhere

## Features
- Fullscreen and region capture (scrot; region geometry via slop or xrectsel)
- Capture delay (UI spinbox and CLI `--delay N`); CLI autograb (`--region`, `--fullscreen`)
- Annotations: arrows; rectangles and ovals (outline, filled, highlight, blur, spotlight)
- Text with live ghost preview (click to place)
- Numbered markers with contrast-aware fill, label, and ring
- PNG save; **Copy** to clipboard (xclip preferred)
- **Open with** cascades: current view (with annotations) or initial capture file
- **Export scale** presets (optional shrink-to-fit box; aspect ratio preserved; no upscale)
- Working image size matches the capture by default (full resolution when possible)
- Busy indicator during delay / convert / load (including CLI autograb)
- User config under `~/.burnt-tickle` or `~/.config/burnt-tickle`
- Entry guards (invalid values restored on leave)
- Developer triage: `--testing`, `--without-*`, `-q` / `--quiet`

### Image size

Large captures are loaded at **full resolution** into the editor when possible.
The editor window is limited to roughly **80% of the screen** with scrollbars so
the UI does not force a full-desktop window.

Save, Copy, and Open → *Added annotations* follow the working image size when
export uses the normal path. Optional **Scale** presets only **shrink** the
saved file to fit inside a chosen box (for example 1920×1080); small images are
not stretched.

Optional config keys `capture_max_width` / `capture_max_height` can limit the
working size (`0` = no cap, the default). If a full-resolution load fails,
Burnt Tickle may fall back to a smaller working size and report that in the
status/log.

When a capture is as large as the display, Save may write the **base capture
photo** at full pixel size (screen-grab of the canvas cannot show every pixel
under the tool rows). Open → *Initial capture* always refers to the grab file
on disk.

Earlier builds often downscaled large grabs toward 1920×1080 on load; that is
no longer automatic.

### Export scale (config)

In `burnt-tickle.conf` use `key = value` form, for example:

```text
export_scale = none
# export_scale = 1080p
# export_scale = max-2048

## Requirements

**Required (runtime)**
- Tcl/Tk 9.x
- scrot
- ImageMagick (`magick`; used for convert/load and some effects)

**Optional (runtime)**
- slop — preferred region geometry
- xrectsel — geometry fallback (PATH or vendored under `vendor/xrectsel`)
- xclip — clipboard image copy (xsel is a weaker fallback)
- ImageMagick `import` — only if built with X11 screen-grab support
- xwd — extra export/grab path when available

**Build (vendored tkpath)**
- Tk source tree with `generic/tkInt.h` (see `configure.tcl` / FreeBSD port)

## Quick start
```text
tclsh9.1 src/burnt.tcl
tclsh9.1 src/burnt.tcl --region
tclsh9.1 src/burnt.tcl --fullscreen
tclsh9.1 src/burnt.tcl --fullscreen --delay 3
```
Installed name is typically burnt-tickle (wrapper from the FreeBSD port or your install).

## Capture tips
- Region: drag a rectangle (slop); double-click a window for that window (incl. frame);
  double-click desktop for a large/fullscreen-style grab (tool-dependent)
- Delay spinbox: wait before fullscreen grab, or after region geometry before the shot
- Startup banner lists detected tools and capture order (runtime, not build-time)

## Capture helpers

Region and fullscreen capture use external tools when present on the
system (or bundled helpers such as xrectsel). Availability is detected
**each time Burnt Tickle starts**, not only when the package was built.
Installing or removing scrot, slop, ImageMagick, or xrectsel later
changes the startup banner and the capture order without reinstalling
Burnt Tickle. Optional `--without-*` flags force a tool to be ignored
for testing.

## CLI
- `-q` / `--quiet` — less terminal logging
- `--region` — Autograb region after UI is ready
- `--fullscreen` — Autograb fullscreen after UI is ready
- `--delay N` — wait N seconds before capture (0–30); works with autograb
- `--sample` — Load built-in test image (no capture)
- `--testing` — cycle capture backends (developer triage)
- `--without-scrot, --without-slop, --without-xrectsel, 
	--without-imagemagick, --without-xwd` — Pretend tool absent
- `-h` / `--help`

## Config
Example: share/burnt-tickle.conf.example (installed under share/burnt-tickle/
when packaged). On first run a user config is created under the preferred config
directory as burnt-tickle.conf.

Useful keys include fonts, open_with, export_dir, capture delay, export_scale and optional
capture_max_width / capture_max_height.

## FreeBSD
Port leaf: https://github.com/tigersharke/freebsd-burnt-tickle

## License
BSD-2-Clause
