import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'admin_pages.dart';
import 'auth.dart';
import 'config.dart';
import 'data.dart';
import 'sign_in.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const AdminApp());
}

class AdminApp extends StatelessWidget {
  const AdminApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SchatzPay Admin',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: brand, primary: brand),
          scaffoldBackgroundColor: pageBg,
          snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        ),
        home: const AdminGate(),
      );
}

class AdminGate extends StatefulWidget {
  const AdminGate({super.key});

  @override
  State<AdminGate> createState() => _AdminGateState();
}

class _AdminGateState extends State<AdminGate> {
  bool _loading = true;
  bool _admin = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (!DashAuth.signedIn) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      _admin = (await sb.rpc('sp_is_admin')) == true;
    } catch (_) {
      _admin = false;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _signOut() async {
    await DashAuth.signOut();
    if (mounted) setState(() => _admin = false);
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Scaffold(body: Center(child: CircularProgressIndicator(color: brand)));
    if (!DashAuth.signedIn) return SignInPage(onSignedIn: _load);
    if (!_admin) {
      return Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Icon(Icons.lock_rounded, color: brand, size: 48),
            const SizedBox(height: 12),
            const Text('Admins only', style: TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
            const SizedBox(height: 6),
            const Text('This SchatzApp account is not a SchatzPay admin.', style: TextStyle(color: soft)),
            const SizedBox(height: 16),
            PrimaryButton('Sign out', _signOut, icon: Icons.logout_rounded),
          ]),
        ),
      );
    }
    return AdminShell(onSignOut: _signOut);
  }
}
