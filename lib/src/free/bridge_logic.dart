import 'dart:math' as math;

import 'package:studio_core/core/rng.dart';

import 'free_core.dart';

/// Köprü Ustası: iki yamaç arasına kafes köprü kur. Düğümler tam sayılı
/// ızgara noktalarıdır; çubuklar yol, ahşap ya da çelik. Sınamada araç
/// yolu baştan sona geçer; her konumda kafesin doğrusal statik çözümü
/// (doğrudan rijitlik yöntemi) yapılır, çubuk kuvveti taşıma sınırını
/// aşarsa köprü yıkılır. Saf Dart (Flutter'sız): görünüm ve testler aynı
/// hesabı kullanır.
class BridgeLogic extends FreeLogic {
  const BridgeLogic();

  @override
  String get id => 'kopru-ustasi';

  /// Malzemeler: 0 yol, 1 ahşap, 2 çelik.
  static const cost = [140, 90, 220]; // birim boy başına
  static const stiff = [1.6, 1.0, 2.6];
  static const cap = [34.0, 26.0, 70.0];
  static const weight = [1.1, 0.5, 1.0]; // birim boy başına öz ağırlık
  static const maxLen = 2.3;

  @override
  FLevel make(int d, SeededRandom r) {
    for (var a = 0; a < 40; a++) {
      final w = 4 + d ~/ 2 + r.nextInt(2) + (d >= 8 ? 1 : 0); // 4..11
      final lowL = 1 + r.nextInt(3);
      final lowR = 1 + r.nextInt(3);
      final pillar = w >= 8 && r.nextInt(3) > 0 ? w ~/ 2 : -1;
      final pillarTop = pillar < 0 ? 0 : 2 + r.nextInt(2);
      final load = 8 + d * 2 + r.nextInt(3); // araç ağırlığı
      final anchors = <List<int>>[
        [0, 0],
        [w, 0],
        [0, lowL],
        [w, lowR],
        if (pillar > 0) [pillar, pillarTop],
      ];
      final base = {'w': w, 'a': anchors, 'load': load, 'pillar': pillar, 'pt': pillarTop, 'h': 3, 'budget': 0};
      final lv0 = FLevel(id, d, r.nextInt(1 << 30), base);
      final ref = reference(lv0);
      if (ref == null) continue;
      final c = BridgeSim.costOf(ref);
      // Bütçe: kolay bölümlerde geniş, zorlarda dar pay.
      final slack = 1.45 - d * 0.03;
      final budget = ((c * slack) / 50).ceil() * 50;
      return FLevel(id, d, lv0.seed, {...base, 'budget': budget, 'ref': [for (final m in ref) m.toList()]});
    }
    throw StateError('köprü bölümü kurulamadı');
  }

  @override
  String? check(FLevel lv) {
    final ref = [for (final m in (lv.data['ref'] as List? ?? const [])) BMember.fromList(m as List)];
    if (ref.isEmpty) return 'no reference';
    final sim = BridgeSim(lv)..members.addAll(ref);
    if (sim.cost > lv.i('budget')) return 'over budget';
    final res = sim.test();
    return res.ok ? null : 'reference fails: ${res.reason}';
  }

