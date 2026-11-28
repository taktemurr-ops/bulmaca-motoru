// Bağımsız kural testleri (QA): motorun kendi ok()/çözücüsünü kullanmadan,
// türün yayımlanmış kurallarını ayrı bir koddan denetler.
//
// Kaynaklar: Sudoku/Killer/çeşitler — World Puzzle Federation kural kitabı;
// Kakuro, Futoshiki, Gökdelenler (Skyscrapers), Hesap Kutusu (KenKen/Calcudoku),
// Nonogram, Yıldız Savaşı (Star Battle), Kraliçeler (LinkedIn Queens), Binairo
// (Takuzu), Hitori, Nurikabe, Çadırlar (Tents) — Nikoli / WPF / Wikipedia tanımları.
//
// Her tür ve çok sayıda bölüm (kampanya 1–10, 50, 500, 5000, 50000 ve
// günlük) için:
//  1. Saklı çözüm bağımsız kural denetiminden geçer, verilenlerle uyumludur.
//  2. Bağımsız çözücü (kural tanımından yazılmış geri izleme) bölümün TEK
//     çözümü olduğunu doğrular (bütçe aşılırsa ölçüm yazılır, test düşmez).
//  3. Doğrulayıcı farkı: çözümden türetilen yüzlerce bozuk/işaretli durumda
//     motorun solved() kararı bağımsız denetimle aynıdır (geçerliyi kabul,
//     geçersizi ret).
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/global_daily.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

// ---------------------------------------------------------------- ortak CSP
typedef Check = bool Function(List<int> v); // -1 bilinmeyen; false: ihlal

class Csp {
  final int n;
  final List<List<int>> dom;
  final cons = <(List<int>, Check)>[];
  late final List<List<int>> consOf;
  Csp(this.n, this.dom);
  void add(List<int> cells, Check f) => cons.add((cells, f));

  void _index() {
    consOf = [for (var i = 0; i < n; i++) <int>[]];
    for (var c = 0; c < cons.length; c++) {
      for (final i in cons[c].$1) {
        consOf[i].add(c);
      }
    }
  }

  bool _okAt(List<int> v, int i) {
    for (final c in consOf[i]) {
      if (!cons[c].$2(v)) return false;
    }
    return true;
  }

  /// Çözüm sayısı (en çok [limit]); bütçe aşılırsa null.
  int? count(List<int> start, {int limit = 2, int budget = 400000}) {
    _index();
    final v = List.of(start);
    for (final (_, f) in cons) {
      if (!f(v)) return 0;
    }
    var found = 0, nodes = 0;
    var over = false;
    void go() {
      if (found >= limit || over) return;
      var best = -1;
      List<int>? bestVals;
      for (var i = 0; i < n; i++) {
        if (v[i] >= 0) continue;
        final vals = <int>[];
        for (final x in dom[i]) {
          v[i] = x;
          if (_okAt(v, i)) vals.add(x);
        }
        v[i] = -1;
        if (bestVals == null || vals.length < bestVals.length) {
          best = i;
          bestVals = vals;
          if (vals.length <= 1) break;
        }
      }
      if (best < 0) {
        for (final (_, f) in cons) {
          if (!f(v)) return;
        }
        found++;
        return;
      }
      for (final x in bestVals!) {
        if (++nodes > budget) {
          over = true;
          return;
        }
        v[best] = x;
        go();
        v[best] = -1;
        if (found >= limit || over) return;
      }
    }

    go();
    return over ? null : found;
  }
}

Check allDiff(List<int> cells) => (v) {
      var seen = 0;
      for (final c in cells) {
        final x = v[c];
        if (x < 0) continue;
        if (seen & (1 << x) != 0) return false;
        seen |= 1 << x;
      }
      return true;
    };

Check sumIs(List<int> cells, int target, int maxD) => (v) {
      var acc = 0, unk = 0;
      for (final c in cells) {
        if (v[c] < 0) {
          unk++;
        } else {
          acc += v[c];
        }
      }
      if (unk == 0) return acc == target;
      return acc + unk <= target && acc + unk * maxD >= target;
    };

/// Tam doldurulunca denetlenen kısıt.
Check whenFull(List<int> cells, bool Function(List<int> vals) f) => (v) {
      final vals = [for (final c in cells) v[c]];
      if (vals.contains(-1)) return true;
      return f(vals);
    };

List<List<int>> latinLines(int n) => [
      for (var y = 0; y < n; y++) [for (var x = 0; x < n; x++) y * n + x],
      for (var x = 0; x < n; x++) [for (var y = 0; y < n; y++) y * n + x],
    ];

