import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'bridge_logic.dart';
import 'bridge_texts.dart';
import 'free_paint.dart';
import 'free_view.dart';

/// Köprü Ustası oyunu: düğümden sürükleyerek çubuk kur, malzemeyi alttaki
/// düğmelerden seç, "Sına" ile aracı geçir. Sınamada çubuklar gerilmeye göre
/// yeşil→sarı→kırmızı boyanır; kopan çubuk kırmızı-siyah kalır.
class BridgeGame extends FreeGame {
  late BridgeSim sim;
  int mat = 0;
  BPt? sel;
  BPt? _down;
  bool _downOnNode = false;
  Offset _cursor = Offset.zero;
  bool _dragging = false;

  /// Sınama: null düzenleme; aksi halde sonuç ve canlandırma zamanı.
  BridgeResult? res;
  double _anim = 0;
  String note = '';
  bool _passed = false;
  int _hintMember = -1;
  double _hintT = 0;

  BridgeGame(super.lv) {
    sim = BridgeSim(lv);
    note = 'kb_tip';
  }

  @override
  bool get won => _passed && res == null;

  @override
  bool get busy => res != null;

  @override
  String status(String lang) => '${kbt(lang, 'kb_budget')}: ${sim.cost} / ${sim.budget}';

  // ---- yerleşim: dünya birimi -> ekran
  double _cs = 20;
  Offset _o = Offset.zero;
  static const _bar = 64.0;

  void _layout() {
    final wu = sim.w + 3.0, hu = sim.height + 6.0;
    final h = math.max(100.0, size.height - _bar - 30);
    _cs = math.min(size.width / wu, h / hu);
    _o = Offset((size.width - _cs * sim.w) / 2, 30 + (h - _cs * hu) / 2 + (sim.height + 1.2) * _cs);
  }

  Offset _px(BPt p) => _o + Offset(p.x * _cs, p.y * _cs);
  Offset _pxd(double x, double y) => _o + Offset(x * _cs, y * _cs);

  BPt _nearest(Offset p) {
    final x = ((p.dx - _o.dx) / _cs).round(), y = ((p.dy - _o.dy) / _cs).round();
    return BPt(x, y);
  }

  bool _near(Offset p, BPt q) => (p - _px(q)).distance <= _cs * 0.45;

  // ---- alt çubuk düğmeleri
  List<Rect> get _buttons {
    final y = size.height - _bar + 8;
    final bw = math.min(110.0, (size.width - 50) / 4);
    final total = bw * 4 + 30;
    final x0 = (size.width - total) / 2;
    return [for (var i = 0; i < 4; i++) Rect.fromLTWH(x0 + i * (bw + 10), y, bw, _bar - 16)];
  }

  int _button(Offset p) {
    final b = _buttons;
    for (var i = 0; i < b.length; i++) {
      if (b[i].inflate(4).contains(p)) return i;
    }
    return -1;
  }

  void _startTest() {
    _hintMember = -1;
    if (sim.cost > sim.budget) {
      note = 'kb_over';
      return;
    }
    final r = sim.test();
    res = r;
    _anim = 0;
    note = r.ok ? '' : (r.reason == 'road' ? 'kb_noRoad' : (r.reason == 'unstable' ? 'kb_unstable' : 'kb_broke'));
    if (r.reason == 'road') res = null;
    bump('tests');
    moves++;
  }

  @override
  bool down(Offset p) {
    if (res != null) return false;
    _layout();
    final b = _button(p);
    if (b >= 0) {
      if (b < 3) {
        mat = b;
      } else {
        _startTest();
      }
      return true;
    }
    final q = _nearest(p);
    _down = q;
    _cursor = p;
    _dragging = false;
    _downOnNode = _near(p, q) && (sim.nodes.contains(q) || q == sel);
    return true;
  }

  @override
  bool move(Offset p) {
    if (_down == null) return false;
    _cursor = p;
    if ((p - _px(_down!)).distance > _cs * 0.5) _dragging = true;
    return true;
  }

  @override
  bool up(Offset p) {
    final d = _down;
    _down = null;
    if (d == null || res != null) return false;
    final end = _nearest(_cursor);
    if (_dragging && _downOnNode) {
      _dragging = false;
      if (end != d && _near(_cursor, end)) _add(d, end);
      return true;
    }
    _dragging = false;
    // Dokunma.
    final s = sel;
    if (s != null && d != s && _near(_cursor, d)) {
      if (_add(s, d)) return true;
    }
    if (_near(_cursor, d) && sim.nodes.contains(d)) {
      sel = sel == d ? null : d;
      return true;
    }
    final hit = _memberAt(_cursor);
    if (hit >= 0) {
      sim.members.removeAt(hit);
      sel = null;
      note = '';
      moves++;
      return true;
    }
    sel = null;
    return true;
  }

