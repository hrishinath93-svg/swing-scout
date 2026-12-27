import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

class Bar {
  final DateTime d; final double o, h, l, c, v;
  Bar(this.d, this.o, this.h, this.l, this.c, this.v);
}

/// Swap this for a licensed broker/vendor API.
abstract class DataProvider { Future<List<Bar>> daily(String symbol); }

/// Unofficial free Yahoo feed: .NS = NSE, .BO = BSE. May be delayed or break.
class Yahoo implements DataProvider {
  @override
  Future<List<Bar>> daily(String s) async {
    final r = await http.get(Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$s',
        {'range': '5y', 'interval': '1d'}), headers: {'User-Agent': 'Mozilla/5.0'});
    if (r.statusCode != 200) throw 'No data (${r.statusCode})';
    final j = jsonDecode(r.body)['chart']['result'][0];
    final t = j['timestamp'] as List, q = j['indicators']['quote'][0];
    final out = <Bar>[];
    for (var i = 0; i < t.length; i++) {
      final x = ['open', 'high', 'low', 'close', 'volume'].map((k) => (q[k][i] as num?)?.toDouble()).toList();
      if (x.contains(null)) continue;
      out.add(Bar(DateTime.fromMillisecondsSinceEpoch(t[i] * 1000), x[0]!, x[1]!, x[2]!, x[3]!, x[4]!));
    }
    // Ignore today's unfinished candle (before 15:40 IST).
    final ist = DateTime.now().toUtc().add(const Duration(minutes: 330));
    if (out.isNotEmpty && out.last.d.toUtc().add(const Duration(minutes: 330)).day == ist.day &&
        ist.hour * 60 + ist.minute < 940) out.removeLast();
    return out;
  }
}

const strategies = ['Demand zone', 'EMA pullback', '20-day breakout'];
class Cfg { static double rr = 2, atrMult = 1.5, capital = 100000, riskPct = 1; }

class Zone { final double lo, hi; Zone(this.lo, this.hi); }
class Sig { final double entry, stop, target; Sig(this.entry, this.stop, this.target); }
class Stats { int n = 0, wins = 0; double r = 0, peak = 0, dd = 0; }

class Engine {
  final List<Bar> b;
  late final List<double> e20 = ema(20), e50 = ema(50), e200 = ema(200), atr = _atr();
  Engine(this.b);
  List<double> ema(int n) {
    var p = b.first.c;
    return b.map((x) => p += (x.c - p) * 2 / (n + 1)).toList();
  }
  List<double> _atr() {
    var p = b.first.h - b.first.l;
    return List.generate(b.length, (i) {
      final pc = i == 0 ? b[0].c : b[i - 1].c;
      final tr = [b[i].h - b[i].l, (b[i].h - pc).abs(), (b[i].l - pc).abs()].reduce(max);
      return p += (tr - p) / 14;
    });
  }
  /// Small base candle followed by a strong move away; unbroken up to day i.
  Zone? zone(int i, {bool demand = true}) {
    final s = demand ? 1 : -1;
    for (var j = i - 3; j > max(14, i - 60); j--) {
      final base = b[j], out = b[j + 1];
      if ((base.c - base.o).abs() > .5 * atr[j] || s * (out.c - out.o) < 1.2 * atr[j]) continue;
      var ok = true;
      for (var k = j + 2; k <= i; k++) {
        if (demand ? b[k].c < base.l : b[k].c > base.h) { ok = false; break; }
      }
      if (ok) return Zone(base.l, base.h);
    }
    return null;
  }
  Sig? signal(int i, int strat) {
    if (i < 200) return null;
    final x = b[i];
    var stop = x.c - Cfg.atrMult * atr[i];
    if (strat == 0) {
      final z = zone(i);
      if (z == null || x.l > z.hi || x.c <= x.o || x.c <= z.lo) return null;
      stop = z.lo - .2 * atr[i];
    } else if (strat == 1) {
      if (!(e20[i] > e50[i] && x.c > e200[i] && x.l <= e20[i] && x.c > e20[i] && x.c > x.o)) return null;
    } else {
      final prev = b.sublist(i - 20, i);
      final hi = prev.map((e) => e.h).reduce(max), av = prev.fold(0.0, (a, e) => a + e.v) / 20;
      if (!(x.c > hi && x.v > 1.5 * av)) return null;
    }
    final target = x.c + Cfg.rr * (x.c - stop);
    final sup = zone(i, demand: false);
    if (sup != null && sup.lo > x.c && sup.lo < target) return null; // supply in the way
    return Sig(x.c, stop, target);
  }
  /// Buy next open, max 20 days, 0.2% cost, stop assumed first if both hit.
  Stats backtest(int strat) {
    final st = Stats();
    for (var i = 200; i < b.length - 1; i++) {
      final s = signal(i, strat);
      if (s == null) continue;
      final entry = b[i + 1].o;
      if (entry <= s.stop || entry >= s.target) continue;
      double? exit; var k = i + 1;
      for (; k < b.length && k <= i + 20; k++) {
        if (b[k].l <= s.stop) { exit = min(b[k].o, s.stop); break; }
        if (b[k].h >= s.target) { exit = max(b[k].o, s.target); break; }
      }
      if (exit == null) {
        if (i + 20 >= b.length) break; // still open
        k = i + 20; exit = b[k].c;
      }
      final r = (exit - entry - entry * .002) / (entry - s.stop);
      st.n++; if (r > 0) st.wins++;
      st.r += r; st.peak = max(st.peak, st.r); st.dd = max(st.dd, st.peak - st.r);
      i = k - 1;
    }
    return st;
  }
}

