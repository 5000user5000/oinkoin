import 'dart:async';

import 'package:flutter/widgets.dart';

/// Keeps the system's start screen visible until the first page has its data,
/// so that it does not open with zeros for a moment.
abstract final class StartScreen {
  static Timer? _limit;

  static void hold() {
    if (_limit != null) return;
    WidgetsBinding.instance.deferFirstFrame();
    // Whatever happens to the data, the app opens.
    _limit = Timer(const Duration(seconds: 2), release);
  }

  /// Does nothing unless the start screen is being held.
  static void release() {
    if (_limit == null) return;
    _limit!.cancel();
    _limit = null;
    WidgetsBinding.instance.allowFirstFrame();
  }
}