  bool _add(BPt a, BPt b) {
    final m = BMember(a, b, mat);
    if (!sim.canAdd(m)) {
      // Aynı çubuk varsa malzemesini değiştir.
      final i = sim.members.indexWhere((o) => o.same(m));
      if (i >= 0 && sim.members[i].mat != mat) {
        sim.members[i] = m;
        moves++;
        sel = b;
        return true;
      }
      return false;
    }
    sim.members.add(m);
    sel = b;
    note = '';
    _passed = false;
    moves++;
    bump('beams');
    return true;
  }

  int _memberAt(Offset p) {
    var best = -1;
    var bd = _cs * 0.22;
    for (var i = 0; i < sim.members.length; i++) {
      final m = sim.members[i];
      final a = _px(m.a), b = _px(m.b);
      final ab = b - a;
      final t = (((p - a).dx * ab.dx + (p - a).dy * ab.dy) / ab.distanceSquared).clamp(0.0, 1.0);
      final dist = (a + ab * t - p).distance;
      if (dist < bd) {
        bd = dist;
        best = i;
      }
    }
    return best;
  }

  @override
  bool step(double dt) {
    if (_hintT > 0) _hintT = math.max(0, _hintT - dt);
    final r = res;
    if (r == null) return _hintT > 0;
    _anim += dt;
    final dur = r.ok ? 3.2 : 1.0 + r.at * 2.2 + 1.6;
    if (_anim >= dur) {
      res = null;
      if (r.ok && sim.cost <= sim.budget) {
        _passed = true;
        moves++;
      }
    }
    return true;
  }

  @override
  bool hint() {
    final ref = [for (final m in (lv.data['ref'] as List? ?? const [])) BMember.fromList(m as List)];
    for (var i = 0; i < sim.members.length; i++) {
      final m = sim.members[i];
      if (!ref.any((o) => o.same(m) && o.mat == m.mat)) {
        sim.members.removeAt(i);
        moves++;
        return true;
      }
    }
    for (final m in ref) {
      if (!sim.members.any((o) => o.same(m))) {
        sim.members.add(m);
        _hintMember = sim.members.length - 1;
        _hintT = 1.6;
        moves++;
        return true;
      }
    }
    return false;
  }

  // ---- çizim
  static const _matCol = [Color(0xFF3A3F47), Color(0xFFB07A44), Color(0xFF7D93A8)];

  Color _stressCol(double r) {
    if (r < 0.5) return Color.lerp(const Color(0xFF43A047), const Color(0xFFF2C94C), r / 0.5)!;
    if (r < 1.0) return Color.lerp(const Color(0xFFF2C94C), const Color(0xFFE53935), (r - 0.5) / 0.5)!;
    return const Color(0xFFB71C1C);
  }

