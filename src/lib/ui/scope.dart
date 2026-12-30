import 'package:flutter/widgets.dart';

import '../data/library.dart';
import '../services/analytics.dart';
import '../services/growth.dart';

/// Hands the library and app services to every screen.
class Scope extends InheritedWidget {
  Scope({
    super.key,
    required this.library,
    AnalyticsService? analytics,
    GrowthCoordinator? growth,
    required super.child,
  })  : analytics = analytics ?? AnalyticsService.noop,
        growth = growth ?? GrowthCoordinator.noop(library);

  final Library library;
  final AnalyticsService analytics;
  final GrowthCoordinator growth;

  static Scope of(BuildContext c) => c.getInheritedWidgetOfExactType<Scope>()!;

  @override
  bool updateShouldNotify(Scope o) => false;
}

extension Reach on BuildContext {
  Library get library => Scope.of(this).library;
  AnalyticsService get analytics => Scope.of(this).analytics;
  GrowthCoordinator get growth => Scope.of(this).growth;
}
