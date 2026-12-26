/// Asks for a folder, and keeps it only when the app can write in it.
///
/// On Android a folder chosen with the system picker may be a place the app
/// cannot write to, so the choice is tried before it is used.
library;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/i18n/strings.dart';

/// Shows the system folder picker.
///
/// Returns the folder, or null when I cancel or the app cannot write there.
/// [refusal] is said when the folder is refused.
Future<String?> pickWritableFolder(
  BuildContext context, {
  required String title,
  required String refusal,
}) async {
  try {
    // ignore: deprecated_member_use
    final String? chosen =
        await FilePicker.getDirectoryPath(dialogTitle: title);
    if (chosen == null || !context.mounted) {
      return null;
    }
    final bool usable = await AppScope.of(context).downloads.canWriteIn(chosen);
    if (!context.mounted) {
      return null;
    }
    if (!usable) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(refusal)));
      return null;
    }
    return chosen;
  } on Object catch (error) {
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.downloads.folder.picker.the_folder_could_not_be_chosen',
                <String, String>{'value1': describeProblem(error).message}))),
      );
    }
    return null;
  }
}
