# Oriel

A full-screen wallpaper picker with six layouts, live video & Wallpaper Engine support, and an interactive bar widget for **Pollen**.

![Oriel](oriel/thumbnail.webp)

## Install (auto-updates)

1. Open **Settings → Plugins → Sources & Updates → Add source**.
2. Pick **Git repository**, give it a name (e.g. `oriel`, no spaces), and paste:
   ```
   https://github.com/Ashur-D/oriel
   ```
3. Search for **Oriel** in **Settings → Plugins** and click **Install and enable**.

Pollen checks for updates automatically, or click **Refresh → Update** anytime.

### Keybind

Bind the picker to a key in your Umbriel config (`umbriel.toml`):

```toml
'Mod+Shift+W' = 'spawn pollen-msg panel-toggle ashur-d/oriel:hub'
```

Or run it directly from a terminal:

```sh
pollen-msg panel-toggle ashur-d/oriel:hub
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
| `Space` / `p` | Full-screen preview |
| `r` | Apply a random wallpaper |
| `v` / `Shift+V` | Next / previous layout |
| `/` | Search by filename (`Delete` exits search) |
| `s` / `Shift+S` | Next / previous sort order (Name, Newest, Last used, Largest, Colorful, Color, Shuffle) |
| `d` / `Shift+D` | Next / previous subfolder |
| `f` | Filter by color, aspect ratio, or resolution (1080p+, 1440p+, 4K+) |
| `t` | Theme per wallpaper (saved in Pollen's wallpaper favorites) |
| `i` | Flip card for details (resolution, size, colors, reveal, copy, trash) |
| `m` / `Shift+M` | Next / previous target monitor (multi-monitor setups) |
| `u` | Undo last wallpaper change (up to 10 steps) |
| `h` / `?` | Hide/show top buttons / shortcut bar |
| `Tab` / `Shift+Tab` | Navigate buttons with keyboard |
| `Delete` | Move wallpaper to trash (asks to confirm) |
| `Esc` | Close |

## Bar Widget & Control Center

- **Bar widget (`widget`):** left-click toggles the picker, right-click picks a random wallpaper, scroll wheel cycles next/previous.
- **Control Center (`toggle`):** adds a quick toggle button to open/close the picker.

## Live Wallpapers & Wallpaper Engine

Oriel plays live wallpapers automatically in the background (with a crisp static poster behind them so Pollen's themes, undo, and lock screen keep working):

- **Video wallpapers** (`.mp4`, `.webm`, `.mkv`, `.mov` in your wallpaper folder, plus Steam Wallpaper Engine video items) play via **`mpvpaper`** (muted, paused automatically behind fullscreen windows).
- **Wallpaper Engine scenes** play via **`linux-wallpaperengine`** with configurable FPS cap, audio/volume, scaling, mouse input, and parallax. Crisp 1080p thumbnails and posters are captured headlessly in the background and cached in `~/.cache/pollen/oriel/scenes/`.

## Settings

Configure in **Settings → Plugins → Oriel** (fine-tuning options are tucked under **Show advanced**):

| Setting | Default | Description |
| --- | --- | --- |
| `wallpaper_dir` | *(empty)* | Custom wallpaper folder. Leave empty to use Pollen's configured folder. |
| `close_on_apply` | `false` | Close the picker automatically after applying a wallpaper. |
| `notify_on_change` | `true` | Show a notification with an Undo button when the wallpaper changes. |
| `osd_on_change` | `false` | Show the wallpaper name in Pollen's on-screen popup *(advanced)*. |
| `show_wallpaper_engine` | `true` | Include videos and scenes from your Steam Wallpaper Engine workshop folder. |
| `we_fps` | `60` | Frame-rate cap for Wallpaper Engine scenes (`0` Match Display, `30`, `60`, `120`). |
| `we_mute` | `true` | Mute audio from Wallpaper Engine scenes. |
| `we_volume` | `50` | Master volume for Wallpaper Engine scenes when unmuted (0–100). |
| `we_scaling` | `default` | Scene scaling (`default`, `fill`, `fit`, `stretch`) *(advanced)*. |
| `we_disable_mouse` | `false` | Ignore pointer movement in Wallpaper Engine scenes *(advanced)*. |
| `we_disable_parallax` | `false` | Turn off camera parallax in Wallpaper Engine scenes *(advanced)*. |
| `show_names` | `true` | Show the selected wallpaper's filename below the picker *(advanced)*. |
| `show_buttons` | `true` | Show the top button bar (`h` toggles it too) *(advanced)*. |
| `show_shortcuts` | `true` | Show the shortcut list (`?` toggles it too) *(advanced)*. |
| `card_size` | `100` | Card size percentage (60–125%). |
| `background_dim` | `35` | Background dimming behind non-fullscreen layouts (0–90%). |
| `side_opacity` | `100` | Opacity of surrounding cards (20–100%) *(advanced)*. |
| `card_gap` | `3` | Spacing between cards in pixels (0–40) *(advanced)*. |
| `corner_radius` | `12` | Card corner rounding (0–40) *(advanced)*. |
| `slant` | `7` | Slant amount for Strip and Bias (0–20). `0` makes buttons straight too *(advanced)*. |
| `bias_origin` | `right` | Screen edge for Bias bands (`right`, `left`, `top`, `bottom`). |
| `bias_exit` | `retreat` | Exit animation on apply in Bias (`retreat`, `cascade`, `fade`) *(advanced)*. |
| `crescents_origin` | `right` | Edge or corner for Crescents discs (`right`, `left`, `bottom-right`, `bottom-left`, `top-right`, `top-left`). |
| `crescents_exit` | `inward` | Exit animation on apply in Crescents (`inward`, `fade`) *(advanced)*. |

## Optional Dependencies

- **ImageMagick (`magick` / `convert`)** or **FFmpeg (`ffmpeg` + `ffprobe`):** generates screen-sized thumbnails (cached in `~/.cache/pollen/oriel/thumbnails/`) and powers color/size filters, sorting, and video thumbnails.
- **`mpvpaper`:** plays `.mp4`/`.webm`/`.mkv`/`.mov` and Wallpaper Engine video wallpapers.
- **`linux-wallpaperengine`:** plays interactive Wallpaper Engine scenes and captures 1080p scene thumbnails.
- **`gio`:** enables moving wallpapers to the trash.

## Plugin Info

| Field | Value |
| --- | --- |
| ID | `ashur-d/oriel` |
| Entries | Panel: `hub` · Layer: `strip` · Bar widget: `widget` · Control: `toggle` · Service: `live` |
| Formats | PNG, JPEG, WebP, AVIF, JPEG XL, HEIC, GIF, BMP · Video: MP4, WebM, MKV, MOV · Steam Wallpaper Engine |
| Network | None (fully offline) |
| License | MIT |
