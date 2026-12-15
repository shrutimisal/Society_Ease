import 'package:flutter/material.dart';

import 'society_repository.dart';

class SocietyProvider extends InheritedNotifier<SocietyRepository> {
  const SocietyProvider({
    super.key,
    required SocietyRepository repository,
    required super.child,
  }) : super(notifier: repository);

  static SocietyRepository of(BuildContext context) {
    final provider =
        context.dependOnInheritedWidgetOfExactType<SocietyProvider>();
    assert(provider != null, 'No SocietyProvider found in context');
    return provider!.notifier!;
  }

  static SocietyRepository? maybeOf(BuildContext context) {
    final provider =
        context.dependOnInheritedWidgetOfExactType<SocietyProvider>();
    return provider?.notifier;
  }

  static SocietyRepository read(BuildContext context) {
    final element =
        context.getElementForInheritedWidgetOfExactType<SocietyProvider>();
    final provider = element?.widget as SocietyProvider?;
    assert(provider != null, 'No SocietyProvider found in context');
    return provider!.notifier!;
  }
}
