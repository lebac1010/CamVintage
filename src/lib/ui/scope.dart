import 'package:flutter/widgets.dart';

import '../data/library.dart';

/// Hands the library to every screen.
class Scope extends InheritedWidget {
  const Scope({super.key, required this.library, required super.child});
  final Library library;
  static Scope of(BuildContext c) => c.getInheritedWidgetOfExactType<Scope>()!;
  @override
  bool updateShouldNotify(Scope o) => false;
}

extension Reach on BuildContext {
  Library get library => Scope.of(this).library;
}
