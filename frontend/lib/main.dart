import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:http/http.dart' as http;

import 'app/app_config.dart';
import 'app/travel_app.dart';
import 'features/auth/application/auth_session.dart';
import 'features/auth/data/secure_token_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  final session = AuthSession(
    baseUri: apiBaseUri,
    store: const SecureTokenStore(),
    transport: http.Client(),
  );
  unawaited(session.restore());
  runApp(TravelApp(session: session));
}
