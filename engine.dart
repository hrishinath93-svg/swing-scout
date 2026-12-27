import 'dart:convert';
import 'dart:math';
import 'package:http/http.dart' as http;

class Bar {
  final DateTime d; final double o, h, l, c, v;
  Bar(this.d, this.o, this.h, this.l, this.c, this.v);
}

/// Unofficial Yahoo feed (.NS = NSE, .BO = BSE). Replace with a licensed API if needed.
Future<List<Bar>> fetchDaily(String s) async {
  final r = await http.get(Uri.https('query1.finance.yahoo.com', '/v8/finance/chart/$s',
      {'range': '5y', 'interval': '1d'}), headers: {'User-Agent': 'Mozilla/5.0'}).timeout(const Duration(seconds: 20));
  if (r.statusCode != 200) throw 'No data (${r.statusCode})';
  final j = jsonDecode(r.body)['chart']['result'][0];
  final t = j['timestamp'] as List, q = j['indicators']['quote'][0];
  final out = <Bar>[];
  for (var i = 0; i < t.length; i++) {
    final x = ['open', 'high', 'low', 'close', 'volume'].map((k) => (q[k][i] as num?)?.toDouble()).toList();
    if (x.contains(null)) continue;
    out.add(Bar(DateTime.fromMillisecondsSinceEpoch(t[i] * 1000), x[0]!, x[1]!, x[2]!, x[3]!, x[4]!));
  }
  final ist = DateTime.now().toUtc().add(const Duration(minutes: 330));
  if (out.isNotEmpty && out.last.d.toUtc().add(const Duration(minutes: 330)).day == ist.day &&
      ist.hour * 60 + ist.minute < 940) out.removeLast(); // unfinished candle
  return out;
}

class Cfg { static double capital = 100000, risk = 1, rr = 2, atrMult = 1.5; }
class Zone { final double lo, hi; Zone(this.lo, this.hi); }
class Check { final String name, detail; final bool ok; final int points; Check(this.name, this.ok, this.points, this.detail); }
class Result {
  final String action, setup; final int score; final double entry, stop, target;
  final Zone? demand, supply; final List<Check> checks; final List<String> reasons;
  Result(this.action, this.setup, this.score, this.entry, this.stop, this.target, this.demand, this.supply, this.checks, this.reasons);
}

