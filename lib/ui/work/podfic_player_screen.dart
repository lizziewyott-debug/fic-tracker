/// Plays the audio file I chose for a fic.
///
/// Fic Tracker never downloads a podfic. I pick a file that is already on this
/// device, and the app plays it, remembers my place and my speed, and can stop
/// after a set time.
library;

import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../app.dart';
import '../../core/podfic/podfic_store.dart';
import '../../core/i18n/strings.dart';

class PodficPlayerScreen extends StatefulWidget {
  const PodficPlayerScreen({
    super.key,
    required this.workId,
    required this.workTitle,
  });

  final int workId;
  final String workTitle;

  static Future<void> open(
    BuildContext context, {
    required int workId,
    required String workTitle,
  }) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (BuildContext _) => PodficPlayerScreen(
          workId: workId,
          workTitle: workTitle,
        ),
      ));

  @override
  State<PodficPlayerScreen> createState() => _PodficPlayerScreenState();
}

class _PodficPlayerScreenState extends State<PodficPlayerScreen> {
  final AudioPlayer _player = AudioPlayer();
  final List<StreamSubscription<Object?>> _subscriptions =
      <StreamSubscription<Object?>>[];

  PodficStore? _store;
  PodficTrack? _track;
  bool _loading = true;
  String? _problem;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  double _speed = 1.0;
  bool _playing = false;

  /// Minutes left on the sleep timer, or null when it is off.
  int? _sleepMinutes;
  Timer? _sleepTimer;
  Timer? _saveTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final AppScope scope = AppScope.of(context);
    final PodficStore store = PodficStore.fromAppDatabase(scope.database);
    _store = store;
    final PodficTrack? track = await store.of(widget.workId);
    if (!mounted) {
      return;
    }
    if (track == null) {
      setState(() {
        _loading = false;
        _problem =
            tr('screen.work.podfic.player.screen.no_audio_file_is_chosen_for');
      });
      return;
    }
    _speed = track.speed;
    _position = Duration(milliseconds: track.positionMs);
    if (!File(track.filePath).existsSync()) {
      setState(() {
        _track = track;
        _loading = false;
        _problem =
            tr('screen.work.podfic.player.screen.this_audio_file_is_not_on');
      });
      return;
    }

    _subscriptions.add(_player.onPositionChanged.listen((Duration value) {
      if (mounted) {
        setState(() => _position = value);
      }
    }));
    _subscriptions.add(_player.onDurationChanged.listen((Duration value) {
      if (mounted) {
        setState(() => _duration = value);
      }
    }));
    _subscriptions.add(_player.onPlayerStateChanged.listen((PlayerState state) {
      if (mounted) {
        setState(() => _playing = state == PlayerState.playing);
      }
    }));
    _subscriptions.add(_player.onPlayerComplete.listen((_) async {
      if (!mounted) {
        return;
      }
      setState(() {
        _playing = false;
        _position = Duration.zero;
      });
      await _savePosition(Duration.zero);
    }));