void main() => runApp(MaterialApp(
    title: 'Swing Scout', debugShowCheckedModeBanner: false,
    theme: ThemeData(colorSchemeSeed: const Color(0xFF1F4E79)),
    darkTheme: ThemeData(colorSchemeSeed: const Color(0xFF1F4E79), brightness: Brightness.dark),
    home: const Home()));

const warning = 'Research tool only, not investment advice. Signals can and do lose money. Data may be delayed or wrong.';
String f(double v) => '₹${v.toStringAsFixed(2)}';

class Home extends StatefulWidget { const Home({super.key}); @override State<Home> createState() => _Home(); }

class _Home extends State<Home> {
  final DataProvider data = Yahoo();
  final syms = ['RELIANCE.NS', 'HDFCBANK.NS', 'ICICIBANK.NS', 'INFY.NS', 'TCS.NS', 'SBIN.NS', 'BHARTIARTL.NS', 'LT.NS', 'ITC.NS', 'SUNPHARMA.NS', '500325.BO'];
  final got = <String, Engine>{};
  final errors = <String, String>{};
  bool busy = false, onlyBuy = false;

  @override void initState() { super.initState(); scan(); }
  Future<void> scan() async {
    setState(() { busy = true; got.clear(); errors.clear(); });
    for (final s in List.of(syms)) { await load(s); }
    if (mounted) setState(() => busy = false);
  }
  Future<void> load(String s) async {
    try {
      final bars = await data.daily(s);
      if (bars.length < 220) throw 'Not enough history';
      got[s] = Engine(bars);
    } catch (e) { errors[s] = '$e'; }
    if (mounted) setState(() {});
  }
  List<int> hits(Engine e) => [for (var i = 0; i < 3; i++) if (e.signal(e.b.length - 1, i) != null) i];

  Future<void> ask(String title, String hint, void Function(String) done) async {
    final c = TextEditingController();
    final v = await showDialog<String>(context: context, builder: (x) => AlertDialog(
        title: Text(title),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: hint)),
        actions: [FilledButton(onPressed: () => Navigator.pop(x, c.text.trim()), child: const Text('Save'))]));
    if (v != null && v.isNotEmpty) done(v);
  }

  @override Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Swing Scout'), actions: [
      IconButton(tooltip: 'Scan again', icon: const Icon(Icons.refresh), onPressed: busy ? null : scan),
      PopupMenuButton<String>(tooltip: 'Risk settings', icon: const Icon(Icons.tune),
        onSelected: (k) => ask(k, 'Number', (v) {
          final n = double.tryParse(v);
          if (n == null || n <= 0) return;
          setState(() {
            if (k == 'Capital') Cfg.capital = n;
            if (k == 'Risk % per trade') Cfg.riskPct = min(n, 2);
            if (k == 'Reward to risk') Cfg.rr = n;
            if (k == 'ATR stop multiple') Cfg.atrMult = n;
          });
        }),
        itemBuilder: (_) => [for (final k in ['Capital', 'Risk % per trade', 'Reward to risk', 'ATR stop multiple']) PopupMenuItem(value: k, child: Text(k))]),
    ]),
    floatingActionButton: FloatingActionButton.extended(
      icon: const Icon(Icons.add), label: const Text('Add stock'),
      onPressed: () => ask('Add stock', 'TATASTEEL.NS or 500470.BO', (v) { final s = v.toUpperCase(); if (!syms.contains(s)) { syms.add(s); load(s); } })),
    body: ListView(padding: const EdgeInsets.only(bottom: 90), children: [
      const Padding(padding: EdgeInsets.all(12), child: Text(warning)),
      if (busy) const LinearProgressIndicator(),
      SwitchListTile(title: const Text('Show buy setups only'), value: onlyBuy, onChanged: (v) => setState(() => onlyBuy = v)),
      for (final s in syms) if (got[s] != null && (!onlyBuy || hits(got[s]!).isNotEmpty)) tile(s, got[s]!),
      for (final e in errors.entries) ListTile(title: Text(e.key), subtitle: Text(e.value)),
    ]));

  Widget tile(String s, Engine e) {
    final h = hits(e), x = e.b.last;
    return Card(child: ListTile(
      title: Text(s), subtitle: Text('${f(x.c)} on ${x.d.day}/${x.d.month}/${x.d.year}\n${h.isEmpty ? "No setup today" : h.map((i) => strategies[i]).join(", ")}'),
      isThreeLine: true,
      trailing: Chip(label: Text(h.isEmpty ? 'Wait' : 'Buy setup'), backgroundColor: h.isEmpty ? null : Colors.green.withOpacity(.3)),
      onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(s, e)))));
  }
}

