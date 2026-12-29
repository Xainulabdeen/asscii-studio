# ASCII Studio

A small video editor that redraws footage in a style: ASCII art, a comic book look, a retro console
game look or a cyberpunk neon look. All processing happens on the device.

Open source under the [MIT License](LICENSE). Contributions are welcome: start with
[CONTRIBUTING.md](CONTRIBUTING.md).

The desktop app is the main target: it styles frames on every spare CPU thread and encodes on the
graphics card when it can.

## Where this is going

The aim is to build this, with everyone's contributions, into a complete AI video generator that uses
as few tokens as possible and has all the AI skills it needs. That is not built yet: today ASCII
Studio edits and restyles your own footage and pictures. If you want to help get there, open an
issue with your idea.

## Styles

Adding the first video or picture asks which style the edit is for. Text and add-ons are drawn in
that style, and it can be changed at any time from the Style tab.

- **ASCII:** the footage typed out in characters.
- **Comic Pop:** each tone of the footage traced into flat, straight-edged shapes of colour, with
  shadows turning violet or blue and lights warm; halftone dots and hatching, ink lines, colour
  printed out of register and the odd glitch. "On twos", 12 held pictures a second as in hand
  animation, is a switch, off unless turned on. Around what
  stands in front: rim light in two colours, paper cut-outs and wedges, and loose pen strokes, over a
  simpler background. Five colour sets. The look around the subject needs depth; see Depth below.
- **Retro Console:** low resolution, plain surfaces shaded in low-polygon facets, a warm matte colour grade and
  a little glow, with optional dithering and scan lines. Five looks. It restyles the footage's pixels;
  it does not turn people into 3D game characters, which would take an AI model.
- **Cyberpunk:** flat neon colour, ink lines that turn to light in the dark, rim light and glow, red
  and blue split apart, glitches, slanted shards in negative and short inversion flashes. Deep shadows
  are held to black and the brightest lights to white. Five colour
  designs, optional motion trails and a negative switch. Flashes come at most once a second.
  Near and far are painted differently; see Depth below.
- **Toy Blocks, Paper Clay:** listed as coming soon; not built.

## Smooth video

New edits are made at 60 frames a second (12, 24 and 30 are under Style). Footage usually has 24 or
30, so the app makes the pictures in between itself: it works out how each patch of the picture
moved and draws it part of the way there. Slow motion is filled in the same way. Very fast movement,
and things appearing from behind other things, can smear for a frame. What the styles draw, such as
glitches and cut-outs, keeps the same pace at every frame rate. This is done in the desktop app.

Playback draws several frames ahead on their own threads.

## Depth

The Comic Pop and Cyberpunk styles read how near everything in the picture is, on this computer,
to tell the main objects from the background:

- **Comic Pop:** what stands in front keeps its detail and colour and gets the rim light. The
  background is traced into bigger, simpler shapes in the colour set's background colours, and the
  cut-outs, wedges and light beams stay behind the subject.
- **Cyberpunk:** near things keep their colour, detail and ink; far things turn darker, cooler and
  softer. A rim of light separates whatever stands in front, and shards and flashes pass behind it.
- **2.5D motion:** in photos, near things sway against far ones. Videos are left as filmed.
- **Show depth map** (Cyberpunk): white is near, black is far, to see what the model made of a
  picture.

The reading comes from Depth Anything V2 Small, a ready-made open model (Apache 2.0), run by
Microsoft's ONNX Runtime with its usage reporting switched off. It is an estimate: water, glass,
mirrors and very thin things can come out wrong. Uploaded add-ons are always treated as in front.

It costs time. On an 8-core laptop without a graphics card for this, one picture takes about 0.2 s,
and an export reads three at once. Only the footage's own pictures are read, not the ones made in
between. In a test build, 2 s of 720p at 60 fps in the Comic Pop style took 15 s with depth and
6 s without. Playback does not wait for depth, so during fast movement the layers can trail by a few
frames.
Needs the Windows app.

## The editor

- **Media:** add several videos and pictures, or a blank card. They join into one video.
- **Timeline:** drag clips to reorder, drag their edges to trim, split at the playhead, undo/redo.
- **Edit:** slow motion and speed up, zoom in/out/punch, fade in/out, fit or fill, clip volume.
- **Style:** the look's own settings, then shape (16:9, 9:16, 1:1, 4:5), size, frame rate, and the
  length limit (up to 15 s, or any length).
- **Add-ons:** upload your own short GIF, MP4, MOV or WebM clips. The app keeps a copy of each in
  `%APPDATA%\ASCII Studio\addons`, so they are there next time. Transparency is kept; a black,
  green or white backdrop is detected and removed, and the choice can be changed. The first 10
  seconds are used, looping if the add-on is shown for longer. The built-in ASCII drawings are
  under "Built-in drawings".
