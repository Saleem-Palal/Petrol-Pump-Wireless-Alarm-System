import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:path_provider/path_provider.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// The horn's sound, the phone's sound, and files to listen to in the app.
class AudioSection extends StatefulWidget {
  const AudioSection({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers which sound is playing.
  @override
  State<AudioSection> createState() => _AudioSectionState();
}

class _AudioSectionState extends State<AudioSection> {
  static const String _phoneSiren = 'siren.wav';

  AudioPlayer? _player;
  String? _playing;
  double? _draggedVolume;

  /// Stops the preview when the screen closes.
  @override
  void dispose() {
    _player?.dispose();
    super.dispose();
  }

  /// Plays a sound on this phone, or stops it if it is already playing.
  Future<void> _playOrStop(String sound) async {
    final AudioPlayer player = _player ??= AudioPlayer()
      ..onPlayerComplete.listen((_) {
        if (mounted) {
          setState(() => _playing = null);
        }
      });
    await player.stop();
    if (_playing == sound) {
      setState(() => _playing = null);
      return;
    }
    if (!mounted) {
      return;
    }
    final bool ok = await tryAction(
      context,
      () => player.play(
        sound == _phoneSiren ? AssetSource(sound) : DeviceFileSource(sound),
      ),
    );
    if (mounted) {
      setState(() => _playing = ok ? sound : null);
    }
  }

  /// Lets the person pick a sound file to try on this phone.
  Future<void> _addAudio() async {
    await tryAction(context, () async {
      final FilePickerResult? picked = await FilePicker.platform.pickFiles(
        type: FileType.audio,
      );
      final String? path = picked?.files.single.path;
      if (path == null) {
        return;
      }
      // Keep our own copy, because the picked file can disappear.
      final Directory folder = Directory(
        '${(await getApplicationDocumentsDirectory()).path}/audio',
      );
      await folder.create(recursive: true);
      final String saved = '${folder.path}/${_name(path)}';
      await File(path).copy(saved);
      widget.controller.settings.audioPaths = <String>{
        ...widget.controller.settings.audioPaths,
        saved,
      }.toList();
    });
    if (mounted) {
      setState(() {});
    }
  }

  /// Removes an added sound from the list and from the phone.
  Future<void> _remove(String path) async {
    if (_playing == path) {
      await _playOrStop(path);
    }
    widget.controller.settings.audioPaths = <String>[
      for (final String other in widget.controller.settings.audioPaths)
        if (other != path) other,
    ];
    final File file = File(path);
    if (file.existsSync()) {
      await file.delete();
    }
    if (mounted) {
      setState(() {});
    }
  }

  /// Shows only the file name, without its folders.
  static String _name(String path) => path.split(RegExp(r'[/\\]')).last;

  /// Draws the sound list and the horn volume.
  @override
  Widget build(BuildContext context) {
    final StationController controller = widget.controller;
    // The horns never go below 10, so a real alarm cannot be silent.
    final double volume = (_draggedVolume ?? controller.station.volume)
        .clamp(10, 30)
        .toDouble();
    return SettingsCard(
      title: 'Alarm Audio Files',
      action: FilledButton(
        onPressed: _addAudio,
        style: FilledButton.styleFrom(minimumSize: const Size(0, 36)),
        child: const Text('+ Add Audio'),
      ),
      children: <Widget>[
        _row(
          name: '0001.mp3',
          note: 'Horn sound. On the SD card in each speaker.',
          active: true,
          button: TextButton(
            onPressed: controller.alarmOn
                ? null
                : () => tryAction(
                    context,
                    controller.testHorns,
                    done: 'Horn test: 10 seconds.',
                  ),
            child: const Text('Test horns'),
          ),
        ),
        _row(
          name: 'Phone siren',
          note: 'What this phone plays when there is an alarm.',
          active: true,
          button: _playButton(_phoneSiren),
        ),
        for (final String path in controller.settings.audioPaths)
          _row(
            name: _name(path),
            note: 'App preview only. The horns cannot play it.',
            button: Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                _playButton(path),
                IconButton(
                  tooltip: 'Remove',
                  onPressed: () => _remove(path),
                  icon: const Icon(Icons.close, size: 18),
                ),
              ],
            ),
          ),
        const Text(
          'To change the horn sound, copy your file to both SD cards and '
          'name it 0001.mp3.',
          style: AppText.small,
        ),
        Text('Horn volume: ${volume.round()} of 30', style: AppText.body),
        Slider(
          value: volume,
          min: 10,
          max: 30,
          divisions: 20,
          label: '${volume.round()}',
          onChanged: (double value) => setState(() => _draggedVolume = value),
          onChangeEnd: (double value) async {
            await tryAction(
              context,
              () => controller.setVolume(value.round()),
              done: 'Volume sent.',
            );
            if (mounted) {
              setState(() => _draggedVolume = null);
            }
          },
        ),
      ],
    );
  }

  /// Draws the play or stop button for one sound.
  Widget _playButton(String sound) => IconButton(
    tooltip: _playing == sound ? 'Stop' : 'Play',
    onPressed: () => _playOrStop(sound),
    icon: Icon(
      _playing == sound
          ? Icons.stop_circle_outlined
          : Icons.play_circle_outline,
      color: AppColors.orange,
    ),
  );

  /// Draws one line of the sound list.
  Widget _row({
    required String name,
    required String note,
    required Widget button,
    bool active = false,
  }) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 4, 8),
      decoration: BoxDecoration(
        color: active ? AppColors.orangeSoft : AppColors.background,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: active ? AppColors.orange : AppColors.line),
      ),
      child: Row(
        children: <Widget>[
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  name,
                  style: AppText.body.copyWith(fontWeight: FontWeight.w700),
                ),
                Text(note, style: AppText.small),
              ],
            ),
          ),
          button,
        ],
      ),
    );
  }
}
