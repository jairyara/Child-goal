import 'package:flutter/material.dart';

import 'api/api.dart';
import 'app/session.dart';
import 'ui/child_home.dart';
import 'ui/login_screen.dart';
import 'ui/parent_home.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Api.instance.load(); // restaura sesión persistida si existe
  runApp(const ChildGoalApp());
}

class ChildGoalApp extends StatelessWidget {
  const ChildGoalApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Misiones',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.indigo),
        useMaterial3: true,
      ),
      home: const AuthGate(),
    );
  }
}

/// Enruta según la sesión (token persistido / login).
class AuthGate extends StatelessWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Session?>(
      valueListenable: Api.instance.session,
      builder: (context, session, _) {
        if (session == null) return const LoginScreen();
        if (session.isParentOrTutor) return ParentHome(session: session);
        return ChildHome(session: session);
      },
    );
  }
}
