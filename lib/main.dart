import 'package:flutter/material.dart';
import 'screens/root_shell.dart';
import 'theme/app_theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const KidsRedEnvelopeV2App());
}

class KidsRedEnvelopeV2App extends StatelessWidget {
  const KidsRedEnvelopeV2App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '压岁钱小金库',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      home: const RootShell(),
    );
  }
}
