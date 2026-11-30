import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

/// Shared API dependencies for features under the app root.
class ApiScope extends InheritedWidget {
  const ApiScope({
    super.key,
    required this.client,
    required this.baseUri,
    required super.child,
  });

  final http.Client client;
  final Uri baseUri;

  static ApiScope of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<ApiScope>()!;

  @override
  bool updateShouldNotify(ApiScope oldWidget) =>
      client != oldWidget.client || baseUri != oldWidget.baseUri;
}
