// Bağımsız kural testleri — mantık bulmacalarının uzun kuyruğu (QA, 29.11).
// Motorun ok()/çözücüsü kullanılmaz; her tür, yayımlanmış kural tanımından
// (Nikoli / WPF / Simon Tatham Puzzles / Wikipedia) ayrı yazılmış tam durum
// denetleyicisiyle sınanır:
//  1. saklı çözüm kurala uyar;
//  2. doğrulayıcı farkı: çözümden türetilen yüzlerce bozuk durumda (hücre,
//     bağ, kenar katmanları) motorun solved() kararı bağımsız denetimle aynı.
// Teklik ayrıca uniqueness_test.dart'ta denetlenir.
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/global_daily.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

// ------------------------------------------------------------ yardımcılar
List<int> n4(PLevel lv, int i) => lv.neighbors(i);
List<int> n8(PLevel lv, int i) => lv.neighbors(i, diag: true);

bool connectedSet(PLevel lv, Set<int> cells) {
  if (cells.isEmpty) return true;
  final seen = {cells.first};
  final q = [cells.first];
  for (var k = 0; k < q.length; k++) {
    for (final nb in n4(lv, q[k])) {
      if (cells.contains(nb) && seen.add(nb)) q.add(nb);
    }
  }
  return seen.length == cells.length;
}

List<List<int>> groupsOf(PLevel lv, List<int> label) {
  final m = <int, List<int>>{};
  for (var i = 0; i < lv.n; i++) {
    m.putIfAbsent(label[i], () => []).add(i);
  }
  return m.values.toList();
}

/// 4-bağlı bileşenler (aynı [same] değer).
List<List<int>> comps(PLevel lv, bool Function(int i) member, [bool Function(int a, int b)? same]) {
  final seen = List.filled(lv.n, false);
  final out = <List<int>>[];
  for (var i = 0; i < lv.n; i++) {
    if (seen[i] || !member(i)) continue;
    final c = [i];
    seen[i] = true;
    for (var k = 0; k < c.length; k++) {
      for (final nb in n4(lv, c[k])) {
        if (!seen[nb] && member(nb) && (same == null || same(c[k], nb))) {
          seen[nb] = true;
          c.add(nb);
        }
      }
    }
    out.add(c);
  }
  return out;
}

bool no2x2(PLevel lv, bool Function(int i) f) {
  for (var y = 0; y + 1 < lv.h; y++) {
    for (var x = 0; x + 1 < lv.w; x++) {
      final i = y * lv.w + x;
      if (f(i) && f(i + 1) && f(i + lv.w) && f(i + lv.w + 1)) return false;
    }
  }
  return true;
}

bool noAdjacent(PLevel lv, bool Function(int i) f) {
  for (var i = 0; i < lv.n; i++) {
    if (f(i) && n4(lv, i).any(f)) return false;
  }
  return true;
}

/// Bağ katmanından hücre komşuları (değer > 0 olan bağlar).
List<List<int>> linkAdj(PLevel lv, List<int> links) {
  final adj = [for (var i = 0; i < lv.n; i++) <int>[]];
  for (var l = 0; l < lv.linkCount; l++) {
    if (links[l] <= 0) continue;
    final (a, b) = lv.linkCells(l);
    adj[a].add(b);
    adj[b].add(a);
  }
  return adj;
}

/// Bağlar tek bir kapalı döngü mü; döngüdeki hücreler.
Set<int>? singleLoopCells(PLevel lv, List<int> links) {
  final adj = linkAdj(lv, links);
  final on = {for (var i = 0; i < lv.n; i++) if (adj[i].isNotEmpty) i};
  if (on.isEmpty) return null;
  if (on.any((i) => adj[i].length != 2)) return null;
  final seen = {on.first};
  final q = [on.first];
  for (var k = 0; k < q.length; k++) {
    for (final nb in adj[q[k]]) {
      if (seen.add(nb)) q.add(nb);
    }
  }
  return seen.length == on.length ? on : null;
}

int dirOf(PLevel lv, int a, int b) => b == a - lv.w ? 0 : (b == a + 1 ? 1 : (b == a + lv.w ? 2 : 3));
int step(PLevel lv, int i, int dir) {
  final x = i % lv.w, y = i ~/ lv.w;
  final (nx, ny) = switch (dir) { 0 => (x, y - 1), 1 => (x + 1, y), 2 => (x, y + 1), _ => (x - 1, y) };
  return nx < 0 || ny < 0 || nx >= lv.w || ny >= lv.h ? -1 : ny * lv.w + nx;
}

