import 'package:flutter/material.dart';

import 'app.dart';
import 'data/repository.dart';
import 'db/app_database.dart';
import 'state/app_state.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = AppState(Repository(AppDatabase()));
  runApp(MmCodeApp(state: state));
  await state.init();
}