  /// Kurallara uyan ucuz bir başvuru tasarımı (ipucu ve çözülebilirlik).
  /// Yol düz; üstte 1–2 birim yüksek kafes (Warren ya da Pratt), malzeme
  /// ahşap/çelik; gerekirse ayağa ve alt bağlantılara destek.
  static List<BMember>? reference(FLevel lv) {
    final w = lv.i('w');
    List<BMember>? best;
    var bestCost = 1 << 30;
    for (final h in const [1, 2]) {
      for (final style in const [0, 1]) {
        for (final mat in const [1, 2]) {
          for (final deckMat in const [0]) {
            final ms = _truss(lv, w, h, style, mat, deckMat);
            if (ms == null) continue;
            final sim = BridgeSim(lv)..members.addAll(ms);
            if (!sim.test().ok) {
              // Zayıf çubukları çeliğe yükselt (birkaç tur).
              var fixed = false;
              for (var k = 0; k < 4 && !fixed; k++) {
                final res = sim.test();
                if (res.ok) {
                  fixed = true;
                  break;
                }
                var changed = false;
                for (var i = 0; i < sim.members.length; i++) {
                  final m = sim.members[i];
                  if (res.ratio[i] > 0.92 && m.mat == 1) {
                    sim.members[i] = BMember(m.a, m.b, 2);
                    changed = true;
                  }
                }
                if (!changed) break;
              }
              if (!sim.test().ok) continue;
            }
            final c = BridgeSim.costOf(sim.members);
            if (c < bestCost) {
              bestCost = c;
              best = List.of(sim.members);
            }
          }
        }
      }
    }
    return best;
  }

  static List<BMember>? _truss(FLevel lv, int w, int h, int style, int mat, int deckMat) {
    final ms = <BMember>[];
    void add(int ax, int ay, int bx, int by, int m) {
      final mm = BMember(BPt(ax, ay), BPt(bx, by), m);
      if (mm.length > maxLen + 1e-9) return;
      if (!ms.any((o) => o.same(mm))) ms.add(mm);
    }

    for (var x = 0; x < w; x++) {
      add(x, 0, x + 1, 0, deckMat);
    }
    // Üst kuşak: x = 1..w-1, y = -h; uçlarda yola eğik bağ.
    for (var x = 1; x < w - 1; x++) {
      add(x, -h, x + 1, -h, mat);
    }
    if (h == 1) {
      add(0, 0, 1, -1, mat);
      add(w, 0, w - 1, -1, mat);
      for (var x = 1; x < w; x++) {
        add(x, 0, x, -1, mat);
        if (style == 0 && x < w - 1) add(x, 0, x + 1, -1, mat);
        if (style == 0 && x > 1) add(x, 0, x - 1, -1, mat);
        if (style == 1) {
          if (x < w / 2 && x + 1 < w) add(x, -1, x + 1, 0, mat);
          if (x > w / 2 && x - 1 > 0) add(x, -1, x - 1, 0, mat);
        }
      }
    } else {
      // h = 2: ara düğümler y=-1 ile.
      add(0, 0, 1, -1, mat);
      add(1, -1, 1, -2, mat);
      add(w, 0, w - 1, -1, mat);
      add(w - 1, -1, w - 1, -2, mat);
      for (var x = 1; x < w; x++) {
        add(x, 0, x, -1, mat);
        if (x < w - 1) add(x, -1, x + 1, -1, mat);
        if (x > 1 && x < w - 1) add(x, -1, x, -2, mat);
        if (style == 0) {
          if (x < w - 1) add(x, 0, x + 1, -1, mat);
          if (x > 1) add(x, 0, x - 1, -1, mat);
        } else {
          if (x < w - 1 && x <= w / 2) add(x, -1, x + 1, -2, mat);
          if (x > 1 && x >= w / 2) add(x, -1, x - 1, -2, mat);
        }
      }
    }
    // Alt bağlantılar: yamaç yüzündeki noktalardan yola eğik destek.
    final anchors = BridgeSim.anchorsOf(lv);
    for (final a in anchors) {
      if (a.y > 0 && (a.x == 0 || a.x == w)) {
        final dir = a.x == 0 ? 1 : -1;
        if (a.y <= 2) add(a.x, a.y, a.x + dir, 0, mat);
      }
    }
    // Orta ayak.
    final p = lv.i('pillar', -1);
    if (p > 0) {
      final pt = lv.i('pt');
      for (var y = pt; y > 0; y -= 2) {
        final ny = math.max(0, y - 2);
        add(p, y, p, ny, mat);
      }
      if (pt >= 1) {
        add(p, pt, p - 1, math.max(0, pt - 2), mat);
        add(p, pt, p + 1, math.max(0, pt - 2), mat);
      }
    }
    return ms;
  }
}