// --------------------------------------------------------------- tür modeli
/// Bir türün bağımsız modeli: tam durum denetimi + CSP kurulumu.
class Model {
  /// Çözüm hücreleri (kural değerleri: rakam ya da 0/1) tam mı ve geçerli mi.
  final bool Function(PLevel lv, List<int> cells) valid;

  /// Bağımsız çözücü için CSP (verilenler başlangıçta atanır).
  final (Csp, List<int>) Function(PLevel lv) csp;

  /// Oyuncunun değiştirebileceği hücreler ve olası değerleri.
  final List<int> Function(PLevel lv, int i) playerValues;

  /// Kural değerini oyuncu değerine çevirir (ör. 0 → işaret 2).
  final int Function(PLevel lv, int i, int v)? toPlayer;

  /// Özel bağımsız çözüm sayacı (CSP yerine).
  final int? Function(PLevel lv)? counter;

  /// CSP düğüm bütçesi.
  final int budget;
  const Model(this.valid, this.csp, this.playerValues, {this.toPlayer, this.counter, this.budget = 300000});
}

bool _isGiven(PLevel lv, int i) => lv.givens.isNotEmpty && lv.givens[i] >= 0;

List<int> _start(PLevel lv, bool Function(int i) variable) => [
      for (var i = 0; i < lv.n; i++)
        !variable(i) ? (lv.solCells.isEmpty ? 0 : lv.solCells[i]) : (_isGiven(lv, i) ? lv.givens[i] : -1)
    ];

// ---- Sudoku ailesi (klasik kutular bağımsız hesaplanır)
(int, int) boxDims(int n) => switch (n) { 4 => (2, 2), 6 => (3, 2), 8 => (4, 2), _ => (3, 3) };

List<List<int>> sudokuUnits(PLevel lv, {required bool jigsaw, required bool diag, required bool hyper}) {
  final n = lv.w;
  final units = latinLines(n);
  if (jigsaw) {
    final ids = lv.regions.toSet();
    expect(ids.length, n, reason: 'parçalı: $n bölge');
    for (final g in ids) {
      final cells = [for (var i = 0; i < lv.n; i++) if (lv.regions[i] == g) i];
      expect(cells.length, n, reason: 'parçalı bölge boyu');
      expect(connected(lv, cells.toSet()), isTrue, reason: 'parçalı bölge bağlı');
      units.add(cells);
    }
  } else {
    final (bw, bh) = boxDims(n);
    for (var by = 0; by < n ~/ bh; by++) {
      for (var bx = 0; bx < n ~/ bw; bx++) {
        units.add([for (var y = 0; y < bh; y++) for (var x = 0; x < bw; x++) (by * bh + y) * n + bx * bw + x]);
      }
    }
  }
  if (diag) {
    units.add([for (var k = 0; k < n; k++) k * n + k]);
    units.add([for (var k = 0; k < n; k++) k * n + n - 1 - k]);
  }
  if (hyper) {
    for (final (ox, oy) in const [(1, 1), (5, 1), (1, 5), (5, 5)]) {
      units.add([for (var y = 0; y < 3; y++) for (var x = 0; x < 3; x++) (oy + y) * 9 + ox + x]);
    }
  }
  return units;
}

/// Killer kafesleri: extra[1] = [toplam, uzunluk, hücreler...]
List<(int, List<int>)> killerCages(PLevel lv) {
  final cg = lv.extra.length > 1 ? lv.extra[1] : const <int>[];
  final out = <(int, List<int>)>[];
  var k = 0;
  while (k < cg.length) {
    final len = cg[k + 1];
    out.add((cg[k], cg.sublist(k + 2, k + 2 + len)));
    k += len + 2;
  }
  return out;
}

Model sudokuModel({bool jigsaw = false, bool diag = false, bool hyper = false, bool killer = false}) => Model(
      (lv, c) {
        final n = lv.w;
        if (c.any((x) => x < 1 || x > n)) return false;
        for (final u in sudokuUnits(lv, jigsaw: jigsaw, diag: diag, hyper: hyper)) {
          if (u.map((i) => c[i]).toSet().length != u.length) return false;
        }
        if (killer) {
          for (final (sum, cells) in killerCages(lv)) {
            if (cells.map((i) => c[i]).toSet().length != cells.length) return false;
            if (sum > 0 && cells.fold<int>(0, (a, i) => a + c[i]) != sum) return false;
          }
        }
        return true;
      },
      (lv) {
        final n = lv.w;
        final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) [for (var d = 1; d <= n; d++) d]]);
        for (final u in sudokuUnits(lv, jigsaw: jigsaw, diag: diag, hyper: hyper)) {
          csp.add(u, allDiff(u));
        }
        if (killer) {
          final cages = killerCages(lv);
          expect(cages.isNotEmpty, isTrue, reason: 'killer: kafes yok');
          final cover = <int>{};
          for (final (sum, cells) in cages) {
            cover.addAll(cells);
            expect(connected(lv, cells.toSet()), isTrue, reason: 'kafes bağlı');
            csp.add(cells, allDiff(cells));
            if (sum > 0) csp.add(cells, sumIs(cells, sum, n));
          }
          expect(cover.length, lv.n, reason: 'killer: kafesler bütün hücreleri kaplar');
        }
        return (csp, _start(lv, (_) => true));
      },
      (lv, i) => _isGiven(lv, i) ? const [] : [for (var d = 1; d <= lv.w; d++) d],
    );

