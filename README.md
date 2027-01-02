# Wallpaper Widget

A full-screen wallpaper picker with six layouts and an interactive bar widget for **Pollen**.

![Wallpaper Widget](wallpaper-widget/thumbnail.webp)

## Install (auto-updates)

1. Open **Settings → Plugins → Sources & Updates → Add source**.
2. Pick **Git repository**, give it a name (e.g. `wallpaper-widget`, no spaces), and paste:
   ```
   https://github.com/Ashur-D/wallpaper-widget
   ```
3. Search for **Wallpaper Widget** in **Settings → Plugins** and click **Install and enable**.

Pollen checks for updates automatically, or click **Refresh → Update** anytime.

### Keybind

Bind the picker to a key in your Umbriel config (`umbriel.toml`):

```toml
'Mod+Shift+W' = 'spawn pollen-msg panel-toggle ashur-d/wallpaper-widget:hub'
```

Or run it directly from a terminal:

```sh
pollen-msg panel-toggle ashur-d/wallpaper-widget:hub
```

## Layouts

Press **`v`** (or **`Shift+V`** to go backwards) to switch between 6 layouts:

- **Strip** — slanted slices across the screen that open up in the middle.
- **Stack** — stacked coverflow cards with a large hero in front.
- **Fan** — angled hand of cards.
- **Wall** — multi-row grid (`Up`/`Down` and scroll wheel move by row).
- **Bias** — full-screen hero wallpaper with slanted bands stacked along any screen edge (`Right`, `Left`, `Top`, `Bottom`).
- **Crescents** — full-screen hero wallpaper with nested circular previews anchored to any edge or corner.

## Keyboard Shortcuts

| Key | Action |
| --- | --- |
| `Left` / `Right` / `Up` / `Down` | Browse wallpapers (hold to keep scrolling) |
| `Enter` | Apply selected wallpaper |
| `Space` | Apply a random wallpaper |
| `v` / `Shift+V` | Next / previous layout |
| `/` | Search by filename |
| `s` | Sort order (Name, Newest, Last used, Largest, Colorful, Color, Shuffle) |
| `d` | Filter by subfolder |
| `f` | Filter by color, aspect ratio, or resolution (1080p+, 1440p+, 4K+) |
| `t` | Theme per wallpaper (saved in Pollen's wallpaper favorites) |
| `i` | Flip card for details (resolution, size, colors, reveal, copy, trash) |
| `p` | Full-screen preview |
| `m` | Switch target monitor (multi-monitor setups) |
| `u` | Undo last wallpaper change (up to 10 steps) |
| `h` / `?` | Hide/show top buttons / shortcut bar |
| `Tab` / `Shift+Tab` | Navigate buttons with keyboard |
| `Delete` | Move wallpaper to trash (asks to confirm) |
| `Esc` | Close |

## Bar Widget & Control Center

- **Bar widget (`widget`):** left-click toggles the picker, right-click picks a random wallpaper, scroll wheel cycles next/previous.
- **Control Center (`toggle`):** adds a quick toggle button to open/close the picker.

## Settings

Configure in **Settings → Plugins → Wallpaper Widget**:

| Setting | Default | Description |
| --- | --- | --- |
| `wallpaper_dir` | *(empty)* | Custom wallpaper folder. Leave empty to use Pollen's configured folder. |
| `close_on_apply` | `false` | Close the picker automatically after applying a wallpaper. |
| `notify_on_change` | `true` | Show a notification with an Undo button when the wallpaper changes. |
| `osd_on_change` | `false` | Show the wallpaper name in Pollen's on-screen popup. |
| `show_names` | `true` | Show the selected wallpaper's filename below the picker. |
| `show_buttons` | `true` | Show the top button bar (`h` toggles it too). |
| `show_shortcuts` | `true` | Show the shortcut list (`?` toggles it too). |
| `background_dim` | `35` | Background dimming behind non-fullscreen layouts (0–90%). |
| `side_opacity` | `100` | Opacity of surrounding cards (20–100%). |
| `card_size` | `100` | Card size percentage (60–125%). |
| `card_gap` | `3` | Spacing between cards in pixels (0–40). |
| `corner_radius` | `12` | Card corner rounding (0–40). |
| `slant` | `7` | Slant amount for Strip and Bias (0–20). `0` makes buttons straight too. |
| `bias_origin` | `right` | Screen edge for Bias bands (`right`, `left`, `top`, `bottom`). |
| `bias_exit` | `retreat` | Exit animation on apply in Bias (`retreat`, `cascade`, `fade`). |
| `crescents_origin` | `right` | Edge or corner for Crescents discs (`right`, `left`, `bottom-right`, `bottom-left`, `top-right`, `top-left`). |
| `crescents_exit` | `inward` | Exit animation on apply in Crescents (`inward`, `fade`). |

## Optional Dependencies

- **ImageMagick (`magick` / `convert`)** or **FFmpeg (`ffmpeg` + `ffprobe`):** generates screen-sized thumbnails (cached in `~/.cache/pollen/wallpaper-widget/thumbnails/`) and powers color/size filters and sorting.
- **`gio`:** enables moving wallpapers to the trash.

## Plugin Info

| Field | Value |
| --- | --- |
| ID | `ashur-d/wallpaper-widget` |
| Entries | Panel: `hub` · Layer: `strip` · Bar widget: `widget` · Control: `toggle` |
| Formats | PNG, JPEG, WebP, AVIF, JPEG XL, HEIC, GIF (first frame), BMP |
| Network | None (fully offline) |
| License | MIT |
