# Third-party notices

Fic Tracker uses the packages below. Each package keeps its own licence. The
licence text of each package is on its pub.dev page and in its own repository.

## Dart and Flutter packages (direct dependencies)

| Package | Licence |
| --- | --- |
| flutter, flutter_test (Flutter SDK) | BSD-3-Clause |
| sqflite | BSD-2-Clause |
| sqflite_common_ffi | BSD-2-Clause |
| path | BSD-3-Clause |
| path_provider | BSD-3-Clause |
| archive | MIT |
| crypto | BSD-3-Clause |
| intl | BSD-3-Clause |
| file_picker | MIT |
| html | MIT |
| http | BSD-3-Clause |
| flutter_secure_storage | BSD-3-Clause |
| webview_flutter | BSD-3-Clause |
| webview_windows | BSD-3-Clause |
| connectivity_plus | BSD-3-Clause |
| window_manager | MIT |
| tray_manager | MIT |
| hotkey_manager | MIT |
| audioplayers | MIT |
| cryptography | Apache-2.0 |
| flutter_lints (development only) | BSD-3-Clause |

Each package brings its own smaller dependencies. Their licences travel with
the package source.

## SQLite

`sqflite` and `sqflite_common_ffi` use SQLite through the `sqlite3` package.
SQLite is in the public domain.

## Dictionary data

`assets/dictionary/en.json` is built from **Open English WordNet 2025**
(https://en-word.net), which is licensed under the Creative Commons Attribution
4.0 International licence (CC BY 4.0). The app shows this credit in the Look up
sheet. The build script is `tool/build_dictionary.py`, and the credit also sits
next to the data in `assets/dictionary/CREDIT.txt`.

## Fonts

**OpenDyslexic** (`assets/fonts/OpenDyslexic-Regular.otf`) is licensed under the
SIL Open Font License, version 1.1. The licence text is in
`assets/fonts/OpenDyslexic-OFL.txt`.

## Flutter engine and build tools

The Flutter engine, the Dart runtime and the Material icons are licensed under
BSD-3-Clause. Inno Setup, used to make the Windows installer, is licensed under
its own Inno Setup licence, which allows free use, including in commercial
products.

## Microsoft WebView2

On Windows, `webview_windows` uses the Microsoft Edge WebView2 runtime. It is
installed with recent Windows updates and is used under Microsoft's own terms.
It is not shipped inside Fic Tracker.

## Additions

When you add a package, a font or an image, add a line here with its licence.
Do not copy code into this project unless its licence allows it.