/// Kenar katmanından bölgeler; iç kenar çizgisi bölge içinde kalırsa null.
List<int>? regionsFromBorders(PLevel lv, List<int> b) {
  final reg = List.filled(lv.n, -1);
  var id = 0;
  for (var i = 0; i < lv.n; i++) {
    if (reg[i] >= 0) continue;
    reg[i] = id;
    final q = [i];
    for (var k = 0; k < q.length; k++) {
      for (final nb in n4(lv, q[k])) {
        if (reg[nb] < 0 && b[lv.edgeBetween(q[k], nb)] != 1) {
          reg[nb] = id;
          q.add(nb);
        }
      }
    }
    id++;
  }
  for (var e = 0; e < lv.borderCount; e++) {
    final (a, c) = lv.edgeCells(e);
    if (a < 0 || c < 0) continue;
    if (b[e] == 1 && reg[a] == reg[c]) return null; // sarkan çizgi
  }
  return reg;
}

// ------------------------------------------------------------ denetleyiciler
typedef Rule = bool Function(PLevel lv, List<int> c, List<int> l, List<int> b);

bool heyawake(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => c[i] == 1;
  if (!noAdjacent(lv, sh)) return false;
  if (!connectedSet(lv, {for (var i = 0; i < lv.n; i++) if (!sh(i)) i})) return false;
  for (var i = 0; i < lv.n; i++) {
    if (lv.clues[i] < 0) continue;
    final room = [for (var j = 0; j < lv.n; j++) if (lv.regions[j] == lv.regions[i]) j];
    if (room.where(sh).length != lv.clues[i]) return false;
  }
  // beyaz düz şerit iki oda sınırını geçemez
  for (final horiz in [true, false]) {
    for (var a = 0; a < (horiz ? lv.h : lv.w); a++) {
      var rooms = <int>[];
      for (var k = 0; k <= (horiz ? lv.w : lv.h); k++) {
        final inside = k < (horiz ? lv.w : lv.h);
        final i = horiz ? a * lv.w + k : k * lv.w + a;
        if (!inside || sh(i)) {
          rooms = [];
          continue;
        }
        if (rooms.isEmpty || rooms.last != lv.regions[i]) rooms.add(lv.regions[i]);
        if (rooms.length > 2) return false;
      }
    }
  }
  return true;
}

Rule sight(bool self) => (lv, c, l, b) {
      bool sh(int i) => c[i] == 1;
      if (!noAdjacent(lv, sh)) return false;
      if (!connectedSet(lv, {for (var i = 0; i < lv.n; i++) if (!sh(i)) i})) return false;
      for (var i = 0; i < lv.n; i++) {
        if (lv.clues[i] < 0) continue;
        if (sh(i)) return false;
        var cnt = self ? 1 : 0;
        for (var d = 0; d < 4; d++) {
          var j = step(lv, i, d);
          while (j >= 0 && !sh(j)) {
            cnt++;
            j = step(lv, j, d);
          }
        }
        if (cnt != lv.clues[i]) return false;
      }
      return true;
    };

bool lightUp(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool wall(int i) => lv.clues[i] >= 0;
  bool bulb(int i) => !wall(i) && c[i] == 1;
  for (var i = 0; i < lv.n; i++) {
    if (wall(i) && c[i] == 1) return false;
    if (wall(i) && lv.clues[i] <= 4 && n4(lv, i).where(bulb).length != lv.clues[i]) return false;
    if (wall(i)) continue;
    var lit = bulb(i);
    for (var d = 0; d < 4; d++) {
      var j = step(lv, i, d);
      while (j >= 0 && !wall(j)) {
        if (bulb(j)) {
          if (bulb(i)) return false; // ampuller birbirini görür
          lit = true;
        }
        j = step(lv, j, d);
      }
    }
    if (!lit) return false;
  }
  return true;
}

bool mosaic(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var i = 0; i < lv.n; i++) {
    if (lv.clues[i] < 0) continue;
    if ([i, ...n8(lv, i)].where((j) => c[j] == 1).length != lv.clues[i]) return false;
  }
  return true;
}