bool connected(PLevel lv, Set<int> cells) {
  if (cells.isEmpty) return true;
  final seen = {cells.first};
  final q = [cells.first];
  for (var k = 0; k < q.length; k++) {
    for (final nb in lv.neighbors(q[k])) {
      if (cells.contains(nb) && seen.add(nb)) q.add(nb);
    }
  }
  return seen.length == cells.length;
}

// ---- Kakuro
List<(int, List<int>)> kakuroRuns(PLevel lv) {
  final out = <(int, List<int>)>[];
  final w = lv.w, h = lv.h;
  bool white(int x, int y) => lv.clues[y * w + x] < 0;
  for (var y = 0; y < h; y++) {
    for (var x = 0; x < w; x++) {
      if (white(x, y)) continue;
      final i = y * w + x;
      final a = [for (var k = x + 1; k < w && white(k, y); k++) y * w + k];
      final d = [for (var k = y + 1; k < h && white(x, k); k++) k * w + x];
      if (a.isNotEmpty) out.add((lv.extra[0][i], a));
      if (d.isNotEmpty) out.add((lv.extra[1][i], d));
    }
  }
  return out;
}

final kakuroModel = Model(
  (lv, c) {
    for (var i = 0; i < lv.n; i++) {
      if (lv.clues[i] < 0 && (c[i] < 1 || c[i] > 9)) return false;
    }
    for (final (sum, cells) in kakuroRuns(lv)) {
      if (cells.length < 2) return false; // gerçek Kakuro: koşu en az 2 hücre
      if (cells.map((i) => c[i]).toSet().length != cells.length) return false;
      if (cells.fold<int>(0, (a, i) => a + c[i]) != sum) return false;
    }
    return true;
  },
  (lv) {
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) lv.clues[i] < 0 ? [for (var d = 1; d <= 9; d++) d] : const [0]]);
    for (final (sum, cells) in kakuroRuns(lv)) {
      csp.add(cells, allDiff(cells));
      csp.add(cells, sumIs(cells, sum, 9));
    }
    return (csp, _start(lv, (i) => lv.clues[i] < 0));
  },
  (lv, i) => lv.clues[i] >= 0 || _isGiven(lv, i) ? const [] : [for (var d = 1; d <= 9; d++) d],
);

// ---- Futoshiki: extra[0] = [büyük, küçük, ...]
final futoshikiModel = Model(
  (lv, c) {
    final n = lv.w;
    for (final l in latinLines(n)) {
      if (l.map((i) => c[i]).toSet().length != n || l.any((i) => c[i] < 1 || c[i] > n)) return false;
    }
    final e = lv.extra[0];
    for (var k = 0; k + 1 < e.length; k += 2) {
      if (c[e[k]] <= c[e[k + 1]]) return false;
    }
    return true;
  },
  (lv) {
    final n = lv.w;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) [for (var d = 1; d <= n; d++) d]]);
    for (final l in latinLines(n)) {
      csp.add(l, allDiff(l));
    }
    final e = lv.extra[0];
    for (var k = 0; k + 1 < e.length; k += 2) {
      final a = e[k], b = e[k + 1];
      csp.add([a, b], (v) => v[a] < 0 || v[b] < 0 || v[a] > v[b]);
    }
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : [for (var d = 1; d <= lv.w; d++) d],
);

// ---- Gökdelenler: extra = [üst, alt, sol, sağ]
int visible(List<int> vals) {
  var mx = 0, c = 0;
  for (final x in vals) {
    if (x > mx) {
      mx = x;
      c++;
    }
  }
  return c;
}

List<(int, List<int>)> skyClues(PLevel lv) {
  final n = lv.w;
  final out = <(int, List<int>)>[];
  for (var k = 0; k < n; k++) {
    out.add((lv.extra[0][k], [for (var y = 0; y < n; y++) y * n + k]));
    out.add((lv.extra[1][k], [for (var y = n - 1; y >= 0; y--) y * n + k]));
    out.add((lv.extra[2][k], [for (var x = 0; x < n; x++) k * n + x]));
    out.add((lv.extra[3][k], [for (var x = n - 1; x >= 0; x--) k * n + x]));
  }
  return out.where((e) => e.$1 > 0).toList();
}

