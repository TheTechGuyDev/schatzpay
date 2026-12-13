import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'auth.dart';
import 'config.dart';
import 'data.dart';
import 'pages.dart';
import 'sign_in.dart';
import 'ui.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await Supabase.initialize(url: supabaseUrl, anonKey: supabaseAnonKey);
  runApp(const DashboardApp());
}

class DashboardApp extends StatelessWidget {
  const DashboardApp({super.key});

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'SchatzPay Dashboard',
        debugShowCheckedModeBanner: false,
        theme: ThemeData(
          useMaterial3: true,
          colorScheme: ColorScheme.fromSeed(seedColor: brand, primary: brand),
          scaffoldBackgroundColor: pageBg,
          snackBarTheme: const SnackBarThemeData(behavior: SnackBarBehavior.floating),
        ),
        home: const Gate(),
      );
}

/// Signed out -> sign in. Signed in -> my merchant (or onboarding).
class Gate extends StatefulWidget {
  const Gate({super.key});

  @override
  State<Gate> createState() => _GateState();
}

class _GateState extends State<Gate> {
  bool _loading = true;
  List<Merchant> _merchants = [];
  Merchant? _current;
  StreamSubscription? _authSub;

  @override
  void initState() {
    super.initState();
    _authSub = sb.auth.onAuthStateChange.listen((s) {
      if (s.event == AuthChangeEvent.signedOut && mounted) {
        setState(() {
          _merchants = [];
          _current = null;
        });
      }
    });
    _load();
  }

  @override
  void dispose() {
    _authSub?.cancel();
    super.dispose();
  }

  Future<void> _load() async {
    if (!DashAuth.signedIn) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    try {
      _merchants = await Repo.myMerchants();
      _current = _merchants.isEmpty ? null : _merchants.first;
    } catch (_) {
      _merchants = [];
      _current = null;
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _signOut() async {
    await DashAuth.signOut();
    if (mounted) {
      setState(() {
        _merchants = [];
        _current = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: brand)));
    }
    if (!DashAuth.signedIn) return SignInPage(onSignedIn: _load);
    if (_current == null) return OnboardingPage(onDone: _load, onSignOut: _signOut);
    return Shell(
      key: ValueKey(_current!.id),
      merchant: _current!,
      merchants: _merchants,
      onSwitch: (m) => setState(() => _current = m),
      onSignOut: _signOut,
    );
  }
}
