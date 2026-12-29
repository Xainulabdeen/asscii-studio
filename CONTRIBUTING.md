# Contributing to ASCII Studio

Thanks for helping. Bug reports, ideas, code and documentation are all welcome.

The long-term goal is a complete AI video generator that uses as few tokens as possible and has all
the AI skills it needs, built by everyone who joins in. None of the generation is built yet, so ideas,
designs and experiments for it are especially welcome.

For anything large, open an issue first and describe the plan, so nobody builds the same thing twice.

## Set up (Windows)

1. Install [Flutter](https://docs.flutter.dev/get-started/install) 3.50.4 or newer (stable), and
   Visual Studio or its Build Tools with the "Desktop development with C++" workload.
2. Turn on Developer Mode (Settings > System > For developers).
3. Fork the repository, clone your fork, then in its folder:

       powershell -ExecutionPolicy Bypass -File tool\get-binaries.ps1
       flutter pub get
       flutter run -d windows

The script downloads about 250 MB (FFmpeg, ONNX Runtime and the depth model) into `third_party/`.
These are not kept in git. The [README](README.md) says how to fetch them by hand.

## Before you open a pull request

    flutter analyze --no-fatal-infos
    flutter test -j 1

The analyser should report no errors or warnings, and every test should pass. Run the tests one file
at a time (`-j 1`): the playback checks measure real time.

## Pull requests

- Work on a branch, keep one change per pull request, and say what it does and why.
- Add or update a test for the behaviour you change.
- For a change to how something looks, attach before and after pictures of footage you may share.
- Do not commit downloaded programs or models, videos or pictures you have no right to share, or
  keys and passwords.
- Give styles and add-ons names of their own, with no other company's names, logos, characters or
  art.
- Your contribution is released under the [MIT License](LICENSE).

## Where things are

The README's "Layout" section lists the folders.

### Adding a style

1. `lib/project/project.dart`: add it to `VideoStyle`, or mark an existing one ready. Give `Project`
   its settings: the field, `look`, `copyWith`, `toJson` and `fromJson`.
2. `lib/engine/`: write its `LookSettings` and `Painter` (see `look.dart`; `retro.dart` is a full
   example). Keep it pure Dart, because it runs on the export threads.
3. `lib/ui/style_panel.dart`: add its controls.
4. `lib/project/composer.dart`: decide how text and add-ons look in it.
5. `lib/studio_controller.dart`: add its update method and its preview in the style picker.
6. `test/styles_test.dart`: check that the export matches the preview and that every control changes
   the picture.

## Good places to help

- The first steps towards AI video generation: open an issue with a design that says which model or
  service it uses, what it costs in tokens and what leaves the computer.
- The Toy Blocks and Paper Clay styles, which are listed but not built.
- Video on macOS and Linux. Only the Windows desktop app has been built and tried.
- Video export on the web. `lib/media/web_encoders.dart` is there but not connected to the editor.
- Running the depth model on the graphics card.

## Be kind

Be respectful and patient. Argue about the code, not the person. Abusive comments and contributions
will be removed.