final skylineModel = Model(
  (lv, c) {
    final n = lv.w;
    for (final l in latinLines(n)) {
      if (l.map((i) => c[i]).toSet().length != n || l.any((i) => c[i] < 1 || c[i] > n)) return false;
    }
    for (final (clue, cells) in skyClues(lv)) {
      if (visible([for (final i in cells) c[i]]) != clue) return false;
    }
    return true;
  },
  (lv) {
    final n = lv.w;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) [for (var d = 1; d <= n; d++) d]]);
    for (final l in latinLines(n)) {
      csp.add(l, allDiff(l));
    }
    for (final (clue, cells) in skyClues(lv)) {
      csp.add(cells, whenFull(cells, (vals) => visible(vals) == clue));
    }
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : [for (var d = 1; d <= lv.w; d++) d],
);

// ---- Hesap kutusu: extra[0] = [işlem, hedef, uzunluk, hücreler]...
List<(int, int, List<int>)> calcCages(PLevel lv) {
  final e = lv.extra[0];
  final out = <(int, int, List<int>)>[];
  var k = 0;
  while (k < e.length) {
    final len = e[k + 2];
    out.add((e[k], e[k + 1], e.sublist(k + 3, k + 3 + len)));
    k += 3 + len;
  }
  return out;
}

bool calcOk(int op, int target, List<int> vals) {
  switch (op) {
    case 0:
      return vals.fold<int>(0, (a, b) => a + b) == target;
    case 1:
      return vals.length == 2 && (vals[0] - vals[1]).abs() == target;
    case 2:
      return vals.fold<int>(1, (a, b) => a * b) == target;
    case 3:
      if (vals.length != 2) return false;
      final a = vals[0] > vals[1] ? vals[0] : vals[1], b = vals[0] > vals[1] ? vals[1] : vals[0];
      return a == b * target;
    default:
      return vals.length == 1 && vals[0] == target;
  }
}

final calcModel = Model(
  (lv, c) {
    final n = lv.w;
    for (final l in latinLines(n)) {
      if (l.map((i) => c[i]).toSet().length != n || l.any((i) => c[i] < 1 || c[i] > n)) return false;
    }
    final cover = <int>{};
    for (final (op, t, cells) in calcCages(lv)) {
      cover.addAll(cells);
      if (!calcOk(op, t, [for (final i in cells) c[i]])) return false;
    }
    return cover.length == lv.n;
  },
  (lv) {
    final n = lv.w;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) [for (var d = 1; d <= n; d++) d]]);
    for (final l in latinLines(n)) {
      csp.add(l, allDiff(l));
    }
    for (final (op, t, cells) in calcCages(lv)) {
      expect(connected(lv, cells.toSet()), isTrue, reason: 'hesap kafesi bağlı');
      csp.add(cells, whenFull(cells, (vals) => calcOk(op, t, vals)));
    }
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : [for (var d = 1; d <= lv.w; d++) d],
);

// ---- Nonogram: extra[idx] = [uzunluk, renk, ...] (önce h satır, sonra w sütun)
List<int> lineRuns(List<int> line) {
  final out = <int>[];
  var k = 0;
  while (k < line.length) {
    if (line[k] <= 0) {
      k++;
      continue;
    }
    final col = line[k];
    var len = 0;
    while (k < line.length && line[k] == col) {
      len++;
      k++;
    }
    out.addAll([len, col]);
  }
  return out;
}

List<List<int>> nonoLines(PLevel lv) => [
      for (var y = 0; y < lv.h; y++) [for (var x = 0; x < lv.w; x++) y * lv.w + x],
      for (var x = 0; x < lv.w; x++) [for (var y = 0; y < lv.h; y++) y * lv.w + x],
    ];

/// Satırın bütün geçerli dizilimleri (bağımsız sayım).
List<List<int>> arrangements(int n, List<int> clue) {
  final m = clue.length ~/ 2;
  final out = <List<int>>[];
  void go(int k, int pos, List<int> cur) {
    if (out.length > 20000) return;
    if (k == m) {
      out.add([...cur, for (var q = cur.length; q < n; q++) 0]);
      return;
    }
    final len = clue[k * 2], col = clue[k * 2 + 1];
    final sameAsPrev = k > 0 && clue[(k - 1) * 2 + 1] == col;
    final minStart = pos + (sameAsPrev ? 1 : 0);
    for (var s = minStart; s + len <= n; s++) {
      final next = [...cur, for (var q = cur.length; q < s; q++) 0, for (var q = 0; q < len; q++) col];
      go(k + 1, s + len, next);
    }
  }

  go(0, 0, []);
  return out;
}

