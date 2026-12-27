import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:flutter/material.dart';
import 'package:local_auth/local_auth.dart';
import 'package:shared_preferences/shared_preferences.dart';

class LockGate extends StatefulWidget {
  static final setup = ValueNotifier(false);
  final Widget child; final SharedPreferences prefs;
  const LockGate(this.prefs, this.child, {super.key});
  @override State<LockGate> createState() => _Lock();
}

class _Lock extends State<LockGate> with WidgetsBindingObserver {
  late bool locked = widget.prefs.containsKey('pin');
  String pin = '', first = '', msg = ''; int wrong = 0; DateTime? until;
  String hash(String p) => sha256.convert(utf8.encode('${widget.prefs.getString('salt')}$p')).toString();
  @override void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    LockGate.setup.addListener(() => setState(() { pin = first = msg = ''; }));
    if (locked) finger();
  }
  @override void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.paused && widget.prefs.containsKey('pin')) setState(() { locked = true; pin = ''; });
  }
  Future<void> finger() async {
    try {
      final ok = await LocalAuthentication().authenticate(localizedReason: 'Unlock Swing Scout',
          options: const AuthenticationOptions(biometricOnly: true, stickyAuth: true));
      if (ok && mounted) setState(() => locked = false);
    } catch (_) { if (mounted) setState(() => msg = 'Fingerprint unavailable. Use your PIN.'); }
  }
  Future<void> tap(String d) async {
    if (until != null && DateTime.now().isBefore(until!)) return;
    if (pin.length >= 4) return;
    setState(() => pin += d);
    if (pin.length < 4) return;
    final p = pin; pin = '';
    if (LockGate.setup.value) {
      if (first.isEmpty) { first = p; msg = 'Enter the PIN again'; }
      else if (first == p) {
        await widget.prefs.setString('salt', '${Random.secure().nextInt(1 << 30)}');
        await widget.prefs.setString('pin', hash(p));
        LockGate.setup.value = false;
      } else { first = ''; msg = 'PINs did not match. Try again.'; }
    } else if (hash(p) == widget.prefs.getString('pin')) {
      locked = false; wrong = 0; msg = '';
    } else {
      msg = 'Wrong PIN';
      if (++wrong >= 5) { until = DateTime.now().add(const Duration(seconds: 30)); wrong = 0; msg = 'Too many tries. Wait 30 seconds.'; }
    }
    setState(() {});
  }
  @override Widget build(BuildContext context) {
    final setting = LockGate.setup.value;
    return Stack(children: [
      widget.child,
      if (locked || setting) Positioned.fill(child: Scaffold(body: Center(child: SizedBox(width: 280, child: Column(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.lock, size: 48),
        Text(setting ? 'Create a 4-digit PIN' : 'Enter PIN', style: const TextStyle(fontSize: 20)),
        Text(msg),
        Text(('●' * pin.length).padRight(4, '○'), style: const TextStyle(fontSize: 32)),
        GridView.count(shrinkWrap: true, crossAxisCount: 3, childAspectRatio: 1.4, children: [
          for (final k in ['1','2','3','4','5','6','7','8','9','F','0','<'])
            TextButton(
              onPressed: () {
                if (k == 'F') { if (!setting) finger(); }
                else if (k == '<') { setState(() => pin = pin.isEmpty ? '' : pin.substring(0, pin.length - 1)); }
                else { tap(k); }
              },
              child: k == 'F' ? const Icon(Icons.fingerprint, size: 32) : k == '<' ? const Icon(Icons.backspace) : Text(k, style: const TextStyle(fontSize: 26))),
        ]),
        if (setting) TextButton(onPressed: () => LockGate.setup.value = false, child: const Text('Cancel')),
      ]))))),
    ]);
  }
}
