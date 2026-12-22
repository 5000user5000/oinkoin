import 'package:flutter/material.dart';
import 'package:piggybank/i18n.dart';
import 'package:piggybank/services/service-config.dart';
import 'package:piggybank/settings/settings-page.dart';

/// Eye button that hides or shows every amount in the app. Absent when the
/// feature is off in the settings.
class PrivacyButton extends StatelessWidget {
  const PrivacyButton({super.key, this.color});

  final Color? color;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      ServiceConfig.privacyModeEnabledNotifier,
      ServiceConfig.privacyModeHiddenNotifier,
    ]),
    builder: (context, _) {
      if (!ServiceConfig.privacyModeEnabledNotifier.value) {
        return const SizedBox.shrink();
      }
      final hidden = ServiceConfig.privacyModeHiddenNotifier.value;
      return IconButton(
        icon: Semantics(
          identifier: 'privacy-toggle',
          child: Icon(
            hidden ? Icons.visibility_off_outlined : Icons.visibility_outlined,
            color: color,
          ),
        ),
        onPressed: () => ServiceConfig.setPrivacyModeHidden(!hidden),
        tooltip: hidden ? 'Show amounts'.i18n : 'Hide amounts'.i18n,
      );
    },
  );
}

/// Opens the settings, which live in the corner of every main page.
class SettingsButton extends StatelessWidget {
  const SettingsButton({super.key, this.color, this.onClosed});

  final Color? color;

  /// Settings can change data and formats; pages reload here.
  final VoidCallback? onClosed;

  @override
  Widget build(BuildContext context) => IconButton(
    icon: Semantics(
      identifier: 'settings-button',
      child: Icon(Icons.tune, color: color),
    ),
    tooltip: 'Settings'.i18n,
    onPressed: () async {
      await Navigator.push(
        context,
        MaterialPageRoute(builder: (_) => TabSettings()),
      );
      onClosed?.call();
    },
  );
}