    try {
      await _player.setSourceDeviceFile(track.filePath);
      await _player.setPlaybackRate(_speed);
      if (track.positionMs > 0) {
        await _player.seek(_position);
      }
    } on Object catch (error) {
      if (mounted) {
        setState(() => _problem = tr(
            'screen.work.podfic.player.screen.this_file_could_not_be_played',
            <String, String>{'value1': describeProblem(error).message}));
      }
    }
    if (!mounted) {
      return;
    }
    setState(() {
      _track = track;
      _loading = false;
    });
    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (_position.inMilliseconds > 0) {
        _savePosition(_position);
      }
    });
  }

  Future<void> _savePosition(Duration at) async {
    final PodficStore? store = _store;
    if (store == null) {
      return;
    }
    await store.savePosition(widget.workId, at.inMilliseconds);
  }

  Future<void> _toggle() async {
    if (_playing) {
      await _player.pause();
      await _savePosition(_position);
    } else {
      await _player.resume();
    }
  }

  Future<void> _seekTo(Duration at) async {
    final Duration safe = at < Duration.zero
        ? Duration.zero
        : (_duration > Duration.zero && at > _duration ? _duration : at);
    setState(() => _position = safe);
    await _player.seek(safe);
  }

  Future<void> _setSpeed(double speed) async {
    setState(() => _speed = speed);
    await _player.setPlaybackRate(speed);
    await _store?.saveSpeed(widget.workId, speed);
  }

  void _setSleep(int? minutes) {
    _sleepTimer?.cancel();
    _sleepTimer = null;
    setState(() => _sleepMinutes = minutes);
    if (minutes == null) {
      return;
    }
    _sleepTimer = Timer(Duration(minutes: minutes), () async {
      await _player.pause();
      await _savePosition(_position);
      if (!mounted) {
        return;
      }
      setState(() {
        _sleepMinutes = null;
        _playing = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(tr(
                'screen.work.podfic.player.screen.the_sleep_timer_stopped_the_podfic'))),
      );
    });
  }

  @override
  void dispose() {
    _sleepTimer?.cancel();
    _saveTimer?.cancel();
    final int at = _position.inMilliseconds;
    if (at > 0) {
      _store?.savePosition(widget.workId, at);
    }
    for (final StreamSubscription<Object?> sub in _subscriptions) {
      sub.cancel();
    }
    _player.dispose();
    super.dispose();
  }

  static String _clock(Duration value) {
    final int hours = value.inHours;
    final int minutes = value.inMinutes.remainder(60);
    final int seconds = value.inSeconds.remainder(60);
    String two(int part) => part.toString().padLeft(2, '0');
    return hours > 0
        ? '$hours:${two(minutes)}:${two(seconds)}'
        : '$minutes:${two(seconds)}';
  }

  @override
  Widget build(BuildContext context) {
    final ThemeData theme = Theme.of(context);
    final PodficTrack? track = _track;
    return Scaffold(
      appBar:
          AppBar(title: Text(tr('screen.work.podfic.player.screen.podfic'))),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
              children: <Widget>[
                Text(widget.workTitle, style: theme.textTheme.titleLarge),
                const SizedBox(height: 4),
                Text(
                  track?.title?.trim().isNotEmpty == true
                      ? track!.title!
                      : (track?.fileName ??
                          tr('screen.work.podfic.player.screen.no_file')),
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 4),
                Text(
                  tr('screen.work.podfic.player.screen.this_file_is_on_this_device'),
                  style: theme.textTheme.bodySmall,
                ),
                if (_problem != null) ...<Widget>[
                  const SizedBox(height: 20),
                  Text(_problem!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ] else ...<Widget>[
                  const SizedBox(height: 24),
                  Center(
                    child: IconButton.filled(
                      key: const ValueKey<String>('podfic-play'),
                      iconSize: 48,
                      onPressed: _toggle,
                      tooltip: _playing
                          ? tr('screen.reading.reading.plan.screen.pause')
                          : tr('screen.work.podfic.player.screen.play'),
                      icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Slider(
                    key: const ValueKey<String>('podfic-position'),
                    value: _duration.inMilliseconds <= 0
                        ? 0
                        : _position.inMilliseconds
                            .clamp(0, _duration.inMilliseconds)
                            .toDouble(),
                    max: _duration.inMilliseconds <= 0
                        ? 1
                        : _duration.inMilliseconds.toDouble(),
                    onChanged: _duration.inMilliseconds <= 0
                        ? null
                        : (double value) => _seekTo(
                              Duration(milliseconds: value.round()),
                            ),
                  ),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: <Widget>[
                      Text(_clock(_position), style: theme.textTheme.bodySmall),
                      Text(_clock(_duration), style: theme.textTheme.bodySmall),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(tr('screen.work.podfic.player.screen.speed'),
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      for (final double speed in const <double>[
                        0.75,
                        1.0,
                        1.25,
                        1.5,
                        1.75,
                        2.0,
                      ])
                        ChoiceChip(
                          label: Text(
                            speed == 1.0
                                ? tr('screen.work.podfic.player.screen.normal')
                                : '${speed.toStringAsFixed(2)}×'
                                    .replaceAll('0×', '×'),
                          ),
                          selected: _speed == speed,
                          onSelected: (_) => _setSpeed(speed),
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(tr('screen.work.podfic.player.screen.sleep_timer'),
                      style: theme.textTheme.titleSmall),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: <Widget>[
                      ChoiceChip(
                        label: Text(tr('screen.work.podfic.player.screen.off')),
                        selected: _sleepMinutes == null,
                        onSelected: (_) => _setSleep(null),
                      ),
                      for (final int minutes in const <int>[15, 30, 60])
                        ChoiceChip(
                          label: Text(tr(
                              'screen.work.podfic.player.screen.value1_min',
                              <String, String>{'value1': '$minutes'})),
                          selected: _sleepMinutes == minutes,
                          onSelected: (_) => _setSleep(minutes),
                        ),
                    ],
                  ),
                  if (_sleepMinutes != null) ...<Widget>[
                    const SizedBox(height: 8),
                    Text(
                      tr('screen.work.podfic.player.screen.the_podfic_pauses_in_value1_minutes',
                          <String, String>{'value1': '$_sleepMinutes'}),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 24),
                  Text(
                    tr('screen.work.podfic.player.screen.your_place_is_saved_about_every'),
                    style: theme.textTheme.bodySmall,
                  ),
                ],
              ],
            ),
    );
  }
}