bool kakurasu(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var y = 0; y < lv.h; y++) {
    var s = 0;
    for (var x = 0; x < lv.w; x++) {
      if (c[y * lv.w + x] == 1) s += x + 1;
    }
    if (s != lv.extra[0][y]) return false;
  }
  for (var x = 0; x < lv.w; x++) {
    var s = 0;
    for (var y = 0; y < lv.h; y++) {
      if (c[y * lv.w + x] == 1) s += y + 1;
    }
    if (s != lv.extra[1][x]) return false;
  }
  return true;
}

bool sumplete(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var y = 0; y < lv.h; y++) {
    var s = 0;
    for (var x = 0; x < lv.w; x++) {
      if (c[y * lv.w + x] != 1) s += lv.clues[y * lv.w + x];
    }
    if (s != lv.extra[0][y]) return false;
  }
  for (var x = 0; x < lv.w; x++) {
    var s = 0;
    for (var y = 0; y < lv.h; y++) {
      if (c[y * lv.w + x] != 1) s += lv.clues[y * lv.w + x];
    }
    if (s != lv.extra[1][x]) return false;
  }
  return true;
}

bool lineCounts(PLevel lv, bool Function(int i) on, List<int> rows, List<int> cols) {
  for (var y = 0; y < lv.h; y++) {
    if (rows[y] >= 0 && [for (var x = 0; x < lv.w; x++) y * lv.w + x].where(on).length != rows[y]) return false;
  }
  for (var x = 0; x < lv.w; x++) {
    if (cols[x] >= 0 && [for (var y = 0; y < lv.h; y++) y * lv.w + x].where(on).length != cols[x]) return false;
  }
  return true;
}

bool fleet(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => c[i] == 1;
  for (var i = 0; i < lv.n; i++) {
    if (!sh(i)) continue;
    final x = i % lv.w, y = i ~/ lv.w;
    for (final j in n8(lv, i)) {
      if (sh(j) && j % lv.w != x && j ~/ lv.w != y) return false; // çapraz değme
    }
  }
  if (!lineCounts(lv, sh, lv.extra[0], lv.extra[1])) return false;
  final ships = <int>[];
  for (final g in comps(lv, sh)) {
    final xs = g.map((i) => i % lv.w).toSet(), ys = g.map((i) => i ~/ lv.w).toSet();
    if (xs.length > 1 && ys.length > 1) return false;
    ships.add(g.length);
  }
  ships.sort();
  final want = List.of(lv.extra[2])..sort();
  return ships.join(',') == want.join(',');
}

bool aquarium(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool wet(int i) => c[i] == 1;
  if (!lineCounts(lv, wet, lv.extra[0], lv.extra[1])) return false;
  for (final tank in groupsOf(lv, lv.regions)) {
    // su seviyesi: dolu en üst satır; bu satır ve altındaki bütün hücreler dolu, üstü boş
    final wetRows = tank.where(wet).map((i) => i ~/ lv.w);
    if (wetRows.isEmpty) continue;
    final top = wetRows.reduce((a, b) => a < b ? a : b);
    for (final i in tank) {
      if (wet(i) != (i ~/ lv.w >= top)) return false;
    }
  }
  return true;
}

bool norinori(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => c[i] == 1;
  for (final g in groupsOf(lv, lv.regions)) {
    if (g.where(sh).length != 2) return false;
  }
  for (var i = 0; i < lv.n; i++) {
    if (sh(i) && n4(lv, i).where(sh).length != 1) return false;
  }
  return true;
}

String tetroShape(PLevel lv, List<int> cells) {
  // biçim sınıfı: dönme + ayna altında en küçük normal biçim
  var pts = [for (final i in cells) (i % lv.w, i ~/ lv.w)];
  String norm(List<(int, int)> p) {
    final mx = p.map((e) => e.$1).reduce((a, b) => a < b ? a : b), my = p.map((e) => e.$2).reduce((a, b) => a < b ? a : b);
    final q = [for (final e in p) '${e.$1 - mx},${e.$2 - my}']..sort();
    return q.join(';');
  }

  final forms = <String>[];
  for (var m = 0; m < 2; m++) {
    for (var r = 0; r < 4; r++) {
      forms.add(norm(pts));
      pts = [for (final e in pts) (-e.$2, e.$1)];
    }
    pts = [for (final e in pts) (-e.$1, e.$2)];
  }
  forms.sort();
  return forms.first;
}

