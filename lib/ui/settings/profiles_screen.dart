/// Profiles: more than one library on this device, each with its own sign-in,
/// settings, backups and sync files.
///
/// Switching closes the open library and opens the other one, so two profiles
/// are never open together. A profile can have a PIN, which is asked for at
/// start-up and when the profile is opened.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/profiles/profile_store.dart';

class ProfilesScreen extends StatefulWidget {
  const ProfilesScreen({super.key});

  static Future<void> open(BuildContext context) {
    return Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (BuildContext context) => const ProfilesScreen(),
    ));
  }

  @override
  State<ProfilesScreen> createState() => _ProfilesScreenState();
}

class _ProfilesScreenState extends State<ProfilesScreen> {
  List<Profile> _profiles = const <Profile>[];
  String? _currentId;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final ProfileStore? store = scope.profileStore;
    if (store == null) {
      setState(() {
        _profiles = scope.profiles;
        _currentId = scope.profile?.id;
      });
      return;
    }
    final List<Profile> all = await store.list();
    final Profile current = await store.current();
    if (!mounted) {
      return;
    }
    setState(() {
      _profiles = all;
      _currentId = current.id;
    });
  }

  Future<void> _afterChange() async {
    await AppScope.of(context).onProfilesChanged?.call();
    await _load();
  }

  Future<void> _switchTo(Profile profile) async {
    final AppScope scope = AppScope.of(context);
    final Future<void> Function(String id)? go = scope.onSwitchProfile;
    if (go == null || profile.id == _currentId) {
      return;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Open “${profile.name}”?'),
        content: const Text(
          'The library on screen closes, and the library of this profile '
          'opens. Nothing is deleted, and the other profile keeps every file '
          'it has.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-switch-go'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Open it'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    setState(() => _busy = true);
    await go(profile.id);
  }

  Future<void> _create() async {
    final ProfileStore? store = AppScope.of(context).profileStore;
    final String? name = await _askText(
      'Make a profile',
      'Profile name',
      'For example: my other account',
    );
    if (name == null || name.trim().isEmpty || store == null || !mounted) {
      return;
    }
    try {
      await store.create(name);
      await _afterChange();
    } on Object catch (error) {
      _say('The profile could not be made: $error');
    }
  }

  Future<void> _rename(Profile profile) async {
    final ProfileStore? store = AppScope.of(context).profileStore;
    final String? name = await _askText(
      'Rename the profile',
      'Profile name',
      profile.name,
    );
    if (name == null || name.trim().isEmpty || store == null || !mounted) {
      return;
    }
    await store.rename(profile.id, name);
    await _afterChange();
  }

  Future<void> _remove(Profile profile) async {
    final ProfileStore? store = AppScope.of(context).profileStore;
    if (store == null || _profiles.length < 2 || profile.id == _currentId) {
      return;
    }
    final bool? yes = await showDialog<bool>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text('Remove “${profile.name}” from the list?'),
        content: const Text(
          'The profile leaves this list. Its folder is moved aside, not '
          'deleted, so a backup or a sync file can still be read from it.',
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Keep it'),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-remove-go'),
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('Remove it'),
          ),
        ],
      ),
    );
    if (yes != true || !mounted) {
      return;
    }
    await store.remove(profile.id);
    await _afterChange();
  }

  Future<void> _setPin(Profile profile) async {
    final ProfileStore? store = AppScope.of(context).profileStore;
    if (store == null) {
      return;
    }
    if (profile.isLocked) {
      final bool? clear = await showDialog<bool>(
        context: context,
        builder: (BuildContext context) => AlertDialog(
          title: const Text('Remove the PIN?'),
          content: Text(
            'Anyone who opens ${profile.name} can see its library after that.',
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Keep the PIN'),
            ),
            FilledButton(
              key: const ValueKey<String>('profile-pin-clear'),
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Remove the PIN'),
            ),
          ],
        ),
      );
      if (clear == true) {
        await store.setPin(profile.id, null);
        await _afterChange();
      }
      return;
    }
    final String? pin = await _askPin(profile.name);
    if (pin == null) {
      return;
    }
    await store.setPin(profile.id, pin);
    await _afterChange();
    _say('A PIN is now needed for ${profile.name}.');
  }

  /// Asks for a 4 to 12 digit PIN twice.
  Future<String?> _askPin(String name) async {
    final TextEditingController first = TextEditingController();
    final TextEditingController second = TextEditingController();
    String? problem;
    final String? result = await showDialog<String>(
      context: context,
      builder: (BuildContext context) => StatefulBuilder(
        builder: (BuildContext context, StateSetter setState) => AlertDialog(
          title: Text('PIN for “$name”'),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                const Text(
                  'Use 4 to 12 digits. The PIN is not written down; the app '
                  'keeps only a scrambled copy, and it is asked for when this '
                  'profile opens.',
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const ValueKey<String>('profile-pin-new'),
                  controller: first,
                  autofocus: true,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: const InputDecoration(labelText: 'PIN'),
                ),
                const SizedBox(height: 8),
                TextField(
                  key: const ValueKey<String>('profile-pin-again'),
                  controller: second,
                  obscureText: true,
                  keyboardType: TextInputType.number,
                  inputFormatters: <TextInputFormatter>[
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(12),
                  ],
                  decoration: const InputDecoration(labelText: 'The same PIN'),
                ),
                if (problem != null) ...<Widget>[
                  const SizedBox(height: 10),
                  Text(
                    problem!,
                    key: const ValueKey<String>('profile-pin-problem'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Cancel'),
            ),
            FilledButton(
              key: const ValueKey<String>('profile-pin-save'),
              onPressed: () {
                final String a = first.text.trim();
                final String b = second.text.trim();
                if (a.length < 4) {
                  setState(() => problem = 'Use at least 4 digits.');
                  return;
                }
                if (a != b) {
                  setState(() => problem = 'The two PINs are not the same.');
                  return;
                }
                Navigator.of(context).pop(a);
              },
              child: const Text('Save the PIN'),
            ),
          ],
        ),
      ),
    );
    first.dispose();
    second.dispose();
    return result;
  }

  Future<String?> _askText(String title, String label, String start) {
    final TextEditingController text = TextEditingController(text: start);
    return showDialog<String>(
      context: context,
      builder: (BuildContext context) => AlertDialog(
        title: Text(title),
        content: TextField(
          key: const ValueKey<String>('profile-name-field'),
          controller: text,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(labelText: label),
          onSubmitted: (String value) => Navigator.of(context).pop(value),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-name-save'),
            onPressed: () => Navigator.of(context).pop(text.text),
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  void _say(String text) {
    if (!mounted) {
      return;
    }
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final bool hasStore = AppScope.of(context).profileStore != null;
    return Scaffold(
      appBar: AppBar(title: const Text('Profiles')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            'Each profile keeps its own library, settings, backups, downloads '
            'and sync files. One profile is open at a time.',
            style: theme.textTheme.bodyMedium,
          ),
          const SizedBox(height: 12),
          for (final Profile profile in _profiles)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                key: ValueKey<String>('profile-${profile.id}'),
                leading: Icon(
                  profile.id == _currentId
                      ? Icons.radio_button_checked
                      : Icons.radio_button_unchecked,
                ),
                title: Text(
                  profile.id == _currentId
                      ? '${profile.name} (open now)'
                      : profile.name,
                ),
                subtitle: Text(<String>[
                  if (profile.isLocked) 'PIN on' else 'No PIN',
                  profile.id == ProfileStore.firstId
                      ? 'Keeps the files your first library used'
                      : 'Its own folder',
                ].join(' · ')),
                trailing: hasStore
                    ? PopupMenuButton<String>(
                        key: ValueKey<String>('profile-menu-${profile.id}'),
                        tooltip: 'More for this profile',
                        onSelected: (String choice) async {
                          switch (choice) {
                            case 'open':
                              await _switchTo(profile);
                            case 'rename':
                              await _rename(profile);
                            case 'pin':
                              await _setPin(profile);
                            case 'remove':
                              await _remove(profile);
                          }
                        },
                        itemBuilder: (BuildContext context) =>
                            <PopupMenuEntry<String>>[
                          if (profile.id != _currentId)
                            const PopupMenuItem<String>(
                              value: 'open',
                              child: Text('Open this profile'),
                            ),
                          const PopupMenuItem<String>(
                            value: 'rename',
                            child: Text('Rename'),
                          ),
                          PopupMenuItem<String>(
                            value: 'pin',
                            child: Text(profile.isLocked
                                ? 'Remove the PIN'
                                : 'Add a PIN'),
                          ),
                          if (profile.id != _currentId &&
                              profile.id != ProfileStore.firstId)
                            const PopupMenuItem<String>(
                              value: 'remove',
                              child: Text('Remove from the list'),
                            ),
                        ],
                      )
                    : null,
                onTap:
                    profile.id == _currentId ? null : () => _switchTo(profile),
              ),
            ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.tonalIcon(
              key: const ValueKey<String>('profile-new'),
              onPressed: hasStore && !_busy ? _create : null,
              icon: const Icon(Icons.add, size: 18),
              label: const Text('Make a profile'),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'On Windows the AO3 sign-in is the one in the built-in browser, so '
            'it is shared by the profiles. On Android each profile keeps its '
            'own sign-in.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
