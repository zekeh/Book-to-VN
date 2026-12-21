# BookToVN

Open this folder's project.godot in Godot and press F5. On first run, choose
the home folder described under Folder locations. On startup the library imports
new EPUB and SRT files directly inside the configured books folder, including the
illustrated Japanese sample in this project. Restart the app after adding files.
Select its title, or choose Import EPUB / SRT and then select a book in the library.
The Godot Output panel logs the selected path (filename on Web) and passage count.

![Library](<screenshots/Library.png>)

![ADV mode reading an English EPUB](<screenshots/English book - epub.png>)

![Vertical NVL reading a Japanese SRT + M4B book](<screenshots/Japanese book - m4b + srt.png>)

- In ADV, tap anywhere in the dialogue to advance. Outside the dialogue
  and in horizontal NVL, the leftmost 20% goes back. In vertical NVL, the
  rightmost 20% goes back. The rest advances. Arrow keys follow reading direction.
- **Hide** or **H** shows only the background. Click, tap or press H again
  to return to the same passage. Autoplay and voice pause; music continues.
- **Chapters** opens the EPUB chapter list. Select a title to jump or Return
  to keep your place. Printed contents lists are skipped while reading;
  passage numbers still match existing saves and JSON configurations.
  At the start of a chapter the title fades in for two seconds before the
  first passage. Tap, press Space, Enter or an arrow to dismiss it early.
- ADV shows one passage by default. Enable Add to fit under Reading style to
  fit more complete passages into the bottom dialogue box without enlarging it.
  NVL's Fill page option fits complete
  passages to the available space, stopping at chapters and illustrations.
  Choose a fixed 1-6 passages per click instead under Settings.
- Passage spacing joins passages with a space or a single line break in
  horizontal NVL and ADV's Add to fit mode.
- Click or tap an illustration to fit it to the window. Click again or press
  Escape to return. Autoplay and narration pause while the image is enlarged.
- Turn on Show images on separate pages to view embedded PNG, JPEG and GIF
  illustrations individually. Press Next to continue. Back and saves
  work on image pages, and auto-copy leaves the clipboard alone on those pages.
- Enable Blur images until clicked to hide spoilers. Tap an illustration to
  reveal it without advancing, or use Next to skip it without revealing it.
- Leaving via Library keeps your place. Finish resets automatic resume to
  the beginning, including opening illustrations. Saves offers three manual slots
  per book. Tap a numbered slot to load it, or choose Read from start.
- Delete removes all matching app copies and their save data after confirmation.
  The startup scan remembers imported books, so deleted copies stay deleted.
  Use Import EPUB / SRT to restore a book manually.
- Copies and saves live in user://. EPUBs with matching book contents share
  one library entry even if archive metadata differs. There is no account or
  sync across devices.

## Settings and controls

Choose a page in the sidebar or, on a narrow screen, the category dropdown.
**Reading** covers ADV/NVL, spacing, progress and clipboard copying.
**Appearance** contains the font, colors and preview. **Display** contains
backgrounds, illustrations and desktop window size. **Folders** contains the
four media locations. **Playback** contains
autoplay, reading speed, music and separate voice and music volume sliders.
Voice volume defaults to 100%. At 0%, narration is muted but autoplay
still follows the audio timing. Toggle Voice off to use silent reading speed.

Enable **Playback → Text-to-speech** to read new passages aloud when neither
a custom voice clip nor M4B narration is available. Choose an installed voice
or leave **Automatic** selected. It looks for Japanese, Korean or Chinese
script in the opening passages, otherwise prefers English, and falls back to
the first available voice. Voice volume, Replay, Hide and Auto also apply to
speech. If the device offers no voices, reading uses the usual silent timing.