bool lits(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => c[i] == 1;
  final shapeOf = <int, String>{};
  for (final g in groupsOf(lv, lv.regions)) {
    final s = g.where(sh).toList();
    if (s.length != 4 || !connectedSet(lv, s.toSet())) return false;
    shapeOf[lv.regions[g.first]] = tetroShape(lv, s);
  }
  for (var i = 0; i < lv.n; i++) {
    if (!sh(i)) continue;
    for (final j in n4(lv, i)) {
      if (sh(j) && lv.regions[j] != lv.regions[i] && shapeOf[lv.regions[j]] == shapeOf[lv.regions[i]]) return false;
    }
  }
  return no2x2(lv, sh) && connectedSet(lv, {for (var i = 0; i < lv.n; i++) if (sh(i)) i});
}

bool tapa(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => c[i] == 1;
  const ring = [(-1, -1), (0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0)];
  for (var i = 0; i < lv.n; i++) {
    final code = lv.extra[0][i];
    if (code < 0) continue;
    if (sh(i)) return false;
    final x = i % lv.w, y = i ~/ lv.w;
    final vals = [
      for (final (dx, dy) in ring)
        (x + dx >= 0 && y + dy >= 0 && x + dx < lv.w && y + dy < lv.h && sh((y + dy) * lv.w + x + dx))
    ];
    final runs = <int>[];
    if (vals.every((v) => v)) {
      runs.add(8);
    } else {
      final start = vals.indexOf(false);
      var run = 0;
      for (var k = 1; k <= 8; k++) {
        if (vals[(start + k) % 8]) {
          run++;
        } else if (run > 0) {
          runs.add(run);
          run = 0;
        }
      }
    }
    final clue = List.of(lv.extra[1 + code]);
    runs.sort();
    clue.sort();
    if (clue.isEmpty ? runs.isNotEmpty : runs.join(',') != clue.join(',')) {
      if (!(clue.length == 1 && clue[0] == 0 && runs.isEmpty)) return false;
    }
  }
  return no2x2(lv, sh) && connectedSet(lv, {for (var i = 0; i < lv.n; i++) if (sh(i)) i});
}

bool magnets(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var i = 0; i < lv.n; i++) {
    if (c[i] < 1 || c[i] > 3) return false;
    final mate = n4(lv, i).where((j) => lv.regions[j] == lv.regions[i]).toList();
    if (mate.length != 1) return false;
    final a = c[i], d = c[mate.first];
    if ((a == 3) != (d == 3)) return false;
    if (a != 3 && a == d) return false;
    if (a != 3 && n4(lv, i).any((j) => c[j] == a)) return false;
  }
  return lineCounts(lv, (i) => c[i] == 1, lv.extra[0], lv.extra[2]) && lineCounts(lv, (i) => c[i] == 2, lv.extra[1], lv.extra[3]);
}

bool queens(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final q = [for (var i = 0; i < lv.n; i++) if (c[i] == 1) i];
  if (q.length != lv.w) return false;
  for (var a = 0; a < q.length; a++) {
    for (var d = a + 1; d < q.length; d++) {
      final ax = q[a] % lv.w, ay = q[a] ~/ lv.w, bx = q[d] % lv.w, by = q[d] ~/ lv.w;
      if (ax == bx || ay == by || (ax - bx).abs() == (ay - by).abs()) return false;
    }
  }
  return true;
}

bool slither(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var i = 0; i < lv.n; i++) {
    if (lv.clues[i] >= 0 && lv.cellEdges(i).where((e) => b[e] == 1).length != lv.clues[i]) return false;
  }
  // köşe dereceleri 0/2 ve tek bağlı döngü
  final vw = lv.w + 1;
  final adj = <int, List<int>>{};
  for (var e = 0; e < lv.borderCount; e++) {
    if (b[e] != 1) continue;
    final (p, q) = lv.edgeVertices(e);
    adj.putIfAbsent(p, () => []).add(q);
    adj.putIfAbsent(q, () => []).add(p);
  }
  if (adj.isEmpty || adj.values.any((v) => v.length != 2)) return false;
  final seen = {adj.keys.first};
  final st = [adj.keys.first];
  for (var k = 0; k < st.length; k++) {
    for (final nb in adj[st[k]]!) {
      if (seen.add(nb)) st.add(nb);
    }
  }
  return seen.length == adj.length && vw > 0;
}