  @override
  void paint(Canvas c, Size size, FPalette p, double t) {
    this.size = size;
    _layout();
    final w = sim.w;
    // Gök ve nehir.
    final full = Offset.zero & size;
    c.drawRect(
        full,
        Paint()
          ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [
            Color(0xFF8CC8EB),
            Color(0xFFCFE9F5),
          ]).createShader(full));
    c.drawCircle(Offset(size.width * 0.85, 40), 18, Paint()..color = const Color(0xFFFFE08A));
    final riverTop = _pxd(0, 4.2).dy;
    c.drawRect(Rect.fromLTRB(0, riverTop, size.width, size.height - _bar), Paint()..color = const Color(0xFF3F7FB0));
    for (var k = 0; k < 6; k++) {
      final y = riverTop + 6 + k * 9.0;
      if (y > size.height - _bar - 4) break;
      c.drawLine(Offset(20.0 + k * 37 % 90, y), Offset(60.0 + k * 37 % 90, y), Paint()
        ..color = const Color(0x55FFFFFF)
        ..strokeWidth = 2);
    }
    // Yamaçlar.
    final rock = Paint()..color = const Color(0xFF8A6A4A);
    final grass = Paint()..color = const Color(0xFF6BA34A);
    final bottom = size.height - _bar;
    c.drawRect(Rect.fromLTRB(0, _px(const BPt(0, 0)).dy, _px(const BPt(0, 0)).dx, bottom), rock);
    c.drawRect(Rect.fromLTRB(_px(BPt(w, 0)).dx, _px(BPt(w, 0)).dy, size.width, bottom), rock);
    c.drawRect(Rect.fromLTRB(0, _px(const BPt(0, 0)).dy - 5, _px(const BPt(0, 0)).dx, _px(const BPt(0, 0)).dy), grass);
    c.drawRect(Rect.fromLTRB(_px(BPt(w, 0)).dx, _px(BPt(w, 0)).dy - 5, size.width, _px(BPt(w, 0)).dy), grass);
    final pil = lv.i('pillar', -1);
    if (pil > 0) {
      final top = _px(BPt(pil, lv.i('pt')));
      c.drawRect(Rect.fromLTRB(top.dx - _cs * 0.3, top.dy, top.dx + _cs * 0.3, bottom), Paint()..color = const Color(0xFF9A9388));
    }
    // Izgara noktaları.
    final dot = Paint()..color = const Color(0x5534495E);
    for (var x = 0; x <= w; x++) {
      for (var y = -sim.height; y <= 4; y++) {
        final q = BPt(x, y);
        if (sim.placeable(q)) c.drawCircle(_px(q), math.max(1.5, _cs * 0.06), dot);
      }
    }
    // Çubuklar.
    final r = res;
    List<double>? frame;
    var carAt = -1.0;
    if (r != null && r.frames.isNotEmpty) {
      final drive = r.ok ? 3.0 : 1.0 + r.at * 2.2;
      final f = (_anim / drive).clamp(0.0, 1.0);
      final fi = ((r.frames.length - 1) * f).floor();
      frame = r.frames[fi];
      carAt = r.ok ? f : math.min(f, r.at);
    }
    final brokenNow = r != null && !r.ok && r.broken >= 0 && carAt >= r.at - 1e-6;
    for (var i = 0; i < sim.members.length; i++) {
      final m = sim.members[i];
      final a = _px(m.a), b = _px(m.b);
      final thick = (m.mat == 0 ? 0.22 : (m.mat == 2 ? 0.16 : 0.13)) * _cs;
      Color col = _matCol[m.mat];
      final fr = frame;
      if (fr != null && i < fr.length) col = _stressCol(fr[i]);
      if (brokenNow && i == r.broken) {
        // Kopan çubuk: iki parçaya ayrılıp düşer.
        final drop = (_anim - (1.0 + r.at * 2.2)).clamp(0.0, 1.6) * _cs * 2;
        final mid = (a + b) / 2;
        final pa = Paint()
          ..color = const Color(0xFFB71C1C)
          ..strokeWidth = thick
          ..strokeCap = StrokeCap.round;
        c.drawLine(a, mid + Offset(-4, drop), pa);
        c.drawLine(mid + Offset(4, drop), b, pa);
        continue;
      }
      if (m.mat == 0) {
        c.drawLine(a, b, Paint()
          ..color = col
          ..strokeWidth = thick
          ..strokeCap = StrokeCap.round);
        dashLine(c, a, b, Paint()
          ..color = const Color(0xFFF2C94C)
          ..strokeWidth = math.max(1, thick * 0.15),
            dash: _cs * 0.18, gap: _cs * 0.14);
      } else {
        c.drawLine(a, b, Paint()
          ..color = col
          ..strokeWidth = thick
          ..strokeCap = StrokeCap.round);
        if (m.mat == 1 && frame == null) {
          c.drawLine(a, b, Paint()
            ..color = const Color(0x33000000)
            ..strokeWidth = thick * 0.25);
        }
      }
      if (i == _hintMember && _hintT > 0) {
        c.drawLine(a, b, Paint()
          ..color = const Color(0xAAFFFFFF)
          ..strokeWidth = thick * 1.8
          ..style = PaintingStyle.stroke);
      }
    }
    // Düğümler ve çapalar.
    for (final n in sim.nodes) {
      final anc = sim.anchors.contains(n);
      final o = _px(n);
      if (anc) {
        c.drawRect(Rect.fromCenter(center: o, width: _cs * 0.36, height: _cs * 0.36), Paint()..color = const Color(0xFFD9534F));
      } else {
        c.drawCircle(o, _cs * 0.13, Paint()..color = const Color(0xFFF4F1EA));
        c.drawCircle(o, _cs * 0.13, Paint()
          ..color = const Color(0xFF34495E)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.4);
      }
    }
    final s = sel;
    if (s != null && res == null) {
      c.drawCircle(_px(s), _cs * 0.3, Paint()
        ..color = const Color(0xFFF2994A)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
    // Sürükleme önizlemesi.
    final d = _down;
    if (d != null && _dragging && _downOnNode) {
      final e = _nearest(_cursor);
      final ok = sim.canAdd(BMember(d, e, mat));
      c.drawLine(_px(d), _px(e), Paint()
        ..color = (ok ? _matCol[mat] : const Color(0xFFE53935)).withValues(alpha: 0.6)
        ..strokeWidth = _cs * 0.14
        ..strokeCap = StrokeCap.round);
    }
    // Araç.
    if (carAt >= 0) _paintCar(c, carAt, r!);
    // Not satırı.
    final msg = note.isEmpty ? '' : kbt(p.lang, note);
    if (msg.isNotEmpty) {
      final rect = Rect.fromLTWH(12, 6, size.width - 24, 40);
      c.drawRRect(RRect.fromRectAndRadius(rect, const Radius.circular(10)), Paint()..color = const Color(0xE61B2A3A));
      freeText(c, msg, rect.center, 13, Colors.white, bold: true, maxWidth: size.width - 40);
    }
    _paintBar(c, p);
  }

  void _paintCar(Canvas c, double at, BridgeResult r) {
    final path = sim.roadPath();
    if (path == null) return;
    final lens = [for (final i in path) sim.members[i].length];
    final total = lens.fold(0.0, (a, b) => a + b);
    var dd = at * total;
    var seg = 0;
    while (seg < path.length - 1 && dd > lens[seg]) {
      dd -= lens[seg];
      seg++;
    }
    final m = sim.members[path[seg]];
    final left = m.a.x <= m.b.x ? m.a : m.b, right = left == m.a ? m.b : m.a;
    final tt = (dd / lens[seg]).clamp(0.0, 1.0);
    var pos = Offset.lerp(_px(left), _px(right), tt)!;
    final fall = !r.ok && _anim > 1.0 + r.at * 2.2 ? (_anim - (1.0 + r.at * 2.2)) : 0.0;
    pos += Offset(0, fall * fall * _cs * 3);
    final ang = math.atan2((right.y - left.y).toDouble(), (right.x - left.x).toDouble());
    c.save();
    c.translate(pos.dx, pos.dy);
    c.rotate(ang + fall * 0.8);
    final u = _cs * 0.9;
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(-u * 0.55, -u * 0.62, u * 0.75, u * 0.45), Radius.circular(u * 0.08)),
        Paint()..color = const Color(0xFFE76F51));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(u * 0.22, -u * 0.5, u * 0.33, u * 0.33), Radius.circular(u * 0.08)),
        Paint()..color = const Color(0xFF2A9D8F));
    c.drawRect(Rect.fromLTWH(u * 0.3, -u * 0.44, u * 0.18, u * 0.14), Paint()..color = const Color(0xFFBFE3F2));
    for (final x in [-0.35, 0.35]) {
      c.drawCircle(Offset(x * u, -u * 0.12), u * 0.13, Paint()..color = const Color(0xFF222222));
    }
    c.restore();
  }

  void _paintBar(Canvas c, FPalette p) {
    final bar = Rect.fromLTWH(0, size.height - _bar, size.width, _bar);
    c.drawRect(bar, Paint()..color = const Color(0xFF1F2A36));
    final b = _buttons;
    final labels = [kbt(p.lang, 'kb_road'), kbt(p.lang, 'kb_wood'), kbt(p.lang, 'kb_steel'), kbt(p.lang, 'kb_test')];
    for (var i = 0; i < 4; i++) {
      final on = i < 3 ? mat == i : false;
      final rr = RRect.fromRectAndRadius(b[i], const Radius.circular(12));
      final fill = i == 3 ? (sim.cost > sim.budget ? const Color(0xFF6B6B6B) : const Color(0xFFF2994A)) : (on ? _matCol[i] : const Color(0xFF2E3D4D));
      c.drawRRect(rr, Paint()..color = fill);
      if (on) {
        c.drawRRect(rr, Paint()
          ..color = const Color(0xFFF2C94C)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
      }
      if (i < 3) {
        c.drawLine(Offset(b[i].left + 12, b[i].top + 10), Offset(b[i].right - 12, b[i].top + 10), Paint()
          ..color = i == 0 ? const Color(0xFF888E96) : _matCol[i]
          ..strokeWidth = 5
          ..strokeCap = StrokeCap.round);
      }
      freeText(c, labels[i], b[i].center + Offset(0, i < 3 ? 6 : 0), 14, Colors.white, bold: true, maxWidth: b[i].width - 6);
    }
    // Bütçe çubuğu.
    final frac = (sim.cost / math.max(1, sim.budget)).clamp(0.0, 1.2);
    final track = Rect.fromLTWH(12, size.height - _bar - 6, size.width - 24, 4);
    c.drawRect(track, Paint()..color = const Color(0x55000000));
    c.drawRect(Rect.fromLTWH(track.left, track.top, track.width * math.min(1.0, frac), 4),
        Paint()..color = frac > 1 ? const Color(0xFFE53935) : const Color(0xFF43A047));
  }

  @override
  Map<String, Object?> save() => {
        'm': [for (final m in sim.members) m.toList()],
        'mat': mat,
        'ok': _passed,
      };

  @override
  void load(Map<String, Object?> j) {
    sim.members
      ..clear()
      ..addAll([for (final m in (j['m'] as List? ?? const [])) BMember.fromList(m as List)]);
    mat = (j['mat'] as num?)?.toInt() ?? 0;
    _passed = j['ok'] == true;
    res = null;
    sel = null;
  }
}
