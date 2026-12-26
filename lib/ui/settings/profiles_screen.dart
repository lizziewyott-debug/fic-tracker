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
import '../../core/i18n/strings.dart';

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
        title: Text(tr('screen.settings.profiles.screen.open_value1',
            <String, String>{'value1': profile.name})),
        content: Text(
          tr('screen.settings.profiles.screen.the_library_on_screen_closes_and'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-switch-go'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.settings.profiles.screen.open_it')),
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
      tr('screen.settings.profiles.screen.make_profile'),
      tr('screen.settings.profiles.screen.profile_name'),
      tr('screen.settings.profiles.screen.for_example_my_other_account'),
    );
    if (name == null || name.trim().isEmpty || store == null || !mounted) {
      return;
    }
    try {
      await store.create(name);
      await _afterChange();
    } on Object catch (error) {
      _say(tr('screen.settings.profiles.screen.the_profile_could_not_be_made',
          <String, String>{'value1': describeProblem(error).message}));
    }
  }

  Future<void> _rename(Profile profile) async {
    final ProfileStore? store = AppScope.of(context).profileStore;
    final String? name = await _askText(
      tr('screen.settings.profiles.screen.rename_the_profile'),
      tr('screen.settings.profiles.screen.profile_name'),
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
        title: Text(tr(
            'screen.settings.profiles.screen.remove_value1_from_the_list',
            <String, String>{'value1': profile.name})),
        content: Text(
          tr('screen.settings.profiles.screen.the_profile_leaves_this_list_its'),
        ),
        actions: <Widget>[
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: Text(tr('screen.bulk.bulk.history.screen.keep_it')),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-remove-go'),
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(tr('screen.bulk.bulk.bar.remove_it')),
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
          title: Text(tr('screen.settings.profiles.screen.remove_the_pin')),
          content: Text(
            tr('screen.settings.profiles.screen.anyone_who_opens_value1_can_see',
                <String, String>{'value1': profile.name}),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('screen.settings.profiles.screen.keep_the_pin')),
            ),
            FilledButton(
              key: const ValueKey<String>('profile-pin-clear'),
              onPressed: () => Navigator.of(context).pop(true),
              child:
                  Text(tr('screen.settings.profiles.screen.remove_the_pin_15')),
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
    _say(tr('screen.settings.profiles.screen.pin_is_now_needed_for_value1',
        <String, String>{'value1': profile.name}));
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
          title: Text(tr('screen.settings.profiles.screen.pin_for_value1',
              <String, String>{'value1': name})),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  tr('screen.settings.profiles.screen.use_to_12_digits_the_pin'),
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
                  decoration: InputDecoration(
                      labelText: tr('screen.settings.profiles.screen.pin')),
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
                  decoration: InputDecoration(
                      labelText:
                          tr('screen.settings.profiles.screen.the_same_pin')),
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
              child: Text(tr('common.cancel')),
            ),
            FilledButton(
              key: const ValueKey<String>('profile-pin-save'),
              onPressed: () {
                final String a = first.text.trim();
                final String b = second.text.trim();
                if (a.length < 4) {
                  setState(() => problem = tr(
                      'screen.settings.profiles.screen.use_at_least_digits'));
                  return;
                }
                if (a != b) {
                  setState(() => problem = tr(
                      'screen.settings.profiles.screen.the_two_pins_are_not_the'));
                  return;
                }
                Navigator.of(context).pop(a);
              },
              child: Text(tr('screen.settings.profiles.screen.save_the_pin')),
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
            child: Text(tr('common.cancel')),
          ),
          FilledButton(
            key: const ValueKey<String>('profile-name-save'),
            onPressed: () => Navigator.of(context).pop(text.text),
            child: Text(tr('common.save')),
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
      appBar:
          AppBar(title: Text(tr('screen.settings.profiles.screen.profiles'))),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: <Widget>[
          Text(
            tr('screen.settings.profiles.screen.each_profile_keeps_its_own_library'),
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
                      ? tr('screen.settings.profiles.screen.value1_open_now',
                          <String, String>{'value1': profile.name})
                      : profile.name,
                ),
                subtitle: Text(<String>[
                  if (profile.isLocked)
                    tr('screen.settings.profiles.screen.pin_on')
                  else
                    tr('screen.settings.profiles.screen.no_pin'),
                  profile.id == ProfileStore.firstId
                      ? tr(
                          'screen.settings.profiles.screen.keeps_the_files_your_first_library')
                      : tr('screen.settings.profiles.screen.its_own_folder'),
                ].join(' · ')),
                trailing: hasStore
                    ? PopupMenuButton<String>(
                        key: ValueKey<String>('profile-menu-${profile.id}'),
                        tooltip: tr(
                            'screen.settings.profiles.screen.more_for_this_profile'),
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
                            PopupMenuItem<String>(
                              value: 'open',
                              child: Text(tr(
                                  'screen.settings.profiles.screen.open_this_profile')),
                            ),
                          PopupMenuItem<String>(
                            value: 'rename',
                            child: Text(tr(
                                'screen.tags.bookmark.tag.edit.screen.rename')),
                          ),
                          PopupMenuItem<String>(
                            value: 'pin',
                            child: Text(profile.isLocked
                                ? tr(
                                    'screen.settings.profiles.screen.remove_the_pin_15')
                                : tr(
                                    'screen.settings.profiles.screen.add_pin')),
                          ),
                          if (profile.id != _currentId &&
                              profile.id != ProfileStore.firstId)
                            PopupMenuItem<String>(
                              value: 'remove',
                              child: Text(tr(
                                  'screen.settings.profiles.screen.remove_from_the_list')),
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
              label: Text(tr('screen.settings.profiles.screen.make_profile')),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            tr('screen.settings.profiles.screen.on_windows_the_ao3_sign_in'),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