class BPt {
  final int x, y;
  const BPt(this.x, this.y);
  @override
  bool operator ==(Object other) => other is BPt && other.x == x && other.y == y;
  @override
  int get hashCode => x * 1009 + y;
  @override
  String toString() => '($x,$y)';
}

class BMember {
  final BPt a, b;
  final int mat;
  const BMember(this.a, this.b, this.mat);
  double get length => math.sqrt(math.pow(a.x - b.x, 2) + math.pow(a.y - b.y, 2));
  bool same(BMember o) => (o.a == a && o.b == b) || (o.a == b && o.b == a);
  List<int> toList() => [a.x, a.y, b.x, b.y, mat];
  factory BMember.fromList(List l) {
    final v = [for (final x in l) (x as num).toInt()];
    return BMember(BPt(v[0], v[1]), BPt(v[2], v[3]), v[4]);
  }
}

/// Sınama sonucu.
class BridgeResult {
  final bool ok;

  /// '' başarılı; 'road' yol iki yakayı bağlamıyor; 'unstable' kafes oynak;
  /// 'break' çubuk koptu.
  final String reason;

  /// Çubuk başına en yüksek kuvvet/sınır oranı (0..).
  final List<double> ratio;

  /// Kopan çubuk ve aracın o anki konumu (0..1).
  final int broken;
  final double at;

  /// Araç konumlarına göre çubuk oranları (canlandırma).
  final List<List<double>> frames;
  const BridgeResult(this.ok, this.reason, this.ratio, {this.broken = -1, this.at = 1, this.frames = const []});
}

/// Köprü durumu ve statik çözücü.
class BridgeSim {
  final FLevel lv;
  final List<BMember> members = [];
  BridgeSim(this.lv);

  int get w => lv.i('w');
  int get budget => lv.i('budget');
  int get load => lv.i('load');
  int get height => lv.i('h', 3);

  static List<BPt> anchorsOf(FLevel lv) =>
      [for (final a in (lv.data['a'] as List? ?? const [])) BPt(((a as List)[0] as num).toInt(), (a[1] as num).toInt())];

  List<BPt> get anchors => anchorsOf(lv);

  static int costOf(List<BMember> ms) {
    var c = 0.0;
    for (final m in ms) {
      c += BridgeLogic.cost[m.mat] * m.length;
    }
    return c.round();
  }

  int get cost => costOf(members);

  /// Noktaya düğüm konabilir mi: yamaçların içinde değil, yükseklik sınırında.
  bool placeable(BPt p) {
    if (p.x < 0 || p.x > w || p.y < -height || p.y > 4) return false;
    if (p.y > 0 && p.x > 0 && p.x < w) {
      // Boşlukta yolun altı serbest, ama ayak dışındaki zeminin içi değil.
      return true;
    }
    if ((p.x == 0 || p.x == w) && p.y > 0) return anchors.contains(p);
    return true;
  }

  Set<BPt> get nodes => {...anchors, for (final m in members) ...[m.a, m.b]};

  bool canAdd(BMember m) =>
      m.a != m.b &&
      m.length <= BridgeLogic.maxLen + 1e-9 &&
      placeable(m.a) &&
      placeable(m.b) &&
      !members.any((o) => o.same(m)) &&
      !(anchors.contains(m.a) && anchors.contains(m.b));