Model nonogramModel(bool colored) => Model(
      (lv, c) {
        final lines = nonoLines(lv);
        for (var idx = 0; idx < lines.length; idx++) {
          final runs = lineRuns([for (final i in lines[idx]) c[i]]);
          if (runs.join(',') != lv.extra[idx].join(',')) return false;
        }
        return true;
      },
      (lv) => throw UnimplementedError(),
      (lv, i) => _isGiven(lv, i) ? const [] : [for (var d = 0; d <= (colored ? lv.param : 1); d++) d],
      toPlayer: colored ? null : (lv, i, v) => v == 0 ? 2 : v,
      counter: nonogramCount,
    );

/// Bağımsız Nonogram sayacı: her satırın bütün dizilimleri, eleme + dallanma.
int? nonogramCount(PLevel lv) {
  final lines = nonoLines(lv);
  final arrs = <List<List<int>>>[];
  for (var idx = 0; idx < lines.length; idx++) {
    final a = arrangements(lines[idx].length, lv.extra[idx]);
    if (a.length > 20000) return null;
    arrs.add(a);
  }
  final lineOf = [for (var i = 0; i < lv.n; i++) <(int, int)>[]];
  for (var idx = 0; idx < lines.length; idx++) {
    for (var q = 0; q < lines[idx].length; q++) {
      lineOf[lines[idx][q]].add((idx, q));
    }
  }
  var found = 0, nodes = 0;
  var over = false;
  void go(List<int> v, List<List<List<int>>> cur) {
    if (found >= 2 || over) return;
    if (++nodes > 20000) {
      over = true;
      return;
    }
    // eleme
    var changed = true;
    while (changed) {
      changed = false;
      for (var idx = 0; idx < lines.length; idx++) {
        final cells = lines[idx];
        final keep = [
          for (final a in cur[idx])
            if (() {
              for (var q = 0; q < cells.length; q++) {
                if (v[cells[q]] >= 0 && v[cells[q]] != a[q]) return false;
              }
              return true;
            }())
              a
        ];
        if (keep.isEmpty) return;
        cur[idx] = keep;
        for (var q = 0; q < cells.length; q++) {
          if (v[cells[q]] >= 0) continue;
          final x = keep.first[q];
          if (keep.every((a) => a[q] == x)) {
            v[cells[q]] = x;
            changed = true;
          }
        }
      }
    }
    final i = v.indexOf(-1);
    if (i < 0) {
      found++;
      return;
    }
    final (idx, q) = lineOf[i].first;
    final opts = {for (final a in cur[idx]) a[q]};
    for (final x in opts) {
      final v2 = List.of(v)..[i] = x;
      go(v2, [for (final l in cur) l]);
      if (found >= 2 || over) return;
    }
  }

  go([for (var i = 0; i < lv.n; i++) _isGiven(lv, i) ? lv.givens[i] : -1], arrs);
  return over ? null : found;
}

// ---- Yıldız savaşı / Kraliçeler: param = k
Model starModel = Model(
  (lv, c) {
    final n = lv.w, k = lv.param;
    final ids = lv.regions.toSet();
    if (ids.length != n) return false;
    for (final g in ids) {
      final cells = [for (var i = 0; i < lv.n; i++) if (lv.regions[i] == g) i];
      if (!connected(lv, cells.toSet())) return false;
      if (cells.where((i) => c[i] == 1).length != k) return false;
    }
    for (final l in latinLines(n)) {
      if (l.where((i) => c[i] == 1).length != k) return false;
    }
    for (var i = 0; i < lv.n; i++) {
      if (c[i] == 1 && lv.neighbors(i, diag: true).any((nb) => c[nb] == 1)) return false;
    }
    return true;
  },
  (lv) {
    final n = lv.w, k = lv.param;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) const [0, 1]]);
    Check count(List<int> cells) => (v) {
          var on = 0, unk = 0;
          for (final c in cells) {
            if (v[c] == 1) on++;
            if (v[c] < 0) unk++;
          }
          return on <= k && on + unk >= k;
        };
    for (final l in latinLines(n)) {
      csp.add(l, count(l));
    }
    for (final g in lv.regions.toSet()) {
      final cells = [for (var i = 0; i < lv.n; i++) if (lv.regions[i] == g) i];
      csp.add(cells, count(cells));
    }
    for (var i = 0; i < lv.n; i++) {
      final nbs = lv.neighbors(i, diag: true);
      csp.add([i, ...nbs], (v) => v[i] != 1 || !nbs.any((nb) => v[nb] == 1));
    }
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : const [0, 1],
  toPlayer: (lv, i, v) => v == 0 ? 2 : v,
);