bool pearl(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final loop = singleLoopCells(lv, l);
  if (loop == null) return false;
  final adj = linkAdj(lv, l);
  bool straight(int i) => adj[i].length == 2 && (adj[i][0] - i) == -(adj[i][1] - i);
  for (var i = 0; i < lv.n; i++) {
    final k = lv.clues[i];
    if (k <= 0) continue;
    if (!loop.contains(i)) return false;
    if (k == 1) {
      if (!straight(i)) return false;
      if (straight(adj[i][0]) && straight(adj[i][1])) return false;
    } else {
      if (straight(i)) return false;
      for (final nb in adj[i]) {
        if (!straight(nb)) return false;
        // komşu, siyah inciden uzaklaşan yönde düz devam eder
        if (!adj[nb].contains(i)) return false;
      }
    }
  }
  return true;
}

bool yajilin(PLevel lv, List<int> c, List<int> l, List<int> b) {
  bool sh(int i) => lv.clues[i] < 0 && c[i] == 1;
  if (!noAdjacent(lv, sh)) return false;
  final adj = linkAdj(lv, l);
  final must = {for (var i = 0; i < lv.n; i++) if (lv.clues[i] < 0 && !sh(i)) i};
  for (var i = 0; i < lv.n; i++) {
    if (!must.contains(i) && adj[i].isNotEmpty) return false;
  }
  final loop = singleLoopCells(lv, l);
  if (loop == null || loop.length != must.length) return false;
  for (var i = 0; i < lv.n; i++) {
    if (lv.clues[i] < 0) continue;
    var cnt = 0;
    var j = step(lv, i, lv.extra[0][i]);
    while (j >= 0) {
      if (sh(j)) cnt++;
      j = step(lv, j, lv.extra[0][i]);
    }
    if (cnt != lv.clues[i]) return false;
  }
  return true;
}

bool tracks(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final a = lv.extra[2][0], z = lv.extra[2][1];
  final adj = linkAdj(lv, l);
  for (var i = 0; i < lv.n; i++) {
    final deg = adj[i].length + (i == a || i == z ? 1 : 0);
    if (deg != 0 && deg != 2) return false;
  }
  // a'dan z'ye tek yol, başka parça yok
  final seen = {a};
  final q = [a];
  for (var k = 0; k < q.length; k++) {
    for (final nb in adj[q[k]]) {
      if (seen.add(nb)) q.add(nb);
    }
  }
  if (!seen.contains(z)) return false;
  final used = {for (var i = 0; i < lv.n; i++) if (adj[i].isNotEmpty || i == a || i == z) i};
  if (used.length != seen.length) return false;
  var edges = 0;
  for (final v in l) {
    if (v > 0) edges++;
  }
  if (edges != used.length - 1) return false; // yol (döngüsüz)
  return lineCounts(lv, used.contains, lv.extra[0], lv.extra[1]);
}

bool bridges(PLevel lv, List<int> c, List<int> l, List<int> b) {
  int lk(int i, int d) {
    final j = step(lv, i, d);
    return j < 0 ? 0 : l[lv.linkBetween(i, j)];
  }

  for (var i = 0; i < lv.n; i++) {
    final vals = [for (var d = 0; d < 4; d++) lk(i, d)];
    if (vals.any((v) => v < 0 || v > 2)) return false;
    if (lv.clues[i] >= 0) {
      if (vals.fold<int>(0, (s, v) => s + v) != lv.clues[i]) return false;
    } else {
      if (vals[0] != vals[2] || vals[1] != vals[3]) return false; // köprü düz geçer
      if (vals[0] > 0 && vals[1] > 0) return false; // kesişme yok
    }
  }
  final islands = {for (var i = 0; i < lv.n; i++) if (lv.clues[i] >= 0) i};
  final adj = linkAdj(lv, l);
  final seen = {islands.first};
  final q = [islands.first];
  for (var k = 0; k < q.length; k++) {
    for (final nb in adj[q[k]]) {
      if (seen.add(nb)) q.add(nb);
    }
  }
  return islands.every(seen.contains);
}