class Engine {
  final List<Bar> b;
  late final List<double> e20 = ema(20), e50 = ema(50), e200 = ema(200), atr = _atr(), rsi = _rsi();
  Engine(this.b);
  List<double> ema(int n) { var p = b.first.c; return b.map((x) => p += (x.c - p) * 2 / (n + 1)).toList(); }
  List<double> _atr() {
    var p = b.first.h - b.first.l;
    return List.generate(b.length, (i) {
      final pc = b[max(0, i - 1)].c;
      return p += ([b[i].h - b[i].l, (b[i].h - pc).abs(), (b[i].l - pc).abs()].reduce(max) - p) / 14;
    });
  }
  List<double> _rsi() {
    var g = 0.0, l = 0.0;
    return List.generate(b.length, (i) {
      final ch = i == 0 ? 0.0 : b[i].c - b[i - 1].c;
      g += (max(ch, 0) - g) / 14; l += (max(-ch, 0) - l) / 14;
      return g + l == 0 ? 50 : 100 * g / (g + l);
    });
  }
  double macd(int i) => _e12[i] - _e26[i];
  late final List<double> _e12 = ema(12), _e26 = ema(26), _sig = _signalLine();
  List<double> _signalLine() { var p = 0.0; return List.generate(b.length, (i) => p += (macd(i) - p) * .2); }
  /// Small base candle, then a strong move away, not broken since.
  Zone? zone(int i, bool demand) {
    final s = demand ? 1 : -1;
    for (var j = i - 3; j > max(14, i - 80); j--) {
      final base = b[j], out = b[j + 1];
      if ((base.c - base.o).abs() > .5 * atr[j] || s * (out.c - out.o) < 1.2 * atr[j]) continue;
      var ok = true;
      for (var k = j + 2; k <= i && ok; k++) ok = demand ? b[k].c >= base.l : b[k].c <= base.h;
      if (ok) return Zone(base.l, base.h);
    }
    return null;
  }
  Result at(int i, {bool marketOk = true}) {
    final x = b[i], d = zone(i, true), u = zone(i, false);
    final prev = b.sublist(i - 20, i);
    final high = prev.map((e) => e.h).reduce(max), vol = prev.fold(0.0, (a, e) => a + e.v) / 20;
    var setup = '';
    var stop = x.c - Cfg.atrMult * atr[i];
    if (d != null && x.l <= d.hi && x.c > x.o && x.c > d.lo) { setup = 'Demand zone bounce'; stop = d.lo - .2 * atr[i]; }
    else if (e20[i] > e50[i] && x.l <= e20[i] && x.c > e20[i] && x.c > x.o) setup = 'Pullback to 20 EMA';
    else if (x.c > high && x.v > 1.5 * vol) setup = '20-day breakout';
    else if (macd(i) > _sig[i] && macd(i - 1) <= _sig[i - 1] && x.c > e50[i]) setup = 'MACD crossover';
    final target = x.c + Cfg.rr * (x.c - stop);
    final clear = u == null || u.lo >= target || u.hi < x.c;
    final checks = [
      Check('Long-term trend', x.c > e200[i], 20, 'Close above 200 EMA'),
      Check('Short-term trend', e20[i] > e50[i], 20, '20 EMA above 50 EMA'),
      Check('Momentum', rsi[i] >= 45 && rsi[i] <= 68, 15, 'RSI ${rsi[i].round()} (healthy: 45 to 68)'),
      Check('Volume', x.v > vol && x.c > x.o, 10, 'Up day on above-average volume'),
      Check('Entry setup', setup.isNotEmpty, 25, setup.isEmpty ? 'No setup on the last candle' : setup),
      Check('Room to target', clear, 10, 'No supply zone before target'),
    ];
    final score = checks.fold(0, (a, c) => a + (c.ok ? c.points : 0));
    final sell = <String>[
      if (x.c < e50[i] && e20[i] < e50[i]) 'Downtrend: price below 50 EMA and 20 EMA below 50 EMA',
      if (d != null && x.c < d.lo) 'Closed below demand zone',
      if (rsi[i] > 78) 'Overheated: RSI above 78, consider booking profit',
    ];
    final buy = sell.isEmpty && setup.isNotEmpty && clear && score >= 70 && x.c > e200[i] && marketOk;
    final why = sell.isNotEmpty ? sell : buy ? ['$setup with score $score/100'] : [
      if (!marketOk) 'Nifty is below its 50 EMA, so new buys are paused',
      for (final c in checks) if (!c.ok) 'Missing: ${c.detail}',
    ];
    return Result(buy ? 'BUY' : sell.isNotEmpty ? 'SELL' : 'HOLD', setup, score, x.c, stop, target, d, u, checks, why);
  }
  /// Buy next open; exit at stop, target or day 20; 0.2% cost.
  String history() {
    var n = 0, w = 0; var sum = 0.0;
    for (var i = 200; i < b.length - 21; i++) {
      final s = at(i);
      if (s.action != 'BUY') continue;
      final e = b[i + 1].o;
      if (e <= s.stop || e >= s.target) continue;
      var k = i + 1; double? out;
      for (; k <= i + 20; k++) {
        if (b[k].l <= s.stop) { out = min(b[k].o, s.stop); break; }
        if (b[k].h >= s.target) { out = max(b[k].o, s.target); break; }
      }
      if (out == null) { k = i + 20; out = b[k].c; }
      final r = (out - e - e * .002) / (e - s.stop);
      n++; sum += r; if (r > 0) w++;
      i = k - 1;
    }
    if (n == 0) return 'No past BUY trades on this stock.';
    return '$n trades, ${(100 * w / n).round()}% won, average ${(sum / n).toStringAsFixed(2)}R per trade.${n < 30 ? ' Too few trades to rely on.' : ''}';
  }
}