  /// Aracın izleyeceği yol zinciri: sol üst çapadan sağ üst çapaya, yalnız
  /// yol çubuklarıyla. Yoksa null.
  List<int>? roadPath() {
    final start = const BPt(0, 0), goal = BPt(w, 0);
    final prev = <BPt, (BPt, int)>{};
    final q = [start];
    final seen = {start};
    while (q.isNotEmpty) {
      final p = q.removeAt(0);
      if (p == goal) break;
      for (var i = 0; i < members.length; i++) {
        final m = members[i];
        if (m.mat != 0) continue;
        final o = m.a == p ? m.b : (m.b == p ? m.a : null);
        if (o == null || seen.contains(o)) continue;
        // Araç geri gitmez: yol soldan sağa ilerler.
        if (o.x <= p.x) continue;
        if ((o.y - p.y).abs() > 1) continue;
        seen.add(o);
        prev[o] = (p, i);
        q.add(o);
      }
    }
    if (!seen.contains(goal)) return null;
    final path = <int>[];
    var p = goal;
    while (p != start) {
      final (pp, i) = prev[p]!;
      path.add(i);
      p = pp;
    }
    return path.reversed.toList();
  }

  /// Doğrusal statik çözüm: düğüm yükleri [extra] (düğüm -> (fx, fy));
  /// çubuk kuvvetleri (çekme +) ya da oynaksa null.
  List<double>? solve(Map<BPt, (double, double)> extra) {
    final ns = nodes.toList();
    final idx = {for (var i = 0; i < ns.length; i++) ns[i]: i};
    final anc = anchors.toSet();
    final free = <int>[];
    final dof = <int, int>{}; // düğüm*2+eksen -> serbest sıra
    for (var i = 0; i < ns.length; i++) {
      if (anc.contains(ns[i])) continue;
      dof[i * 2] = free.length;
      free.add(i * 2);
      dof[i * 2 + 1] = free.length;
      free.add(i * 2 + 1);
    }
    final n = free.length;
    if (n == 0) return [for (final _ in members) 0.0];
    final k = List.generate(n, (_) => List<double>.filled(n, 0));
    final f = List<double>.filled(n, 0);
    for (final m in members) {
      final ia = idx[m.a]!, ib = idx[m.b]!;
      final dx = (m.b.x - m.a.x).toDouble(), dy = (m.b.y - m.a.y).toDouble();
      final l = math.sqrt(dx * dx + dy * dy);
      final c = dx / l, s = dy / l;
      final kk = BridgeLogic.stiff[m.mat] * 100 / l;
      final e = [c * c, c * s, s * s];
      final local = [
        [e[0], e[1], -e[0], -e[1]],
        [e[1], e[2], -e[1], -e[2]],
        [-e[0], -e[1], e[0], e[1]],
        [-e[1], -e[2], e[1], e[2]],
      ];
      final g = [ia * 2, ia * 2 + 1, ib * 2, ib * 2 + 1];
      for (var r = 0; r < 4; r++) {
        final rr = dof[g[r]];
        if (rr == null) continue;
        for (var q = 0; q < 4; q++) {
          final cc = dof[g[q]];
          if (cc == null) continue;
          k[rr][cc] += kk * local[r][q];
        }
      }
      // Öz ağırlık: yarısı her uca (y aşağı +).
      final wgt = BridgeLogic.weight[m.mat] * l / 2;
      final ya = dof[ia * 2 + 1], yb = dof[ib * 2 + 1];
      if (ya != null) f[ya] += wgt;
      if (yb != null) f[yb] += wgt;
    }
    extra.forEach((p, v) {
      final i = idx[p];
      if (i == null) return;
      final x = dof[i * 2], y = dof[i * 2 + 1];
      if (x != null) f[x] += v.$1;
      if (y != null) f[y] += v.$2;
    });
    final u = _gauss(k, f);
    if (u == null) return null;
    double disp(int node, int axis) {
      final d = dof[node * 2 + axis];
      return d == null ? 0 : u[d];
    }

    return [
      for (final m in members)
        () {
          final ia = idx[m.a]!, ib = idx[m.b]!;
          final dx = (m.b.x - m.a.x).toDouble(), dy = (m.b.y - m.a.y).toDouble();
          final l = math.sqrt(dx * dx + dy * dy);
          final c = dx / l, s = dy / l;
          final du = (disp(ib, 0) - disp(ia, 0)) * c + (disp(ib, 1) - disp(ia, 1)) * s;
          return BridgeLogic.stiff[m.mat] * 100 / l * du;
        }()
    ];
  }

