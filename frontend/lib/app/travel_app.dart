import 'package:flutter/material.dart';

import '../features/auth/presentation/sign_in_screen.dart';
import 'app_theme.dart';

class TravelApp extends StatelessWidget {
  const TravelApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Т-Путешествия',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      routes: {'/': (_) => const SignInScreen()},
    );
  }
}