Rule pathLink({required bool fill, required bool single}) => (lv, c, l, b) {
      final adj = linkAdj(lv, l);
      for (var i = 0; i < lv.n; i++) {
        final k = lv.clues[i];
        final d = adj[i].length;
        if (k == -2) {
          if (d != 0) return false;
        } else if (k > 0) {
          if (d != 1) return false;
        } else if (fill || single) {
          if (d != 2) return false;
        } else if (d != 0 && d != 2) {
          return false;
        }
      }
      // her bileşen iki uçlu yol, uçlar aynı kimlik (tek çizgide 1 ve 2)
      for (final g in comps(lv, (i) => adj[i].isNotEmpty, (a, bb) => adj[a].contains(bb))) {
        final ends = g.where((i) => lv.clues[i] > 0).toList();
        if (ends.length != 2) return false;
        if (single ? !(ends.map((i) => lv.clues[i]).toSet().containsAll({1, 2})) : lv.clues[ends[0]] != lv.clues[ends[1]]) return false;
        var e = 0;
        for (final i in g) {
          e += adj[i].length;
        }
        if (e ~/ 2 != g.length - 1) return false; // döngü yok
      }
      final ids = {for (var i = 0; i < lv.n; i++) if (lv.clues[i] > 0) lv.clues[i]};
      final paths = comps(lv, (i) => adj[i].isNotEmpty, (a, bb) => adj[a].contains(bb)).length;
      return single ? paths == 1 : paths == ids.length;
    };

bool slant(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final vw = lv.w + 1, nv = vw * (lv.h + 1);
  final deg = List.filled(nv, 0);
  final parent = List.generate(nv, (i) => i);
  int find(int x) => parent[x] == x ? x : (parent[x] = find(parent[x]));
  for (var i = 0; i < lv.n; i++) {
    final x = i % lv.w, y = i ~/ lv.w;
    if (c[i] != 1 && c[i] != 2) return false;
    final (p, q) = c[i] == 1 ? ((y + 1) * vw + x, y * vw + x + 1) : (y * vw + x, (y + 1) * vw + x + 1);
    deg[p]++;
    deg[q]++;
    if (find(p) == find(q)) return false; // kapalı döngü
    parent[find(p)] = find(q);
  }
  for (var v = 0; v < nv; v++) {
    if (lv.extra[0][v] >= 0 && deg[v] != lv.extra[0][v]) return false;
  }
  return true;
}

bool galaxies(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final reg = regionsFromBorders(lv, b);
  if (reg == null) return false;
  final dots = lv.extra[0];
  final owner = <int, int>{};
  for (var k = 0; k + 1 < dots.length; k += 2) {
    final dx = dots[k], dy = dots[k + 1]; // 2x+1 = hücre ortası
    final cells = <int>{
      for (final cx in [(dx - 1) ~/ 2, dx ~/ 2])
        for (final cy in [(dy - 1) ~/ 2, dy ~/ 2])
          if (cx >= 0 && cy >= 0 && cx < lv.w && cy < lv.h && (2 * cx + 1 - dx).abs() <= 1 && (2 * cy + 1 - dy).abs() <= 1) cy * lv.w + cx
    };
    final g = reg[cells.first];
    if (cells.any((x) => reg[x] != g) || owner.containsKey(g)) return false;
    owner[g] = k;
    for (var i = 0; i < lv.n; i++) {
      if (reg[i] != g) continue;
      final ox = dx - (i % lv.w) - 1, oy = dy - (i ~/ lv.w) - 1; // 180° eş
      if (ox < 0 || oy < 0 || ox >= lv.w || oy >= lv.h || reg[oy * lv.w + ox] != g) return false;
    }
  }
  return reg.toSet().every(owner.containsKey);
}

bool fence(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final reg = regionsFromBorders(lv, b);
  if (reg == null) return false;
  for (var i = 0; i < lv.n; i++) {
    if (lv.clues[i] >= 0 && lv.cellEdges(i).where((e) => b[e] == 1).length != lv.clues[i]) return false;
  }
  return groupsOf(lv, reg).every((g) => g.length == lv.param);
}

bool rects(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final reg = regionsFromBorders(lv, b);
  if (reg == null) return false;
  for (final g in groupsOf(lv, reg)) {
    final xs = g.map((i) => i % lv.w), ys = g.map((i) => i ~/ lv.w);
    final w = xs.reduce((a, b) => a > b ? a : b) - xs.reduce((a, b) => a < b ? a : b) + 1;
    final h = ys.reduce((a, b) => a > b ? a : b) - ys.reduce((a, b) => a < b ? a : b) + 1;
    if (w * h != g.length) return false;
    final nums = g.where((i) => lv.clues[i] > 0).toList();
    if (nums.length != 1 || lv.clues[nums.first] != g.length) return false;
  }
  return true;
}