  /// Çubuğun taşıma sınırı: basınçta uzun çubuklar burkulur (daha zayıf).
  static double capacity(BMember m, double force) {
    final c = BridgeLogic.cap[m.mat];
    if (force >= 0) return c;
    return c * math.min(1.0, 1.25 / m.length);
  }

  /// Aracı yol boyunca [steps] konumda geçirir.
  BridgeResult test({int steps = 24}) {
    final path = roadPath();
    final zero = [for (final _ in members) 0.0];
    if (path == null) return BridgeResult(false, 'road', zero);
    final lens = [for (final i in path) members[i].length];
    final total = lens.fold(0.0, (a, b) => a + b);
    final worst = List<double>.filled(members.length, 0);
    final frames = <List<double>>[];
    for (var s = 0; s <= steps; s++) {
      final at = s / steps;
      var d = at * total;
      var seg = 0;
      while (seg < path.length - 1 && d > lens[seg]) {
        d -= lens[seg];
        seg++;
      }
      final m = members[path[seg]];
      // Yolun soldan sağa yönü.
      final left = m.a.x <= m.b.x ? m.a : m.b, right = left == m.a ? m.b : m.a;
      final tt = (d / lens[seg]).clamp(0.0, 1.0);
      final loads = <BPt, (double, double)>{
        left: (0, load * (1 - tt)),
      };
      final rp = loads[right];
      loads[right] = (0, (rp?.$2 ?? 0) + load * tt);
      final forces = solve(loads);
      if (forces == null) return BridgeResult(false, 'unstable', zero, at: at, frames: frames);
      final ratio = [for (var i = 0; i < members.length; i++) forces[i].abs() / capacity(members[i], forces[i])];
      frames.add(ratio);
      for (var i = 0; i < ratio.length; i++) {
        if (ratio[i] > worst[i]) worst[i] = ratio[i];
      }
      for (var i = 0; i < ratio.length; i++) {
        if (ratio[i] > 1.0) return BridgeResult(false, 'break', worst, broken: i, at: at, frames: frames);
      }
    }
    return BridgeResult(true, '', worst, frames: frames);
  }
}

/// Kısmi döndürmeli Gauss eleme; tekil (oynak) ise null.
List<double>? _gauss(List<List<double>> a0, List<double> b0) {
  final n = b0.length;
  final a = [for (final r in a0) List.of(r)];
  final b = List.of(b0);
  var scale = 0.0;
  for (final r in a) {
    for (final v in r) {
      if (v.abs() > scale) scale = v.abs();
    }
  }
  final eps = scale * 1e-9 + 1e-12;
  for (var col = 0; col < n; col++) {
    var piv = col;
    for (var r = col + 1; r < n; r++) {
      if (a[r][col].abs() > a[piv][col].abs()) piv = r;
    }
    if (a[piv][col].abs() < eps) return null;
    if (piv != col) {
      final t = a[piv];
      a[piv] = a[col];
      a[col] = t;
      final tb = b[piv];
      b[piv] = b[col];
      b[col] = tb;
    }
    for (var r = col + 1; r < n; r++) {
      final fct = a[r][col] / a[col][col];
      if (fct == 0) continue;
      for (var c = col; c < n; c++) {
        a[r][c] -= fct * a[col][c];
      }
      b[r] -= fct * b[col];
    }
  }
  final x = List<double>.filled(n, 0);
  for (var r = n - 1; r >= 0; r--) {
    var s = b[r];
    for (var c = r + 1; c < n; c++) {
      s -= a[r][c] * x[c];
    }
    x[r] = s / a[r][r];
  }
  return x;
}
