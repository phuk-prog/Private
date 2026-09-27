import 'package:flutter/material.dart';

/// Shared full-page route policy.
///
/// MaterialPageRoute deliberately delegates transition animation to the app's
/// ThemeData PageTransitionsTheme, so the global Reduce Motion preference is
/// honoured consistently without every feature inventing its own transition.
Route<T> moneyPageRoute<T>({
  required WidgetBuilder builder,
  RouteSettings? settings,
}) => MaterialPageRoute<T>(
  builder:builder,
  settings:settings,
);