class Detail extends StatelessWidget {
  final String s; final Engine e;
  const Detail(this.s, this.e, {super.key});
  @override Widget build(BuildContext context) {
    final i = e.b.length - 1, d = e.zone(i), u = e.zone(i, demand: false);
    Sig? sig; for (var k = 0; k < 3; k++) { sig ??= e.signal(i, k); }
    final levels = <(String, double, Color)>[
      if (u != null) ('Supply top', u.hi, Colors.red), if (u != null) ('Supply low', u.lo, Colors.red),
      if (d != null) ('Demand top', d.hi, Colors.green), if (d != null) ('Demand low', d.lo, Colors.green),
      if (sig != null) ('Target', sig.target, Colors.blue), if (sig != null) ('Entry', sig.entry, Colors.orange),
      if (sig != null) ('Stop', sig.stop, Colors.purple),
    ];
    final qty = sig == null ? 0 : min(Cfg.capital * Cfg.riskPct / 100 / (sig.entry - sig.stop), Cfg.capital / sig.entry).floor();
    return Scaffold(appBar: AppBar(title: Text(s)), body: ListView(padding: const EdgeInsets.all(12), children: [
      SizedBox(height: 320, child: CustomPaint(size: Size.infinite, painter: Chart(e.b.sublist(e.b.length - 70), levels, Theme.of(context).colorScheme.onSurface))),
      for (final l in levels) ListTile(dense: true, leading: Icon(Icons.horizontal_rule, color: l.$3), title: Text(l.$1), trailing: Text(f(l.$2))),
      Text(sig == null ? 'No entry today. Wait for a setup.' : 'Max quantity: $qty shares (${Cfg.riskPct}% risk). Gaps can cause bigger losses.'),
      const SizedBox(height: 16),
      const Text('Past results on this stock (up to 5 years)'),
      for (var k = 0; k < 3; k++) Builder(builder: (_) {
        final t = e.backtest(k);
        return ListTile(title: Text(strategies[k]), subtitle: Text(t.n == 0 ? 'No trades' :
          '${t.n} trades, ${(100 * t.wins / t.n).round()}% won, average ${(t.r / t.n).toStringAsFixed(2)}R, worst fall ${t.dd.toStringAsFixed(1)}R${t.n < 30 ? "\nToo few trades to trust" : ""}'));
      }),
      const Text(warning),
    ]));
  }
}

class Chart extends CustomPainter {
  final List<Bar> b; final List<(String, double, Color)> levels; final Color ink;
  Chart(this.b, this.levels, this.ink);
  @override void paint(Canvas c, Size s) {
    final all = [for (final x in b) ...[x.h, x.l], for (final l in levels) l.$2];
    final hi = all.reduce(max), lo = all.reduce(min), w = (s.width - 70) / b.length;
    double y(double v) => 8 + (hi - v) / max(hi - lo, .01) * (s.height - 16);
    void label(double v, Color col) => (TextPainter(text: TextSpan(text: v.toStringAsFixed(1), style: TextStyle(color: col, fontSize: 11)), textDirection: TextDirection.ltr)..layout()).paint(c, Offset(s.width - 66, y(v) - 7));
    for (var i = 0; i < b.length; i++) {
      final x = b[i], p = Paint()..color = x.c >= x.o ? Colors.green : Colors.red, m = i * w + w / 2;
      c.drawLine(Offset(m, y(x.h)), Offset(m, y(x.l)), p);
      c.drawRect(Rect.fromLTRB(m - w * .35, y(max(x.o, x.c)), m + w * .35, y(min(x.o, x.c)) + 1), p);
    }
    for (final l in levels) {
      c.drawLine(Offset(0, y(l.$2)), Offset(s.width - 70, y(l.$2)), Paint()..color = l.$3..strokeWidth = 1.5);
      label(l.$2, l.$3);
    }
    label(b.last.c, ink);
  }
  @override bool shouldRepaint(Chart old) => true;
}
