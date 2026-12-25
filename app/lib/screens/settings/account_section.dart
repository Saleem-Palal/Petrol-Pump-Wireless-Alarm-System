import 'package:flutter/material.dart';
import 'package:petrol_pump_alarm/screens/settings/settings_card.dart';
import 'package:petrol_pump_alarm/services/firebase_service.dart';
import 'package:petrol_pump_alarm/services/station_controller.dart';
import 'package:petrol_pump_alarm/widgets/app_style.dart';
import 'package:petrol_pump_alarm/widgets/common.dart';

/// Sign-in for the internet link. Direct Wi-Fi does not need it.
class AccountSection extends StatefulWidget {
  const AccountSection({required this.controller, super.key});

  final StationController controller;

  /// Creates the part that remembers the typed email and password.
  @override
  State<AccountSection> createState() => _AccountSectionState();
}

class _AccountSectionState extends State<AccountSection> {
  final TextEditingController _email = TextEditingController();
  final TextEditingController _password = TextEditingController();
  bool _busy = false;

  /// Clears the typed text when the screen closes.
  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  /// Signs the manager in and shows the reason if it fails.
  Future<void> _signIn(FirebaseService firebase) async {
    setState(() => _busy = true);
    final bool ok = await tryAction(
      context,
      () => firebase.signIn(_email.text, _password.text),
      done: 'Signed in.',
    );
    if (mounted) {
      setState(() => _busy = false);
      if (ok) {
        _password.clear();
      }
    }
  }

  /// Draws the sign-in form, or who is signed in.
  @override
  Widget build(BuildContext context) {
    final FirebaseService? firebase = widget.controller.firebase;
    final String? email = firebase?.email;
    return SettingsCard(
      title: 'Internet Sign-in',
      action: email == null
          ? null
          : TextButton(
              onPressed: () => tryAction(context, firebase!.signOut),
              child: const Text('Sign out'),
            ),
      children: <Widget>[
        if (firebase == null)
          const Text(
            'Firebase is not set up yet, so only Direct Wi-Fi works. '
            'The README shows the steps.',
            style: AppText.small,
          )
        else if (email != null)
          Text('Signed in as $email', style: AppText.body)
        else ...<Widget>[
          const Text(
            'Needed only to use the app away from the station.',
            style: AppText.small,
          ),
          TextField(
            controller: _email,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            decoration: const InputDecoration(labelText: 'Manager email'),
          ),
          TextField(
            controller: _password,
            obscureText: true,
            decoration: const InputDecoration(labelText: 'Password'),
          ),
          FilledButton(
            onPressed: _busy ? null : () => _signIn(firebase),
            child: Text(_busy ? 'Signing in...' : 'Sign in'),
          ),
        ],
      ],
    );
  }
}
