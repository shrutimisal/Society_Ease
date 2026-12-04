import 'package:flutter/widgets.dart';

import 'finance_repository.dart';

class FinanceRepositoryProvider extends InheritedWidget {
  const FinanceRepositoryProvider({
    super.key,
    required this.repository,
    required super.child,
  });

  final FinanceRepository repository;

  static FinanceRepository of(BuildContext context) {
    final provider = context
        .dependOnInheritedWidgetOfExactType<FinanceRepositoryProvider>();
    assert(provider != null, 'No FinanceRepositoryProvider found in context');
    return provider!.repository;
  }

  @override
  bool updateShouldNotify(FinanceRepositoryProvider oldWidget) =>
      repository != oldWidget.repository;
}