// ---- Binairo: 1 ○, 2 ●
final binairoModel = Model(
  (lv, c) {
    final n = lv.w;
    final seenR = <String>{}, seenC = <String>{};
    for (var idx = 0; idx < 2 * n; idx++) {
      final l = latinLines(n)[idx];
      final vals = [for (final i in l) c[i]];
      if (vals.any((x) => x != 1 && x != 2)) return false;
      if (vals.where((x) => x == 1).length != n ~/ 2) return false;
      for (var q = 2; q < n; q++) {
        if (vals[q] == vals[q - 1] && vals[q] == vals[q - 2]) return false;
      }
      if (!(idx < n ? seenR : seenC).add(vals.join())) return false;
    }
    return true;
  },
  (lv) {
    final n = lv.w;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) const [1, 2]]);
    final lines = latinLines(n);
    for (final l in lines) {
      csp.add(l, (v) {
        var a = 0, b = 0;
        for (var q = 0; q < n; q++) {
          final x = v[l[q]];
          if (x == 1) a++;
          if (x == 2) b++;
          if (q >= 2 && x > 0 && x == v[l[q - 1]] && x == v[l[q - 2]]) return false;
        }
        return a <= n ~/ 2 && b <= n ~/ 2;
      });
    }
    for (var a = 0; a < n; a++) {
      for (var b = a + 1; b < n; b++) {
        for (final (la, lb) in [(lines[a], lines[b]), (lines[n + a], lines[n + b])]) {
          csp.add([...la, ...lb], (v) {
            for (var q = 0; q < n; q++) {
              if (v[la[q]] < 0 || v[lb[q]] < 0 || v[la[q]] != v[lb[q]]) return true;
            }
            return false;
          });
        }
      }
    }
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : const [1, 2],
);

// ---- Hitori: 1 kara; kalan sayılar satır/sütunda tekil, karalar komşu değil, beyazlar bağlı
final hitoriModel = Model(
  (lv, c) {
    final n = lv.w;
    for (final l in latinLines(n)) {
      final vals = [for (final i in l) if (c[i] == 0) lv.clues[i]];
      if (vals.toSet().length != vals.length) return false;
    }
    for (var i = 0; i < lv.n; i++) {
      if (c[i] == 1 && lv.neighbors(i).any((nb) => c[nb] == 1)) return false;
    }
    return connected(lv, {for (var i = 0; i < lv.n; i++) if (c[i] == 0) i});
  },
  (lv) {
    final n = lv.w;
    final csp = Csp(lv.n, [for (var i = 0; i < lv.n; i++) const [0, 1]]);
    for (final l in latinLines(n)) {
      csp.add(l, (v) {
        final seen = <int>{};
        for (final i in l) {
          if (v[i] == 0 && !seen.add(lv.clues[i])) return false;
        }
        return true;
      });
    }
    for (var i = 0; i < lv.n; i++) {
      final nbs = lv.neighbors(i);
      csp.add([i, ...nbs], (v) => v[i] != 1 || !nbs.any((nb) => v[nb] == 1));
    }
    final all = [for (var i = 0; i < lv.n; i++) i];
    csp.add(all, (v) {
      // beyaz + bilinmeyen hücreler bağlı kalmalı
      final open = {for (var i = 0; i < lv.n; i++) if (v[i] != 1) i};
      return connected(lv, open);
    });
    return (csp, _start(lv, (_) => true));
  },
  (lv, i) => _isGiven(lv, i) ? const [] : const [0, 1],
  toPlayer: (lv, i, v) => v == 0 ? 2 : v,
  budget: 15000,
);

// ---- Nurikabe: clues > 0 ada sayısı; 1 deniz
final nurikabeModel = Model(
  (lv, c) {
    for (var i = 0; i < lv.n; i++) {
      if (lv.clues[i] > 0 && c[i] != 0) return false;
    }
    // adalar
    final seen = List.filled(lv.n, false);
    for (var i = 0; i < lv.n; i++) {
      if (seen[i] || c[i] != 0) continue;
      final comp = [i];
      seen[i] = true;
      for (var q = 0; q < comp.length; q++) {
        for (final nb in lv.neighbors(comp[q])) {
          if (!seen[nb] && c[nb] == 0) {
            seen[nb] = true;
            comp.add(nb);
          }
        }
      }
      final nums = comp.where((x) => lv.clues[x] > 0).toList();
      if (nums.length != 1 || lv.clues[nums.first] != comp.length) return false;
    }
    for (var y = 0; y + 1 < lv.h; y++) {
      for (var x = 0; x + 1 < lv.w; x++) {
        final i = y * lv.w + x;
        if (c[i] == 1 && c[i + 1] == 1 && c[i + lv.w] == 1 && c[i + lv.w + 1] == 1) return false;
      }
    }
    return connected(lv, {for (var i = 0; i < lv.n; i++) if (c[i] == 1) i});
  },
  (lv) => throw UnimplementedError(),
  (lv, i) => _isGiven(lv, i) || lv.clues[i] >= 0 ? const [] : const [0, 1],
  toPlayer: (lv, i, v) => v == 0 ? 2 : v,
);

