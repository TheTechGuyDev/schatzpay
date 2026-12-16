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
  bool _hasPlan = false; // may register a new business
  bool _creating = false; // registering another business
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
    _error = null;
    try {
      final keep = _current?.id;
      _merchants = await Repo.myMerchants();
      // Keep the open business; with several, let the user choose.
      _current = _merchants.where((x) => x.id == keep).firstOrNull ??
          (_merchants.length == 1 ? _merchants.first : null);
      _hasPlan = _merchants.isEmpty ? await Repo.hasMerchantPlan() : false;
    } catch (e) {
      _merchants = [];
      _current = null;
      _error = errText(e);
    }
    if (mounted) setState(() => _loading = false);
  }

  String? _error;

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
    if (_error != null) {
      return Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const Icon(Icons.cloud_off_rounded, color: brand, size: 48),
              const SizedBox(height: 12),
              const Text('Could not load your business',
                  style: TextStyle(color: ink, fontSize: 20, fontWeight: FontWeight.w800)),
              const SizedBox(height: 6),
              Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: soft)),
              const SizedBox(height: 16),
              PrimaryButton('Try again', _load, icon: Icons.refresh_rounded),
              TextButton(onPressed: _signOut, child: const Text('Sign out')),
            ]),
          ),
        ),
      );
    }
    if (_creating) {
      return OnboardingPage(
        onDone: () {
          _creating = false;
          _current = null;
          _load();
        },
        onSignOut: _signOut,
        onCancel: () => setState(() => _creating = false),
      );
    }
    if (_current == null && _merchants.length > 1) {
      return MerchantPicker(
        merchants: _merchants,
        onPick: (m) => setState(() => _current = m),
        onCreate: canCreateBusiness(_merchants) ? () => setState(() => _creating = true) : null,
        onSignOut: _signOut,
      );
    }
    if (_current == null && !_hasPlan) return NoAccessPage(onSignOut: _signOut);
    if (_current == null) return OnboardingPage(onDone: _load, onSignOut: _signOut);
    return Shell(
      key: ValueKey(_current!.id),
      merchant: _current!,
      merchants: _merchants,
      onSwitch: (m) => setState(() => _current = m),
      onCreate: canCreateBusiness(_merchants) ? () => setState(() => _creating = true) : null,
      onSignOut: _signOut,
    );
  }
}


/// Signed in, but not on any business's team and no Merchant plan.
class NoAccessPage extends StatelessWidget {
  const NoAccessPage({super.key, required this.onSignOut});
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(28),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              const BrandMark(size: 40),
              const SizedBox(height: 22),
              const Icon(Icons.lock_outline_rounded, color: brand, size: 46),
              const SizedBox(height: 12),
              const Text('No access',
                  style: TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              const SizedBox(
                width: 420,
                child: Text(
                  'Your SchatzApp account is not on any SchatzPay business team. '
                  'Ask the business owner, a Director or a Manager to add you, then sign in again.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: soft, height: 1.45),
                ),
              ),
              const SizedBox(height: 20),
              PrimaryButton('Sign out', onSignOut, icon: Icons.logout_rounded),
            ]),
          ),
        ),
      );
}

/// The user works for several businesses: choose one.
class MerchantPicker extends StatelessWidget {
  const MerchantPicker({
    super.key,
    required this.merchants,
    required this.onPick,
    required this.onSignOut,
    this.onCreate,
  });
  final List<Merchant> merchants;
  final ValueChanged<Merchant> onPick;
  final VoidCallback? onCreate;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                const Center(child: BrandMark(size: 40)),
                const SizedBox(height: 20),
                const Text('Choose a business',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: ink, fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(height: 6),
                const Text('You are on more than one SchatzPay team.',
                    textAlign: TextAlign.center, style: TextStyle(color: soft)),
                const SizedBox(height: 18),
                for (final m in merchants.where((x) => x.status == 'approved'))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => onPick(m),
                      child: CardBox(
                        child: Row(children: [
                          CircleAvatar(
                            backgroundColor: tint,
                            child: Text(m.name.isEmpty ? '?' : m.name[0].toUpperCase(),
                                style: const TextStyle(color: brand, fontWeight: FontWeight.w800)),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Row(children: [
                                Flexible(
                                  child: Text(m.name,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(color: ink, fontWeight: FontWeight.w800, fontSize: 16)),
                                ),
                                if (m.verified)
                                  const Padding(
                                    padding: EdgeInsets.only(left: 4),
                                    child: Icon(Icons.verified_rounded, color: Color(0xFF1D9BF0), size: 17),
                                  ),
                              ]),
                              Text(m.roleLabel, style: const TextStyle(color: soft, fontSize: 13)),
                            ]),
                          ),
                          const Icon(Icons.chevron_right_rounded, color: soft),
                        ]),
                      ),
                    ),
                  ),
                // Businesses still being set up are not in the switch list,
                // but their owner can carry on with the setup.
                for (final m in merchants.where((x) => x.status != 'approved' && x.isOwner))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: OutlinedButton.icon(
                      onPressed: () => onPick(m),
                      icon: const Icon(Icons.hourglass_top_rounded, size: 18),
                      label: Text('Continue setting up ${m.name}'),
                    ),
                  ),
                if (onCreate != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 6),
                    child: PrimaryButton('Create a new business', onCreate!, icon: Icons.add_business_rounded),
                  ),
                TextButton(onPressed: onSignOut, child: const Text('Sign out')),
              ]),
            ),
          ),
        ),
      );
}
