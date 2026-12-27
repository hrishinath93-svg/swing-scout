import 'dart:math';
import 'package:flutter/material.dart';
import 'engine.dart';

class PriceChart extends StatefulWidget {
  final Engine e; final List<(String, double, Color)> levels;
  const PriceChart(this.e, this.levels, {super.key});
  @override State<PriceChart> createState() => _PC();
}
class _PC extends State<PriceChart> {
  int days = 66; int? pick;
  @override Widget build(BuildContext context) {
    final b = widget.e.b, n = min(days, b.length), from = b.length - n;
    final x = b[from + min(pick ?? n - 1, n - 1)];
    return Column(children: [
      Wrap(spacing: 6, children: [for (final r in {'1M': 22, '3M': 66, '6M': 132, '1Y': 250}.entries)
        ChoiceChip(label: Text(r.key), selected: days == r.value, onSelected: (_) => setState(() { days = r.value; pick = null; }))]),
      Text('${x.d.day}/${x.d.month}/${x.d.year}  O ${x.o.toStringAsFixed(1)}  H ${x.h.toStringAsFixed(1)}  L ${x.l.toStringAsFixed(1)}  C ${x.c.toStringAsFixed(1)}'),
      LayoutBuilder(builder: (_, box) {
        void sel(Offset p) => setState(() => pick = (p.dx / ((box.maxWidth - 58) / n)).floor().clamp(0, n - 1));
        return GestureDetector(onTapDown: (d) => sel(d.localPosition), onHorizontalDragUpdate: (d) => sel(d.localPosition),
          child: CustomPaint(size: Size(box.maxWidth, 360), painter: _Paint(widget.e, widget.levels, from, pick, Theme.of(context).colorScheme.onSurface)));
      }),
    ]);
  }
}
class _Paint extends CustomPainter {
  final Engine e; final List<(String, double, Color)> levels; final int from; final int? pick; final Color ink;
  _Paint(this.e, this.levels, this.from, this.pick, this.ink);
  @override void paint(Canvas c, Size s) {
    final b = e.b.sublist(from), right = s.width - 58, w = right / b.length, ph = s.height - 80;
    final all = [for (final x in b) ...[x.h, x.l], for (final l in levels) l.$2];
    final top = all.reduce(max) * 1.01, bot = all.reduce(min) * .99, vmax = max(1.0, b.map((x) => x.v).reduce(max));
    double y(double v) => (top - v) / max(top - bot, .01) * ph;
    void text(String t, Offset o, Color col, [Color? bg]) => (TextPainter(text: TextSpan(text: t, style: TextStyle(color: col, fontSize: 10, backgroundColor: bg)), textDirection: TextDirection.ltr)..layout()).paint(c, o);
    for (var i = 0; i <= 5; i++) {
      final v = bot + (top - bot) * i / 5;
      c.drawLine(Offset(0, y(v)), Offset(right, y(v)), Paint()..color = ink.withOpacity(.12));
      text(v.toStringAsFixed(1), Offset(right + 4, y(v) - 6), ink);
    }
    for (final z in ['Supply', 'Demand']) {
      final l = levels.where((l) => l.$1.startsWith(z)).toList();
      if (l.length == 2) c.drawRect(Rect.fromLTRB(0, y(l[0].$2), right, y(l[1].$2)), Paint()..color = l[0].$3.withOpacity(.15));
    }
    for (var i = 0; i < b.length; i++) {
      final x = b[i], col = x.c >= x.o ? const Color(0xFF089981) : const Color(0xFFF23645), m = i * w + w / 2, p = Paint()..color = col;
      c.drawLine(Offset(m, y(x.h)), Offset(m, y(x.l)), p);
      c.drawRect(Rect.fromLTRB(m - w * .35, y(max(x.o, x.c)), m + w * .35, y(min(x.o, x.c)) + 1), p);
      c.drawRect(Rect.fromLTRB(m - w * .35, s.height - 16 - x.v / vmax * 54, m + w * .35, s.height - 16), Paint()..color = col.withOpacity(.4));
      if (i > 0) {
        for (final a in [(e.e20, Colors.orange), (e.e50, Colors.purple)]) {
          c.drawLine(Offset(m - w, y(a.$1[from + i - 1].clamp(bot, top))), Offset(m, y(a.$1[from + i].clamp(bot, top))), Paint()..color = a.$2..strokeWidth = 1.5);
        }
      }
    }
    for (final l in levels) {
      c.drawLine(Offset(0, y(l.$2)), Offset(right, y(l.$2)), Paint()..color = l.$3..strokeWidth = 1.2);
      text('${l.$1} ${l.$2.toStringAsFixed(1)}', Offset(4, y(l.$2) - 12), l.$3);
    }
    text(b.last.c.toStringAsFixed(1), Offset(right + 2, y(b.last.c) - 6), Colors.white, Colors.blue);
    for (final i in [0, b.length ~/ 2, b.length - 6]) {
      if (i >= 0) text('${b[i].d.day}/${b[i].d.month}/${b[i].d.year % 100}', Offset(i * w, s.height - 12), ink);
    }
    if (pick != null && pick! < b.length) c.drawLine(Offset(pick! * w + w / 2, 0), Offset(pick! * w + w / 2, s.height - 16), Paint()..color = ink);
  }
  @override bool shouldRepaint(_Paint o) => true;
}
