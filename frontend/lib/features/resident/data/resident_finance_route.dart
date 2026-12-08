import 'package:flutter/widgets.dart';

import 'resident_finance_state.dart';

/// Carries the authenticated resident data scope into routes pushed on the
/// app-level Navigator, which sits above the tab shell's inherited provider.
Widget withResidentFinance(BuildContext context, Widget child) {
  final controller = ResidentFinanceProvider.of(context);
  return ResidentFinanceProvider(controller: controller, child: child);
}
