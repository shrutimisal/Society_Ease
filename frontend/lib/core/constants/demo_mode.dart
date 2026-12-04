import 'package:flutter/foundation.dart';

abstract final class DemoMode {
  static const _enabled = bool.fromEnvironment(
    'ENABLE_DEMO_MODE',
    defaultValue: false,
  );

  static bool get enabled => kDebugMode && _enabled;
}