bool dominosa(PLevel lv, List<int> c, List<int> l, List<int> b) {
  final adj = linkAdj(lv, l);
  if (adj.any((a) => a.length != 1)) return false;
  final used = <String>{};
  for (var i = 0; i < lv.n; i++) {
    final j = adj[i].first;
    if (j < i) continue;
    final x = lv.clues[i] < lv.clues[j] ? lv.clues[i] : lv.clues[j], y = lv.clues[i] < lv.clues[j] ? lv.clues[j] : lv.clues[i];
    if (!used.add('$x-$y')) return false;
  }
  return true;
}

bool pipes(PLevel lv, List<int> c, List<int> l, List<int> b) {
  int mask(int i) {
    var m = lv.clues[i];
    for (var t = 0; t < c[i] % 4; t++) {
      m = ((m << 1) | (m >> 3)) & 15; // saat yönünde 90°
    }
    return m;
  }

  final adj = [for (var i = 0; i < lv.n; i++) <int>[]];
  for (var i = 0; i < lv.n; i++) {
    for (var d = 0; d < 4; d++) {
      if (mask(i) & (1 << d) == 0) continue;
      final j = step(lv, i, d);
      if (j < 0 || mask(j) & (1 << ((d + 2) % 4)) == 0) return false; // açık uç
      adj[i].add(j);
    }
  }
  final seen = {0};
  final q = [0];
  for (var k = 0; k < q.length; k++) {
    for (final nb in adj[q[k]]) {
      if (seen.add(nb)) q.add(nb);
    }
  }
  return seen.length == lv.n;
}

bool mapColor(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (var i = 0; i < lv.n; i++) {
    if (c[i] < 1 || c[i] > 4) return false;
    for (final j in n4(lv, i)) {
      if ((lv.regions[j] == lv.regions[i]) != (c[j] == c[i])) return false;
    }
  }
  return true;
}

Rule numberPath(int adjacency) => (lv, c, l, b) {
      const dirs = [(0, -1), (1, -1), (1, 0), (1, 1), (0, 1), (-1, 1), (-1, 0), (-1, -1)];
      final active = [for (var i = 0; i < lv.n; i++) if (lv.clues[i] != -2) i];
      final pos = <int, int>{};
      for (final i in active) {
        if (c[i] < 1 || c[i] > active.length || pos.containsKey(c[i])) return false;
        pos[c[i]] = i;
      }
      for (var k = 1; k < active.length; k++) {
        final a = pos[k]!, z = pos[k + 1]!;
        final dx = z % lv.w - a % lv.w, dy = z ~/ lv.w - a ~/ lv.w;
        final ok = switch (adjacency) {
          0 => dx.abs() <= 1 && dy.abs() <= 1,
          1 => (dx.abs() == 1 && dy.abs() == 2) || (dx.abs() == 2 && dy.abs() == 1),
          _ => () {
              final d = lv.extra[0][a];
              if (d < 0) return false;
              final (ux, uy) = dirs[d];
              final t = dx.abs() > dy.abs() ? dx.abs() : dy.abs();
              return t > 0 && dx == ux * t && dy == uy * t;
            }(),
        };
        if (!ok) return false;
      }
      return true;
    };

bool fillomino(PLevel lv, List<int> c, List<int> l, List<int> b) {
  if (c.any((v) => v < 1)) return false;
  for (final g in comps(lv, (_) => true, (a, bb) => c[a] == c[bb])) {
    if (g.length != c[g.first]) return false;
  }
  return true;
}

bool suguru(PLevel lv, List<int> c, List<int> l, List<int> b) {
  for (final g in groupsOf(lv, lv.regions)) {
    final vals = g.map((i) => c[i]).toList()..sort();
    if (vals.join(',') != [for (var k = 1; k <= g.length; k++) k].join(',')) return false;
  }
  for (var i = 0; i < lv.n; i++) {
    if (n8(lv, i).any((j) => c[j] == c[i])) return false;
  }
  return true;
}

