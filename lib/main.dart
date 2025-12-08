import 'package:flutter/material.dart';

import 'app.dart';
import 'config.dart';
import 'services/api_client.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final appState = AppState(ApiClient(baseUrl: apiBaseUrl));
  await appState.loadNetworkPolicy();
  await appState.restoreSession();
  runApp(HrApp(appState: appState));
}
