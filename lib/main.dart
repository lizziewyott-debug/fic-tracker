/// Fic Tracker: start-up.
///
/// Reads the profile list, asks for a PIN when the open profile has one, then
/// opens that profile's library, theme, language and Windows extras. Nothing is
/// sent anywhere.
library;

import 'dart:io';

import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';

import 'core/profiles/portable_mode.dart';
import 'core/profiles/profile_store.dart';
import 'startup.dart';

const String kAppVersion = '1.6.1';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final Directory support = await getApplicationSupportDirectory();
  final AppDataRoot dataRoot = resolveAppDataRoot(
    executablePath: Platform.resolvedExecutable,
    supportPath: support.path,
  );
  if (dataRoot.portable) {
    await Directory(dataRoot.path).create(recursive: true);
  }
  final ProfileStore store = ProfileStore(rootFolder: dataRoot.path);

  Profile first;
  try {
    first = await store.current();
  } on Object {
    // A profile list that cannot be read still starts the app, with the
    // library files the app already had.
    first = Profile(
      id: ProfileStore.firstId,
      name: 'Main',
      createdAt: DateTime.now(),
    );
  }

  runApp(ProfileGate(
    store: store,
    appVersion: kAppVersion,
    first: first,
    portable: dataRoot.portable,
  ));
}
