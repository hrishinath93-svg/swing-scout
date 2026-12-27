import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'engine.dart';

// Size groups are approximate; AMFI revises them every six months.
const universe = {
  'Large': 'RELIANCE HDFCBANK ICICIBANK INFY TCS SBIN BHARTIARTL LT ITC SUNPHARMA AXISBANK MARUTI',
  'Mid': 'PERSISTENT COFORGE FEDERALBNK AUROPHARMA CUMMINSIND LUPIN VOLTAS MPHASIS ASHOKLEY PAGEIND',
  'Small': 'CDSL CYIENT RBLBANK CASTROLIND IEX SONATSOFTW CEATLTD KEC BSOFT CESC',
};
const themes = {
  'Ocean': (Color(0xFF0B63CE), Brightness.light),
  'Emerald': (Color(0xFF00875A), Brightness.light),
  'Midnight': (Color(0xFF7C8CFF), Brightness.dark),
  'Sunset': (Color(0xFFE8590C), Brightness.dark),
};
const colors = {'BUY': Color(0xFF12A150), 'HOLD': Color(0xFFD99000), 'SELL': Color(0xFFE5484D)};
const note = 'Rule-based research, not investment advice. No signal is guaranteed. Data may be delayed or wrong.';
final theme = ValueNotifier('Ocean');
late SharedPreferences prefs;
String money(double v) => '₹${v.toStringAsFixed(2)}';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  prefs = await SharedPreferences.getInstance();
  theme.value = prefs.getString('theme') ?? 'Ocean';
  Cfg.capital = prefs.getDouble('Capital') ?? Cfg.capital;
  Cfg.risk = prefs.getDouble('Risk %') ?? Cfg.risk;
  Cfg.rr = prefs.getDouble('Reward : risk') ?? Cfg.rr;
  Cfg.atrMult = prefs.getDouble('ATR stop') ?? Cfg.atrMult;
  runApp(ValueListenableBuilder(valueListenable: theme, builder: (_, t, __) => MaterialApp(
      debugShowCheckedModeBanner: false, title: 'Swing Scout',
      theme: ThemeData(useMaterial3: true, colorScheme: ColorScheme.fromSeed(seedColor: themes[t]!.$1, brightness: themes[t]!.$2)),
      home: const Shell())));
}

class Stock {
  final String sym, cap; final Engine e; Result r;
  Stock(this.sym, this.cap, this.e, this.r);
  double get change => (e.b.last.c / e.b[e.b.length - 2].c - 1) * 100;
}

class Shell extends StatefulWidget { const Shell({super.key}); @override State<Shell> createState() => _Shell(); }

class _Shell extends State<Shell> {
  int tab = 0, failed = 0; bool busy = false; bool? marketOk;
  String cap = 'All', action = 'BUY', query = '';
  final stocks = <String, Stock>{};
  Map<String, dynamic> holds = jsonDecode(prefs.getString('holds') ?? '{}');

  @override void initState() { super.initState(); scan(); }

  Future<void> scan() async {
    if (busy) return;
    setState(() { busy = true; failed = 0; stocks.clear(); });
    try {
      final n = Engine(await fetchDaily('^NSEI'));
      marketOk = n.b.last.c > n.e50.last;
    } catch (_) { marketOk = null; }
    final all = [for (final g in universe.entries) for (final s in g.value.split(' ')) (s, g.key)];
    for (var i = 0; i < all.length; i += 5) {
      await Future.wait(all.skip(i).take(5).map((a) async {
        try {
          final e = Engine(await fetchDaily('${a.$1}.NS'));
          if (e.b.length < 220) throw 'short';
          stocks[a.$1] = Stock(a.$1, a.$2, e, e.at(e.b.length - 1, marketOk: marketOk ?? false));
        } catch (_) { failed++; }
      }));
      if (!mounted) return;
      setState(() {});
    }
    setState(() => busy = false);
  }

  List<Stock> list(String a) => stocks.values.where((s) => s.r.action == a && (cap == 'All' || s.cap == cap) && s.sym.contains(query)).toList()
    ..sort((x, y) => y.r.score.compareTo(x.r.score));

