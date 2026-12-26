/// Where a portable Windows copy keeps its data.
///
/// The portable zip holds an empty `portable.txt` next to `fic_tracker.exe`.
/// When that marker is there, every profile, database, backup and download
/// stays in `FicTrackerData` in the same folder as the app. Nothing is written
/// to AppData, Program Files or the Windows registry by this copy.
library;

import 'dart:io';

import 'package:path/path.dart' as p;

/// The file that marks a folder as a portable copy.
const String kPortableMarkerName = 'portable.txt';

/// The folder that holds all data for a portable copy.
const String kPortableDataFolderName = 'FicTrackerData';

/// The data folder and whether it belongs to a portable copy.
class AppDataRoot {
  const AppDataRoot({required this.path, required this.portable});

  final String path;
  final bool portable;
}

/// True when [executablePath] sits next to the portable marker file.
bool isPortableCopy(String executablePath, {bool? isWindows}) {
  final bool windows = isWindows ?? Platform.isWindows;
  if (!windows) {
    return false;
  }
  final String folder = p.dirname(executablePath);
  return File(p.join(folder, kPortableMarkerName)).existsSync();
}

/// The folder a portable copy uses for all of its data.
String portableDataFolder(String executablePath) =>
    p.join(p.dirname(executablePath), kPortableDataFolderName);

/// Chooses the data folder for this run.
///
/// A marked Windows copy uses [portableDataFolder]. Every other copy uses
/// [supportPath], the folder it has always used.
AppDataRoot resolveAppDataRoot({
  required String executablePath,
  required String supportPath,
  bool? isWindows,
}) {
  if (isPortableCopy(executablePath, isWindows: isWindows)) {
    return AppDataRoot(
      path: portableDataFolder(executablePath),
      portable: true,
    );
  }
  return AppDataRoot(path: supportPath, portable: false);
}