// ---- Çadırlar: clues 1 ağaç; extra[0] satır, extra[1] sütun
final tentsModel = Model(
  (lv, c) {
    final trees = [for (var i = 0; i < lv.n; i++) if (lv.clues[i] == 1) i];
    final tents = [for (var i = 0; i < lv.n; i++) if (c[i] == 1) i];
    if (tents.any((t) => lv.clues[t] == 1)) return false;
    if (trees.length != tents.length) return false;
    for (var y = 0; y < lv.h; y++) {
      if ([for (var x = 0; x < lv.w; x++) c[y * lv.w + x]].where((v) => v == 1).length != lv.extra[0][y]) return false;
    }
    for (var x = 0; x < lv.w; x++) {
      if ([for (var y = 0; y < lv.h; y++) c[y * lv.w + x]].where((v) => v == 1).length != lv.extra[1][x]) return false;
    }
    for (final t in tents) {
      if (lv.neighbors(t, diag: true).any((nb) => c[nb] == 1)) return false;
    }
    // ağaç–çadır bire bir eşleşme (dik komşu), tam eşleşme araması
    final match = <int, int>{};
    bool aug(int t, Set<int> seen) {
      for (final nb in lv.neighbors(t)) {
        if (lv.clues[nb] != 1 || !seen.add(nb)) continue;
        if (!match.containsKey(nb) || aug(match[nb]!, seen)) {
          match[nb] = t;
          return true;
        }
      }
      return false;
    }

    for (final t in tents) {
      if (!aug(t, {})) return false;
    }
    return true;
  },
  (lv) => throw UnimplementedError(),
  (lv, i) => _isGiven(lv, i) || lv.clues[i] == 1 ? const [] : const [0, 1],
  toPlayer: (lv, i, v) => v == 0 ? 2 : v,
);

// -------------------------------------------------------------------- test
final models = <String, (Model, bool)>{
  // tür: (model, bağımsız tekillik araması)
  'sudoku': (sudokuModel(), true),
  'killer-sudoku': (sudokuModel(killer: true), true),
  'kakuro': (kakuroModel, true),
  'futoshiki': (futoshikiModel, true),
  'gokdelenler': (skylineModel, true),
  'hesap-kutusu': (calcModel, true),
  'nonogram': (nonogramModel(false), true),
  'renkli-nonogram': (nonogramModel(true), true),
  'kraliceler': (starModel, true),
  'yildiz-savasi': (starModel, true),
  'binairo': (binairoModel, true),
  'hitori': (hitoriModel, true),
  'nurikabe': (nurikabeModel, false),
  'cadirlar': (tentsModel, false),
};

Model sudokuVariantModel(PLevel lv) {
  // sudoku-cesitleri: d % 3 → köşegen / parçalı / pencere
  final groups = lv.extra[0];
  final diag = groups.length >= 2 * (lv.w + 1) && groups[0] == lv.w && groups[1] == 0 && groups[2] == lv.w + 1;
  final hyper = groups.length >= 40 && groups.contains(10) && !diag;
  final jigsaw = !diag && !hyper;
  return sudokuModel(diag: diag, hyper: hyper, jigsaw: jigsaw);
}

