import 'package:flutter/material.dart';

import 'screens/home_shell.dart';
import 'screens/login_screen.dart';
import 'state/app_state.dart';

class HrApp extends StatelessWidget {
  const HrApp({super.key, required this.appState});
  final AppState appState;

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final user = appState.currentUser;
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: 'Local HR Kiosk',
          theme: ThemeData(
            colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
            scaffoldBackgroundColor: const Color(0xFFF6F7FB),
            useMaterial3: true,
          ),
          home: user == null ? LoginScreen(appState: appState) : HomeShell(appState: appState, user: user),
        );
      },
    );
  }
}
