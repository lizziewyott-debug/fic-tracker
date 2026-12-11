/// The letter styles the reader offers.
///
/// Only OpenDyslexic ships with the app, because an easy-read font must look the
/// same on every device. The other choices use the device's own fonts, so no
/// more download arrives with the app than needed.
library;

import 'reader_settings.dart';

class ReaderFonts {
  const ReaderFonts._();

  /// The font name Flutter uses for one of my choices.
  static String? family(ReaderFont font) {
    switch (font) {
      case ReaderFont.dyslexia:
        return 'OpenDyslexic';
      case ReaderFont.serif:
        return 'Georgia';
      case ReaderFont.sans:
        return 'Segoe UI';
      case ReaderFont.mono:
        return 'Consolas';
    }
  }

  /// A fallback for a device without the named font.
  static List<String> fallback(ReaderFont font) {
    switch (font) {
      case ReaderFont.dyslexia:
        return const <String>['Arial', 'Roboto'];
      case ReaderFont.serif:
        return const <String>['Times New Roman', 'Noto Serif', 'serif'];
      case ReaderFont.sans:
        return const <String>['Roboto', 'Arial', 'sans-serif'];
      case ReaderFont.mono:
        return const <String>['Courier New', 'monospace'];
    }
  }

  /// Extra space between letters and words, which helps with dyslexia.
  static double letterSpacing(ReaderFont font) =>
      font == ReaderFont.dyslexia ? 0.6 : 0;

  static double wordSpacing(ReaderFont font) =>
      font == ReaderFont.dyslexia ? 1.5 : 0;
}
