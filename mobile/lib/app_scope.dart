/// Dependency scope for the DriverOS driver app.
///
/// Provides the [ApiClient] and [AuthController] to the widget tree so
/// screens and the router can access them without service-locator
/// globals.
library;

import 'package:flutter/widgets.dart';

import 'api_client.dart';
import 'auth_controller.dart';

class DriverOsScope extends InheritedWidget {
  final ApiClient api;
  final AuthController auth;

  const DriverOsScope({
    super.key,
    required this.api,
    required this.auth,
    required super.child,
  });

  static DriverOsScope of(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<DriverOsScope>();
    assert(scope != null, 'DriverOsScope must be above the widget tree.');
    return scope!;
  }

  /// Tolerant staff lookup: false when the screen is pumped without a
  /// [DriverOsScope] (direct screen widget tests).
  static bool isStaffOf(BuildContext context) =>
      context
          .dependOnInheritedWidgetOfExactType<DriverOsScope>()
          ?.auth
          .isStaff ??
      false;

  static ApiClient apiOf(BuildContext context) => of(context).api;
  static AuthController authOf(BuildContext context) => of(context).auth;

  @override
  bool updateShouldNotify(DriverOsScope oldWidget) =>
      api != oldWidget.api || auth != oldWidget.auth;
}