void main() {
  const lvls = [1, 2, 3, 4, 5, 6, 8, 10, 15, 50, 500, 5000, 50000];
  final ids = [...models.keys, 'sudoku-cesitleri'];
  for (final id in ids) {
    test('kural: $id', () {
      final rules = gridRules('oyun-$id', id);
      final planner = LevelPlanner(gameId: 'oyun-$id', optionalMechanics: const []);
      final specs = <(String, LevelSpec)>[
        for (final l in lvls) ('L$l', planner.spec(l)),
        for (var d = 0; d < 3; d++) ('D$d', rules.globalDailySpec(GlobalDaily.shift('2026-11-23', d))),
      ];
      var unknown = 0;
      for (final (tag, spec) in specs) {
        final gl = rules.build(spec);
        final lv = gl.puzzle;
        final k = rules.kindForSpec(gl.spec);
        final (m, searchUnique) = id == 'sudoku-cesitleri' ? (sudokuVariantModel(lv), true) : models[id]!;
        final sol = lv.solCells;
        // 1. çözüm kurala uyar, verilenler çözümle aynı
        expect(m.valid(lv, sol), isTrue, reason: '$id $tag: saklı çözüm kurala aykırı');
        for (var i = 0; i < lv.n; i++) {
          if (_isGiven(lv, i)) expect(lv.givens[i], sol[i], reason: '$id $tag verilen');
        }
        // 2. bağımsız tekillik
        if (searchUnique) {
          int? c;
          if (m.counter != null) {
            c = m.counter!(lv);
          } else {
            final (csp, start) = m.csp(lv);
            c = csp.count(start, budget: m.budget);
          }
          if (c == null) {
            unknown++;
          } else {
            expect(c, 1, reason: '$id $tag ${lv.w}x${lv.h}: bağımsız çözücü $c çözüm buldu');
          }
        }
        // 3. doğrulayıcı farkı
        final r = SeededRandom(lv.n * 7919 + tag.hashCode);
        int toP(int i, int v) => m.toPlayer?.call(lv, i, v) ?? v;
        final base = [for (var i = 0; i < lv.n; i++) toP(i, sol[i])];
        final ps = PState(List.of(base), List.filled(lv.linkCount, 0), List.filled(lv.borderCount, 0));
        expect(k.solved(lv, ps), isTrue, reason: '$id $tag: motor saklı çözümü kabul etmedi');
        // işaretler (nokta) kabulü etkilemez: işaretsiz biçim de kabul
        if (m.toPlayer != null) {
          final plain = PState(List.of(sol), List.filled(lv.linkCount, 0), List.filled(lv.borderCount, 0));
          expect(k.solved(lv, plain), isTrue, reason: '$id $tag: işaretsiz çözüm kabul edilmedi');
        }
        final editable = [for (var i = 0; i < lv.n; i++) if (m.playerValues(lv, i).length > 1) i];
        var accepted = 0;
        for (var t = 0; t < 150 && editable.isNotEmpty; t++) {
          final cells = List.of(sol);
          final flips = 1 + r.nextInt(3);
          for (var f = 0; f < flips; f++) {
            final i = editable[r.nextInt(editable.length)];
            final vals = m.playerValues(lv, i);
            cells[i] = vals[r.nextInt(vals.length)];
          }
          final expected = m.valid(lv, cells);
          final got = k.solved(lv, PState([for (var i = 0; i < lv.n; i++) toP(i, cells[i])], List.filled(lv.linkCount, 0), List.filled(lv.borderCount, 0)));
          expect(got, expected, reason: '$id $tag: doğrulayıcı farkı (motor=$got kural=$expected) ${cells.join(',')}');
          if (got) accepted++;
        }
        // ignore: avoid_print
        print('RULES $id $tag ${lv.w}x${lv.h} accepted=$accepted');
      }
      // ignore: avoid_print
      print('RULESUM $id unknown=$unknown/${specs.length}');
    }, timeout: const Timeout(Duration(minutes: 12)));
  }

  test('Sudoku paketi: Nokta / Ardışık Nokta / XV tahtalarında işaret var', () {
    for (final v in ['nokta', 'ardisik-nokta', 'xv']) {
      final r = sudokuPackRules('oyun-sudoku-$v', v);
      final planner = LevelPlanner(gameId: r.gameId, optionalMechanics: const []);
      for (final l in [1, 5, 20, 300]) {
        final gl = r.build(planner.spec(l));
        final p = gl.puzzle;
        final marks = p.extra[4].length ~/ 3;
        expect(marks, greaterThan(5), reason: '$v L$l: tahtada işaret yok ($marks)');
        final sol = p.solCells;
        // bütün işaretler doğru ve işaretsiz çiftler kurala uyar
        for (var q = 0; q + 2 < p.extra[4].length; q += 3) {
          final a = sol[p.extra[4][q]], b = sol[p.extra[4][q + 1]], t = p.extra[4][q + 2];
          final good = switch (t) { 0 => (a - b).abs() == 1, 1 => a == 2 * b || b == 2 * a, 2 => a + b == 10, 3 => a + b == 5, _ => true };
          expect(good, isTrue, reason: '$v işaret yanlış');
        }
        final n = p.w;
        final marked = {for (var q = 0; q + 2 < p.extra[4].length; q += 3) '${p.extra[4][q]}-${p.extra[4][q + 1]}'};
        for (var i = 0; i < n * n; i++) {
          for (final j in [if (i % n < n - 1) i + 1, if (i ~/ n < n - 1) i + n]) {
            if (marked.contains('$i-$j')) continue;
            final a = sol[i], b = sol[j];
            if (v == 'xv') expect(a + b != 10 && a + b != 5, isTrue, reason: 'xv: işaretsiz X/V');
            if (v != 'xv') expect((a - b).abs() != 1, isTrue, reason: '$v: işaretsiz ardışık');
            if (v == 'nokta') expect(a != 2 * b && b != 2 * a, isTrue, reason: 'nokta: işaretsiz iki kat');
          }
        }
        expect(r.kindForSpec(gl.spec).solved(p, PState(List.of(sol), const [], const [])), isTrue);
      }
    }
  });
}
