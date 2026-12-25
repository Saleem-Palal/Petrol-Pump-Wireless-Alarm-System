import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/services/station_error.dart';
import 'package:petrol_pump_alarm/services/update_service.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:url_launcher/url_launcher.dart';

/// Looks for new versions of the app and the boards.
class UpdateSection extends StatefulWidget {
  const UpdateSection({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers the last update check.
  @override
  State<UpdateSection> createState() => _UpdateSectionState();
}

class _UpdateSectionState extends State<UpdateSection> {
  bool _checking = false;
  String _message = '';
  String _appVersion = '';
  Map<String, NewestVersion> _newest = const <String, NewestVersion>{};

  /// Looks for new versions when the person asks.
  Future<void> _check() async {
    setState(() {
      _checking = true;
      _message = 'Checking...';
    });
    String message = 'Check finished.';
    try {
      final PackageInfo info = await PackageInfo.fromPlatform();
      _appVersion = info.version;
      _newest = await UpdateService().check();
    } on StationError catch (error) {
      message = error.message;
    }
    if (mounted) {
      setState(() {
        _checking = false;
        _message = message;
      });
    }
  }

  /// Says which version is installed and if a newer one exists.
  String _status(String part) {
    final String installed = installedVersion(
      part,
      _appVersion,
      widget.controller.station,
    );
    final String now = installed.isEmpty
        ? 'Installed: not known'
        : 'Installed: $installed';
    final NewestVersion? newest = _newest[part];
    if (newest == null) {
      return now;
    }
    if (installed.isEmpty) {
      return '$now. Newest: ${newest.version}';
    }
    return isNewer(newest.version, installed)
        ? '$now. New version: ${newest.version}'
        : '$now. Up to date';
  }

  /// Draws the update switches and the check button.
  @override
  Widget build(BuildContext context) {
    final NewestVersion? app = _newest['app'];
    return SettingsCard(
      title: 'Auto Update (App & ESPs)',
      children: <Widget>[
        const Text(
          'A switch that is on checks for a new version when the app opens.',
          style: AppText.small,
        ),
        for (final MapEntry<String, String> part in updateParts.entries)
          SwitchRow(
            title: part.value,
            note: _status(part.key),
            value: widget.controller.settings.autoUpdate(part.key),
            onChanged: (bool value) => setState(
              () => widget.controller.settings.setAutoUpdate(part.key, value),
            ),
          ),
        if (app != null &&
            app.link.isNotEmpty &&
            isNewer(app.version, _appVersion))
          OutlinedButton(
            onPressed: () => launchUrl(
              Uri.parse(app.link),
              mode: LaunchMode.externalApplication,
            ),
            child: Text('Download app ${app.version}'),
          ),
        FilledButton(
          onPressed: _checking ? null : _check,
          style: FilledButton.styleFrom(backgroundColor: AppColors.ink),
          child: const Text('Check Updates Now'),
        ),
        if (_message.isNotEmpty) Text(_message, style: AppText.small),
        const Text(
          'For now, install ESP updates with a USB cable.',
          style: AppText.small,
        ),
      ],
    );
  }
}