On Windows, Playback also lists **SAPI 5** voices through a local Windows
PowerShell helper. Select one explicitly; Automatic uses Godot's voice list.
Installing a Narrator voice package alone does not register a SAPI voice.
For [NaturalVoiceSAPIAdapter](https://github.com/gexgd0419/NaturalVoiceSAPIAdapter),
use the adapter matching the app's architecture (normally 64-bit), enable
local Narrator voices and restart BookToVN. Follow the adapter's
[local voice instructions](https://github.com/gexgd0419/NaturalVoiceSAPIAdapter/wiki/Narrator-natural-voice-download-links)
if the voice is not listed. For offline reading, disable online voices in
the adapter; online engines can send passage text to their provider.

In **Controls**, click a shortcut and press a single replacement key. Click
again to cancel. If another action uses that key, confirm the swap or cancel.
Changes save automatically. **Reset controls** restores only keys and taps.

| Reader action | Default keys |
| --- | --- |
| Turn left / right (reversed in vertical NVL) | Left / Right arrows |
| Next / previous regardless of direction | Space or Enter / Backspace |
| Hide interface / autoplay | H / A |
| Voice / replay | V / R |
| Chapters / saves / settings / library | C / S / O / Escape |

Clicks and taps can follow reading direction, put Back on a fixed edge,
or always advance. ADV dialogue always advances. A blurred illustration
still takes the first tap to reveal.

## Master and per-book JSON

An optional `config.json` in the configured books folder is the master config.
With the normal home setup, create `<home>/books/config.json`. It applies
automatically to every book with custom configuration enabled, including books
with no individually attached file. It is not imported or copied; edits apply
the next time a book opens. Relative media paths resolve beside `config.json`.

The master uses the same format as individual configs below. It loads first,
then each attached book config loads in order. Later nonempty fields replace
conflicts independently: omitted fields keep the master value. This applies to
book styles, individual furigana readings, and fields on each passage. For
example:

```json
{
  "text_color": "#FFF3D9",
  "textbox_color": "#18243BEF",
  "speaker_color": "#FFD076",
  "furigana": { "私": "わたし", "猫": "ねこ" }
}
```

An individual config can then change only `text_color` or `私` without
replacing the other master values. A master normally contains book-wide styles
and furigana. `lines` also work, but their ranges are checked separately
against every book's passage count. **Config > Remove** detaches only the
individual files; the master still applies.

Use the switch beside **Config** in the Library to turn a book's custom
settings on or off without removing any files. The switch controls both master
and individual JSON, defaults to on, and is remembered separately for each book.

Select **Add config** beside an EPUB or SRT in the Library. To try it,
attach `books/sample-config/sample.json` to `夕焼け郵便局` on desktop and
choose Saves > Read from start. The first five passages use the config;
line 4 includes a Japanese voice sample synthesized with Microsoft Haruka.

For `books/alice-in-wonderland.epub`, attach
`books/sample-config/alice-in-wonderland.json`. This sample covers the
title and Chapter I (passages 29-103 in this edition). Alice uses the
existing sister portrait, and the music starts at the rabbit hole on line 39.

For `gongitsune.m4b`, keep it beside `gongitsune.srt` and attach
`books/sample-config/gongitsune.json` to the **[SRT + M4B]** entry, not the
EPUB. The sample adds backgrounds, speaker labels and furigana across all
277 passages. Turn on Voice to hear the original recording.

Use a UTF-8 JSON file with a `lines` list or object. Use the **1-based passage
numbers** in the reader, not wrapped screen rows, EPUB source lines or SRT
timestamps. Use ADV without Add to fit to check the numbers. For example:

```json
{
  "lines": [
    { "line": "1-5", "background": "sunset.png", "speaker": "弟" },
    { "line": 4, "speaker": "私", "portrait": "sister.png" },
    { "line": 4, "speaker": "", "voice": "line-4.wav" }
  ]
}
```

- Ranges include both ends. Blocks apply in order. Later nonempty values
  replace just those fields. Omitted fields, `null`, empty strings and
  whitespace leave earlier values intact. Above, line 4 keeps the sunset,
  uses speaker `私` and gets both a portrait and voice clip.
- The original object form also accepts ranges, e.g.
  `{"lines":{"1-5":{"speaker":"弟"},"4":{"speaker":"私"}}}`.
  Use the list form for repeated numbers: duplicate JSON object keys can
  disappear when parsed.
- Every field is optional. Consecutive passages with identical settings
  can share a turn. A scene change starts a new group, and custom voice
  clips and illustrations keep their own turns. Unspecified fields use normal book settings.
  Repeat a music filename on adjacent lines to continue without restarting.
- Use `"font": "Kiribari.ttf"` inside a line for that passage, or at the
  top level for the entire book. A font-only config such as
  `{"font":"Kiribari.ttf"}` works without `lines`. Line fonts override the
  book font. A missing or unsupported font uses the current reader font from
  Settings without discarding other JSON overrides. Fonts can be bundled in
  `fonts/` or relative to the JSON on desktop (TTF, OTF, TTC, WOFF or WOFF2).
- `speaker` replaces the title for that line. `portrait` sits beside the
  name. `image` adds an illustration and follows blur and separate-page settings.
  `voice` replaces M4B narration only on that line and works with Replay and Auto.
- `furigana` adds furigana readings as an object of text to reading pairs.
  At the top level it applies to the entire book; inside a line or range it
  applies only there. Every occurrence of the text in the passage gets the
  reading unless it already has furigana from the book. For example,
  `{"furigana":{"王選":"おうせん","魔女":"まじょ"}}` shows おうせん above 王選
  and まじょ above 魔女 wherever they appear.
- `voice_volume` accepts an integer from 0 to 100 for M4B narration and voice
  clips. A line or range overrides the book value, then the result scales
  the user's Voice volume. For example, `{"voice_volume":80,"lines":{"4":{"voice_volume":50}}}`
  plays line 4 at half the slider level and other lines at 80% of it.
- Use PNG, JPEG, WebP or GIF for pictures and WAV, MP3 or Ogg Vorbis for
  sound. GIFs work for backgrounds, `image` illustrations and `portrait`
  sprites, and animated GIFs embedded in EPUBs play too. GIF frames are
  decoded once with ffmpeg and cached, so the first view can take a moment.
  On desktop, paths are relative to the JSON folder, e.g. `voices/001.ogg`.
  Keep these files in place. Use forward slashes and no `..` or absolute paths.
  A plain background or music filename also looks in the app's `backgrounds/`
  or `music/` folder. `res://` paths refer to bundled assets. The browser
  can only use bundled media, not local files beside an uploaded JSON file.
- The app saves copies of the JSON files, not the media. **Config > Merge**
  adds a file using the same field rules and its own folder for media.
  **Config > Replace** starts over with one file, and **Config > Remove**
  detaches all files without changing
  progress, saves, or original files. Deleting a book also detaches its config.

## Autoplay

Use Auto in the reader or Autoplay in Settings. Both control the same saved
preference, initially off. With Voice on, the reader advances after the last
audio chunk of the passage or page. Background music does not affect timing.
Otherwise, set autoplay in characters per hour. The default
18,000 gives 10 seconds for 50 new characters, not counting line breaks or
previous NVL text. Image-only pages get five seconds. Opening a menu stops
the timer, and the final page stays open until you choose Finish.

## Subtitles and narration

Open a UTF-8 `Story.srt` as a standalone book. For desktop narration, put
`Story.m4b` in the same folder with the same base name, then import the SRT
or restart the app if the files are in `books/`. The library marks paired
titles `[SRT + M4B]`. No EPUB is needed.

- Desktop playback requires `ffmpeg` on PATH and a DRM-free M4B on disk.
  The app reads the audio in place, not from inside an exported resource pack.
  Only the subtitles are copied into the library. Keep the M4B in place.
  Audio is decoded once into cached 10-minute PCM windows under
  `user://pcm_cache/`, so page turns and autoplay resume without re-decoding
  and transitions stay gapless.
- Voice starts enabled for paired books. Use Voice to switch to silent reading
  or Replay to repeat the current audio. The voice preference is saved per book.
  Both modes play from the first new cue through the
  last, including pauses. Advance manually or enable Auto.
- Web and mobile support SRT text only. Missing audio does not block reading.
- Generate with https://github.com/kanjieater/SubPlz

## Reader styles in JSON

Set these fields at the top level for the book or inside a line or range
for a local override. Each field falls back independently to the book style
and then to Settings. Menus, buttons and other books keep their own colors.

```json
{
  "font": "ZenMaruGothic-Regular.ttf",
  "font_size": 24,
  "text_color": "#FFF3D9",
  "textbox_color": "#18243BEF",
  "speaker_color": "#FFC889",
  "chapter_color": "#C0DAFF",
  "lines": [
    { "line": "10-15", "textbox_color": "#101931CC", "outline_size": 2, "outline_color": "#080F24" },
    { "line": 12, "text_color": "#B8FFF4", "font_size": 28 }
  ]
}
```

- Use `#RRGGBB` or `#RRGGBBAA` (alpha `00` transparent to `FF` opaque).
  `font_color` is another name for `text_color`. Speaker/title and chapter
  labels follow the text color unless explicitly set.
- `font_size` is 14-48 px. `outline_size` is 0-12 px; 0 disables the
  dialogue outline. Its default color is black. Style-only configs need
  no `lines` list.

## Folder locations

On desktop, first-run setup asks for a **BookToVN home folder**. The suggested
location is `Documents/BookToVN`, but you can choose another writable folder.
Setup creates:

```text
BookToVN/
├── defaults.ini
├── books/         empty
├── fonts/         empty
├── music/         empty
└── backgrounds/   the five bundled sky images
```

These four folders become the default media locations. Existing books already
imported into the app's library remain available; choosing the folder does not
copy or move them. Reading positions and application preferences remain in
Godot's per-user `user://` storage.

Open **Settings > Folders** to choose a different Books, Fonts, Music or
Backgrounds folder. Changes apply immediately and are saved for your user
account. Changing Books imports new EPUB and SRT files without removing
previously imported books or saves. Use **Reset** beside a folder to use the
path configured in the home folder's `defaults.ini` again.

Edit `[directories]` in the home folder's `defaults.ini` to change the default
locations. Relative paths are beside that INI file. For example:

```ini
[directories]
books="D:/Reading/Books"
backgrounds="media/backgrounds"
fonts="media/fonts"
music="media/music"
```

- Use forward slashes. `res://` means bundled resources and `user://` means
  app storage. Web and mobile should use bundled or app storage paths.
- `books` sets the startup scan folder and the starting folder for both
  desktop book imports and the JSON config picker. Changing it does not move
  or remove existing imports.
- Background, font and music menus read files directly in the chosen folders.
  External desktop assets do not require Godot import. Bare JSON filenames
  check the JSON's folder first, then these locations, then bundled assets.
- `[reader] font` in `defaults.ini` sets the initial reader font, interface font
  and fallback for missing glyphs. An empty or unavailable default uses Godot's
  built-in font. No particular font file is required.

## Background images

Choose Settings > Display > Background to switch between None and images in
the configured backgrounds folder. Selecting None shows a solid color; use the
Background color swatch that appears to change it. The defaults are
`background="day.png"` and `background_color="#4D4D4D"` in `defaults.ini`.
`Sunset.png` is a 1920 x 1080 render of the original.

The `day`, `day_clouds`, `gloomy`, `night` and `sunset` backgrounds use the
[Sky with Clouds Background Pixel Art](https://free-game-assets.itch.io/free-sky-with-clouds-background-pixel-art-set)
set.
Add PNG, JPEG, WebP or GIF files to the configured backgrounds folder and
restart. External desktop files do not need Godot import. GIF backgrounds animate
automatically (decoded with ffmpeg, which must be on PATH on desktop). Images fill the window without stretching,
cropping edges as needed.

## Background music

Add WAV, MP3 or Ogg Vorbis files to the configured music folder and restart.
External desktop files do not need Godot import. In Settings, choose a track under Background music and
adjust Music volume. The track loops until you select Off. On web, the browser
may require a click or tap before audio starts.

## Default settings

Edit `defaults.ini` in the project root to change the built-in starting reader
and window settings. On desktop, first-run setup copies this file to the chosen
home folder and fills in that folder's media paths. Edit that home copy to
control an installed app. The app never writes to either INI file.

Saved preferences in `user://settings.cfg` take priority. Choose Settings >
Restore defaults to reload the INI files and apply their values without changing
books or saves.

## Tests

Run the unit and integration suites with Godot 4.8 and Python 3:

```bash
python tests/run.py
```

Use `--godot /path/to/godot` (or set `GODOT`) when the engine is not found
automatically. `--graphical` runs with rendering instead of headless mode.
The launcher creates isolated temporary app data and test fixtures, so it does
not modify your library, configs, preferences, or reading positions. FFmpeg is
needed only for the animated-image checks; those checks are skipped without it.

Test cases extend `tests/test_case.gd` and use `check()` for nonfatal
expectations. Add new suites to `SUITES` in `tests/run_tests.gd`.
Unit tests cover parsers and configuration; integration tests
use the real import, library, and reader controllers. EPUB and SRT fixtures are
generated during the run rather than relying on your `books/` folder. The
`tests/` directory is excluded from exports.

## Export

Install matching Godot export templates and use the Compatibility renderer.
Export the **Windows Desktop** preset into an empty folder and distribute
`BookToVN.exe` with `BookToVN.pck`. The editable `defaults.ini` is created in
the user's chosen home folder on first run; a bundled copy remains in the PCK
as the template and fallback.

The Windows preset excludes books, screenshots, fonts, music, tests and editor plugins.
A new user starts with empty `books`, `fonts` and `music` home folders, plus the
five sky images in `backgrounds`. The editor and EXE share the current Windows
account's application data in `%APPDATA%\Godot\app_userdata\BookToVN`. This
includes imported copies, attached configs, reading positions and preferences.
It is not part of the export. To test a fresh install without affecting your
saves, run it under a separate Windows account or a portable test profile.
Never include the user-data folder in the installer.

- Desktop: select the preset for your OS. The file dialog requests a native picker.
- Web: use the Web preset and serve via localhost or HTTPS. The HTML picker
  passes bytes to Godot. Persistence depends on browser site storage; clearing
  site data also removes the library and saves.
- Android/iOS: configure the corresponding Godot SDK and signing setup. Test
  document access on target devices: native picker support varies by OS and
  Godot build. The fallback dialog can only see app-accessible paths. If a
  provider requires a platform plugin, pass its bytes to `_import_bytes`.

## Template boundaries

`scripts/epub.gd` reads the package spine and extracts plain text from UTF-8 XHTML.
`scripts/main.gd` manages imports. `scripts/background.gd`
displays the selected background.

Use DRM-free ebooks. Parsing happens in
memory on the main thread; large books may pause the app. 
Embedded PNG, JPEG, WebP and GIF images in XHTML or SVG wrappers
appear with the following passage. When several images precede a passage,
the earlier ones get their own pages, as do images at the end of the book.
EPUB styling is not rendered; ruby/furigana appears above horizontal text and beside vertical text.
Passage numbering depends on the text splitting logic.

### Gaiji (kanji embedded as images)

Some Japanese EPUBs place rare or stylized kanji as inline images inside
sentences or ruby bases. `gaiji.json` maps each image to its
character, keyed by the file name as written in the XHTML, the zip path
basename, or the image's sha256 hex:

```json
{"image_rsrc6FN.jpg": "牙", "image_rsrc6FW.jpg": "灼"}
```

An `alt` attribute on the image is used when present (8 characters or
fewer). Unmapped inline images are logged to the Godot console with their
sha256 and shown as `〓`. Standalone illustration pages are unaffected.

## License

MIT with the Commons Clause. Free to use, modify and redistribute;
selling the software itself requires permission. See `LICENSE`.
Third-party licenses for bundled components are in `licenses/`.
