import 'package:flutter/material.dart';
import 'package:piggybank/settings/style.dart';
import 'package:piggybank/theme/astra-colors.dart';

class SettingsItem extends StatelessWidget {
  final Icon icon;
  final String title;
  final Function onPressed;

  final String? subtitle;

  SettingsItem(
      {required this.icon,
      required this.title,
      required this.onPressed,
      this.subtitle});

  @override
  Widget build(BuildContext context) {
    final colors = AstraColors.of(context);
    return ListTile(
      onTap: () => onPressed(),
      leading: Icon(icon.icon, color: colors.accent),
      title: Text(title, style: titleTextStyle),
      subtitle: subtitle == null
          ? null
          : Text(subtitle!, style: subtitleTextStyle),
      trailing: Icon(Icons.chevron_right, size: 20, color: colors.muted),
      contentPadding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
    );
  }
}