final rulesById = <String, Rule>{
  'heyawake': heyawake,
  'menzil': sight(true),
  'kuromasu': sight(false),
  'isik-yak': lightUp,
  'mozaik': mosaic,
  'kakurasu': kakurasu,
  'sumplete': sumplete,
  'gemiler': fleet,
  'akvaryum': aquarium,
  'norinori': norinori,
  'lits': lits,
  'tapa': tapa,
  'miknatislar': magnets,
  'sekiz-vezir': queens,
  'slitherlink': slither,
  'inci': pearl,
  'yajilin': yajilin,
  'raylar': tracks,
  'kopruler': bridges,
  'renk-akisi': pathLink(fill: true, single: false),
  'sayi-baglama': pathLink(fill: false, single: false),
  'tek-cizgi': pathLink(fill: true, single: true),
  'egik-cizgi': slant,
  'galaksiler': galaxies,
  'cit': fence,
  'dikdortgenler': rects,
  'dominosa': dominosa,
  'boru-dondurme': pipes,
  'harita-boyama': mapColor,
  'sayi-yolu': numberPath(0),
  'at-turu': numberPath(1),
  'tabela': numberPath(2),
  'fillomino': fillomino,
  'suguru': suguru,
};

void main() {
  const lvls = [1, 2, 3, 5, 8, 12, 50, 500, 5000, 50000];
  for (final e in rulesById.entries) {
    final id = e.key;
    test('kural (bağımsız): $id', () {
      final rules = gridRules('oyun-$id', id);
      final planner = LevelPlanner(gameId: 'oyun-$id', optionalMechanics: const []);
      final specs = [for (final l in lvls) planner.spec(l), rules.globalDailySpec(GlobalDaily.shift('2026-11-23', 1))];
      var accepted = 0, total = 0;
      for (final spec in specs) {
        final gl = rules.build(spec);
        final lv = gl.puzzle;
        final k = rules.kindForSpec(gl.spec);
        List<int> cellsOf(PLevel p) => p.solCells.isEmpty ? List.filled(p.n, 0) : List.of(p.solCells);
        final sc = cellsOf(lv);
        final sl = lv.solLinks.isEmpty ? List.filled(lv.linkCount, 0) : List.of(lv.solLinks);
        final sb = lv.solBorders.isEmpty ? List.filled(lv.borderCount, 0) : List.of(lv.solBorders);
        expect(e.value(lv, sc, sl, sb), isTrue, reason: '$id L${spec.levelId}: saklı çözüm kurala aykırı');
        expect(k.solved(lv, PState(List.of(sc), List.of(sl), List.of(sb))), isTrue, reason: '$id: motor saklı çözümü reddetti');
        final r = SeededRandom(spec.seed);
        final cellIdx = [
          if (k.cellInput != CellInput.none)
            for (var i = 0; i < lv.n; i++) if (k.tapCell(lv, i) && (lv.givens.isEmpty || lv.givens[i] < 0)) i
        ];
        final linkIdx = [if (k.usesLinks) for (var x = 0; x < lv.linkCount; x++) x];
        final borderIdx = [
          if (k.usesBorders)
            for (var x = 0; x < lv.borderCount; x++)
              if (!(k.outerBordersFixed && (lv.edgeCells(x).$1 < 0 || lv.edgeCells(x).$2 < 0))) x
        ];
        for (var t = 0; t < 150; t++) {
          final c = List.of(sc), ll = List.of(sl), bb = List.of(sb);
          final flips = 1 + r.nextInt(3);
          for (var f = 0; f < flips; f++) {
            final layers = [if (cellIdx.isNotEmpty) 0, if (linkIdx.isNotEmpty) 1, if (borderIdx.isNotEmpty) 2];
            switch (layers[r.nextInt(layers.length)]) {
              case 0:
                final i = cellIdx[r.nextInt(cellIdx.length)];
                c[i] = r.nextInt(k.cellStates(lv));
              case 1:
                final x = linkIdx[r.nextInt(linkIdx.length)];
                ll[x] = r.nextInt(k.linkStates);
              default:
                final x = borderIdx[r.nextInt(borderIdx.length)];
                bb[x] = 1 - bb[x];
            }
          }
          final player = PState(c, ll, bb);
          final n = k.normalized(lv, player);
          final unknown = (k.cellInput == CellInput.digits || k.zeroUnknown) && k.solveCells && n.cells.contains(-1);
          final expected = !unknown && e.value(lv, n.cells, n.links, [for (final v in bb) v == 1 ? 1 : 0]);
          final got = k.solved(lv, player);
          expect(got, expected, reason: '$id L${spec.levelId}: doğrulayıcı farkı motor=$got kural=$expected\nc=${c.join(',')}\nl=${ll.join(',')}\nb=${bb.join(',')}');
          total++;
          if (got) accepted++;
        }
      }
      // ignore: avoid_print
      print('LOGIC $id kabul=$accepted/$total');
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