  Widget badge(String a) => Container(padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(color: colors[a], borderRadius: BorderRadius.circular(20)),
      child: Text(a, style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold)));

  Widget card(Stock s) => Card(child: ListTile(
      leading: CircleAvatar(backgroundColor: colors[s.r.action]!.withOpacity(.2), child: Text('${s.r.score}')),
      title: Text(s.sym, style: const TextStyle(fontWeight: FontWeight.bold)),
      subtitle: Text('${s.cap} cap, ${money(s.e.b.last.c)} (${s.change.toStringAsFixed(2)}%)'),
      trailing: badge(s.r.action), onTap: () => open(s)));

  void open(Stock s) => Navigator.push(context, MaterialPageRoute(builder: (_) => Detail(s, holds[s.sym], (h) {
        setState(() => h == null ? holds.remove(s.sym) : holds[s.sym] = h);
        prefs.setString('holds', jsonEncode(holds));
      })));

  Widget dashboard() {
    final c = Theme.of(context).colorScheme;
    final picks = list('BUY').take(5).toList();
    return ListView(padding: const EdgeInsets.all(12), children: [
      Container(padding: const EdgeInsets.all(20), decoration: BoxDecoration(borderRadius: BorderRadius.circular(24),
          gradient: LinearGradient(colors: [c.primary, c.tertiary])),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(marketOk == null ? 'Market trend unavailable' : marketOk! ? 'Market is in an uptrend' : 'Market is weak',
              style: TextStyle(color: c.onPrimary, fontSize: 24, fontWeight: FontWeight.bold)),
          Text(marketOk == true ? 'Nifty is above its 50 EMA. Buy signals are on.' : 'Buy signals are paused to protect capital.', style: TextStyle(color: c.onPrimary)),
          Text('${stocks.length} stocks scanned, $failed failed', style: TextStyle(color: c.onPrimary)),
        ])),
      const SizedBox(height: 8),
      Row(children: [for (final a in colors.keys) Expanded(child: Card(color: colors[a]!.withOpacity(.15), child: InkWell(
          onTap: () => setState(() { action = a; tab = 1; }),
          child: Padding(padding: const EdgeInsets.all(16), child: Column(children: [
            Text('${list(a).length}', style: TextStyle(fontSize: 30, fontWeight: FontWeight.bold, color: colors[a])), Text(a)])))))]),
      const Padding(padding: EdgeInsets.all(8), child: Text('Top buy setups', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
      if (picks.isEmpty) const ListTile(title: Text('No stock passes every buy rule now. Waiting is a valid choice.')),
      ...picks.map(card),
      const Padding(padding: EdgeInsets.all(8), child: Text(note)),
    ]);
  }

  Widget signals() => Column(children: [
        Padding(padding: const EdgeInsets.all(8), child: TextField(
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search), hintText: 'Search symbol', border: OutlineInputBorder()),
            onChanged: (v) => setState(() => query = v.toUpperCase()))),
        SegmentedButton<String>(segments: [for (final a in colors.keys) ButtonSegment(value: a, label: Text('$a ${list(a).length}'))],
            selected: {action}, onSelectionChanged: (v) => setState(() => action = v.first)),
        Wrap(spacing: 6, children: [for (final k in ['All', ...universe.keys]) ChoiceChip(label: Text(k), selected: cap == k, onSelected: (_) => setState(() => cap = k))]),
        Expanded(child: ListView(children: list(action).map(card).toList())),
      ]);

  Widget portfolio() => ListView(padding: const EdgeInsets.all(12), children: [
        if (holds.isEmpty) const ListTile(title: Text('No holdings yet'), subtitle: Text('Open a stock and tap "I bought this" to get exit alerts here.')),
        for (final h in holds.entries) if (stocks[h.key] != null) Builder(builder: (_) {
          final s = stocks[h.key]!, p = s.e.b.last.c, v = h.value;
          final buy = (v['buy'] as num).toDouble(), stop = (v['stop'] as num).toDouble(), target = (v['target'] as num).toDouble();
          final why = p <= stop ? 'Stop-loss hit' : p >= target ? 'Target reached' : s.r.action == 'SELL' ? s.r.reasons.first : null;
          return Card(child: ListTile(title: Text('${s.sym}  ${((p / buy - 1) * 100).toStringAsFixed(2)}%'),
              subtitle: Text('${why ?? "Trend rules still intact"}\nBought ${money(buy)}, stop ${money(stop)}, target ${money(target)}'),
              trailing: badge(why == null ? 'HOLD' : 'SELL'), onTap: () => open(s)));
        }),
      ]);

  Widget settings() => ListView(padding: const EdgeInsets.all(16), children: [
        const Text('Theme'),
        Wrap(spacing: 8, children: [for (final t in themes.keys) ChoiceChip(label: Text(t), avatar: CircleAvatar(backgroundColor: themes[t]!.$1),
            selected: theme.value == t, onSelected: (_) { theme.value = t; prefs.setString('theme', t); })]),
        for (final f in <(String, double, double, double, void Function(double))>[
          ('Capital', Cfg.capital, 10000, 2000000, (v) => Cfg.capital = v),
          ('Risk %', Cfg.risk, .25, 2, (v) => Cfg.risk = v),
          ('Reward : risk', Cfg.rr, 1.5, 4, (v) => Cfg.rr = v),
          ('ATR stop', Cfg.atrMult, 1, 3, (v) => Cfg.atrMult = v),
        ]) ...[
          Text('${f.$1}: ${f.$2.toStringAsFixed(f.$1 == "Capital" ? 0 : 2)}'),
          Slider(value: f.$2.clamp(f.$3, f.$4), min: f.$3, max: f.$4, onChanged: (v) { setState(() => f.$5(v)); prefs.setDouble(f.$1, v); }, onChangeEnd: (_) => scan()),
        ],
        const Text(note),
      ]);

  @override Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Swing Scout'), actions: [IconButton(tooltip: 'Scan again', onPressed: busy ? null : scan, icon: const Icon(Icons.refresh))]),
        body: Column(children: [if (busy) const LinearProgressIndicator(), Expanded(child: [dashboard, signals, portfolio, settings][tab]())]),
        bottomNavigationBar: NavigationBar(selectedIndex: tab, onDestinationSelected: (i) => setState(() => tab = i), destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard), label: 'Dashboard'),
          NavigationDestination(icon: Icon(Icons.swap_vert), label: 'Signals'),
          NavigationDestination(icon: Icon(Icons.work), label: 'Portfolio'),
          NavigationDestination(icon: Icon(Icons.settings), label: 'Settings'),
        ]),
      );
}