- **Text:** plain, outline, big ASCII, dots, boxed, terminal and label, each with a movement.
- **Audio:** one music track with trim, start time, volume, fade and mute; mute the clips' sound. A
  video can be picked as music, for its sound.
- **Split sound off** moves a clip's whole soundtrack to the music track, where it can be trimmed,
  moved and muted apart from the picture. **Save sound as file** writes it as MP3, M4A or WAV. Music
  is not separated from voices within a soundtrack.
- **Undo** and **Redo** sit in the top bar.
- A card confirms each export, with buttons to play it or show it in its folder.
- **Export** renders to a temporary file and then asks where to put it. **Save** keeps the edit as
  an `.asciiproj` file, which points at the media rather than containing it.

## Run

    powershell -ExecutionPolicy Bypass -File tool\get-binaries.ps1   # once: FFmpeg and the depth model
    flutter pub get
    flutter run -d windows              # debug
    flutter build windows --release     # build/windows/x64/runner/Release/ascii_studio.exe

Windows needs the Visual Studio "Desktop development with C++" tools and Developer Mode.

### Setup file

To give the app to someone else, build a release, then run Inno Setup 6 (<https://jrsoftware.org/isdl.php>):

    ISCC.exe windows\packaging\installer.iss

That makes `dist/ASCII-Studio-Setup-1.0.0.exe`. It installs for the current user, without an
administrator password, on 64-bit Windows 10 or 11, and carries FFmpeg, the depth model and the
Visual C++ runtime with it. It is not code-signed, so Windows SmartScreen warns when it is first run.
For a new version, raise the number in `pubspec.yaml` and in `installer.iss`.

### FFmpeg

`tool/get-binaries.ps1` fetches this and the depth model below. To do it by hand:

Video on desktop uses the FFmpeg command-line tools in `third_party/ffmpeg/` (`ffmpeg.exe`,
`ffprobe.exe` and their DLLs). They are not committed. Use an **LGPL shared** build, for example
`ffmpeg-n9.1-latest-win64-lgpl-shared-9.1.zip` from <https://github.com/BtbN/FFmpeg-Builds/releases>,
and copy the contents of its `bin` folder plus its licence. The Windows build copies the folder
beside the app.

### Depth model

Depth uses two more files that are not committed. Without them the app runs, with depth unavailable.

- `third_party/onnxruntime/`: `onnxruntime.dll`, `LICENSE` and `ThirdPartyNotices.txt` from
  `onnxruntime-win-x64-1.28.0.zip` at <https://github.com/microsoft/onnxruntime/releases>.
- `third_party/depth/`: `depth_anything_v2_small.onnx` from
  <https://huggingface.co/onnx-community/depth-anything-v2-small> (`onnx/model.onnx`), with
  `MODEL.txt` saying where it came from.

The Windows build copies them into `depth/` beside the app.

## Other targets

    flutter run -d chrome     # web: pictures, built-in add-ons and text only, exported as PNG
    flutter run -d android    # the same
    flutter run -d ios        # the same; needs a Mac

Video, music, uploaded add-ons and project files need the desktop app. The earlier browser video encoder
(`lib/media/web_encoders.dart`, `mp4_muxer.dart`) is kept but not connected to the editor.

## Shortcuts

Space play/pause, S split, Delete remove, Ctrl+D duplicate, Ctrl+Z / Ctrl+Y undo and redo,
arrows step a frame (Shift: a second), Ctrl+I add media, Ctrl+O open project, Ctrl+S save,
Ctrl+E export, Esc cancel. Passing a file to the app ("Open with") opens it.

## Test

    flutter test -j 1         # includes a real 1080p render on desktop

Run the files one at a time (`-j 1`): the playback checks measure real time and fail while an export
is running beside them.

## Layout

- `lib/project/`: the edit (`project.dart`), add-on drawings, text and overlay building, and the
  frame walk shared by playback and export
- `lib/engine/`: the ASCII, comic, retro and neon filters and compositing (pure Dart, shared by every platform)
- `lib/media/`: FFmpeg decode, sound mixing and encode (`media_native.dart`), worker isolates,
  the add-on library, browser stand-ins (`*_web.dart`)
- `lib/ui/`: timeline, preview, tool panels, micro-animations and design tokens
- `lib/studio_controller.dart`: editor state and actions

## Licensing

The code in this repository is under the [MIT License](LICENSE). The components it uses keep their
own licences.

FFmpeg is LGPL: ship its licence with the app and keep it as separate, replaceable files. H.264 and
AAC carry patent terms that matter if you sell the app.

ONNX Runtime is MIT and the Small depth model is Apache 2.0; ship their notices with the app. The
larger Depth Anything V2 models are for non-commercial use only, so do not swap them in.
