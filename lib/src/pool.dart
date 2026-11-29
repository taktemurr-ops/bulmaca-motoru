// Önceden üretilmiş bölüm havuzları: üretimi uzun süren türlerde (İnci) ilk
// 2000 kampanya bölümü derleme öncesinde üretilip pakete gömülür. Havuzdaki
// bölüm, aynı tohumla çalışma anında üretilenle birebir aynıdır (testle
// doğrulanır); bölüm açılışı beklemeden olur. Havuz CI'daki "pool" işiyle
// yenilenir (bkz. test/pool_gen_test.dart, tool/pool_build.py).
import 'core.dart';
import 'data/pearl_pool.dart';

/// Testler ve üretici havuzu kapatabilir (yeniden üretimde döngü olmasın).
bool usePrebuiltPools = true;

/// Havuz: oyun kimliği → (tür, veri). Veri satırları: "tohum:zorluk:kod".
const Map<String, (String, String)> kPrebuiltPools = {
  'oyun-inci': ('inci', kPearlPoolData),
};

/// Bilinen başarısız deneme (doğrulamadan geçmeyen tohum) işareti.
const kPoolSkip = 'x';

final Map<String, Map<int, String>> _parsed = {};

Map<int, String> _pool(String gameId) => _parsed.putIfAbsent(gameId, () {
      final p = kPrebuiltPools[gameId];
      final out = <int, String>{};
      if (p == null) return out;
      for (final line in p.$2.split(';')) {
        if (line.isEmpty) continue;
        final a = line.indexOf(':'), b = line.indexOf(':', a + 1);
        if (a < 0 || b < 0) continue;
        final seed = int.tryParse(line.substring(0, a)), d = int.tryParse(line.substring(a + 1, b));
        if (seed == null || d == null) continue;
        out[seed * 16 + d] = line.substring(b + 1);
      }
      return out;
    });

/// Havuzdaki kayıt: bölüm kodu, [kPoolSkip] ya da null (havuzda yok).
String? prebuiltEntry(String gameId, String kind, int seed, int d) {
  if (!usePrebuiltPools) return null;
  final p = kPrebuiltPools[gameId];
  if (p == null || p.$1 != kind) return null;
  return _pool(gameId)[seed * 16 + d];
}

/// Havuzdaki kayıt sayısı (testler için).
int prebuiltCount(String gameId) => _pool(gameId).length;

// ---------------------------------------------------------------- İnci kodu

const _a = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_';

/// İnci bölümü → kısa yazı: boyut, ipuçları (3 hücre / karakter), çözüm
/// bağları (6 bağ / karakter), verilen bağlar (sıra*2+değer, 2 karakter).
String encodePearl(PLevel lv) {
  final b = StringBuffer()..write(_a[lv.w]);
  for (var i = 0; i < lv.n; i += 3) {
    var v = 0;
    for (var k = 2; k >= 0; k--) {
      final c = i + k < lv.n ? lv.clues[i + k] : -1;
      v = v * 3 + (c < 0 ? 0 : c);
    }
    b.write(_a[v]);
  }
  final lc = lv.linkCount;
  for (var i = 0; i < lc; i += 6) {
    var v = 0;
    for (var k = 5; k >= 0; k--) {
      v = v * 2 + (i + k < lc && lv.solLinks[i + k] == 1 ? 1 : 0);
    }
    b.write(_a[v]);
  }
  for (var i = 0; i < lv.givenLinks.length; i++) {
    final g = lv.givenLinks[i];
    if (g < 0) continue;
    final x = i * 2 + g;
    b
      ..write(_a[x ~/ 64])
      ..write(_a[x % 64]);
  }
  return b.toString();
}

PLevel decodePearl(String s) {
  int at(int i) => _a.indexOf(s[i]);
  final n = at(0);
  final cells = n * n;
  final clues = List.filled(cells, -1);
  var p = 1;
  for (var i = 0; i < cells; i += 3) {
    var v = at(p++);
    for (var k = 0; k < 3; k++) {
      final c = v % 3;
      v ~/= 3;
      if (i + k < cells) clues[i + k] = c == 0 ? -1 : c;
    }
  }
  final lc = (n - 1) * n * 2;
  final sol = List.filled(lc, 0);
  for (var i = 0; i < lc; i += 6) {
    var v = at(p++);
    for (var k = 0; k < 6; k++) {
      if (i + k < lc) sol[i + k] = v & 1;
      v >>= 1;
    }
  }
  final given = List.filled(lc, -1);
  while (p + 1 < s.length) {
    final x = at(p) * 64 + at(p + 1);
    p += 2;
    given[x ~/ 2] = x % 2;
  }
  return PLevel(kind: 'inci', w: n, h: n, clues: clues, solLinks: sol, givens: List.filled(cells, -1), givenLinks: given);
}