class Detail extends StatelessWidget {
  final Stock s; final dynamic held; final void Function(Map<String, double>?) save;
  const Detail(this.s, this.held, this.save, {super.key});
  @override Widget build(BuildContext context) {
    final r = s.r;
    final qty = max(0, min(Cfg.capital * Cfg.risk / 100 / (r.entry - r.stop), Cfg.capital / r.entry).floor());
    final levels = <(String, double, Color)>[
      if (r.supply != null) ...[('Supply top', r.supply!.hi, Colors.pink), ('Supply low', r.supply!.lo, Colors.pink)],
      if (r.demand != null) ...[('Demand top', r.demand!.hi, Colors.teal), ('Demand low', r.demand!.lo, Colors.teal)],
      if (r.action == 'BUY') ...[('Entry', r.entry, Colors.blue), ('Stop-loss', r.stop, Colors.red), ('Target', r.target, Colors.green)],
    ];
    Widget head(String t) => Padding(padding: const EdgeInsets.only(top: 16), child: Text(t, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)));
    return Scaffold(
      appBar: AppBar(title: Text('${s.sym}: ${r.action}')),
      floatingActionButton: FloatingActionButton.extended(
          label: Text(held == null ? 'I bought this' : 'Remove holding'),
          onPressed: () { save(held == null ? {'buy': r.entry, 'stop': r.stop, 'target': r.target} : null); Navigator.pop(context); }),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 12, 12, 90), children: [
        SizedBox(height: 300, child: CustomPaint(size: Size.infinite, painter: Chart(s.e, levels))),
        const Text('Last 70 days. Orange line: 20 EMA. Purple line: 50 EMA.'),
        for (final l in levels) Row(children: [Icon(Icons.remove, color: l.$3), Expanded(child: Text(l.$1)), Text(money(l.$2))]),
        head('Why ${r.action}'),
        for (final w in r.reasons) Text(w),
        head('Score ${r.score}/100'),
        for (final c in r.checks) ListTile(dense: true, leading: Icon(c.ok ? Icons.check_circle : Icons.cancel, color: c.ok ? Colors.green : Colors.red),
            title: Text(c.name), subtitle: Text(c.detail), trailing: Text('${c.ok ? c.points : 0}/${c.points}')),
        if (r.action == 'BUY') ...[head('Trade size'), Text('Up to $qty shares, about ${money(qty * r.entry)}. Recheck the price before ordering; a gap can increase the loss.')],
        head('Past results (up to 5 years)'),
        Text(s.e.history()),
        const Text('Excludes the Nifty filter.'),
        head('Please note'), const Text(note),
      ]),
    );
  }
}

class Chart extends CustomPainter {
  final Engine e; final List<(String, double, Color)> levels;
  Chart(this.e, this.levels);
  @override void paint(Canvas c, Size s) {
    final from = e.b.length - 70, b = e.b.sublist(from);
    final all = [for (final x in b) ...[x.h, x.l], for (final l in levels) l.$2];
    final hi = all.reduce(max), lo = all.reduce(min), w = (s.width - 60) / b.length;
    double y(double v) => 8 + (hi - v) / max(hi - lo, .01) * (s.height - 16);
    for (var i = 0; i < b.length; i++) {
      final x = b[i], p = Paint()..color = x.c >= x.o ? Colors.green : Colors.red, m = i * w + w / 2;
      c.drawLine(Offset(m, y(x.h)), Offset(m, y(x.l)), p);
      c.drawRect(Rect.fromLTRB(m - w * .35, y(max(x.o, x.c)), m + w * .35, y(min(x.o, x.c)) + 1), p);
      if (i > 0) {
        for (final a in [(e.e20, Colors.orange), (e.e50, Colors.purple)]) {
          final v0 = a.$1[from + i - 1].clamp(lo, hi), v1 = a.$1[from + i].clamp(lo, hi);
          c.drawLine(Offset(m - w, y(v0)), Offset(m, y(v1)), Paint()..color = a.$2..strokeWidth = 1.5);
        }
      }
    }
    for (final l in levels) {
      c.drawLine(Offset(0, y(l.$2)), Offset(s.width - 60, y(l.$2)), Paint()..color = l.$3..strokeWidth = 1.2);
      (TextPainter(text: TextSpan(text: l.$2.toStringAsFixed(1), style: TextStyle(color: l.$3, fontSize: 10)), textDirection: TextDirection.ltr)..layout())
          .paint(c, Offset(s.width - 56, y(l.$2) - 6));
    }
  }
  @override bool shouldRepaint(Chart old) => true;
}
