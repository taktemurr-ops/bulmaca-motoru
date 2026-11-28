// QA: birden çok çözümü olan türlerde ipucu oyuncunun mevcut durumundan
// hesaplanır. İpuçlarını art arda uygulamak her zaman çözüme götürmeli;
// oyuncunun saklı çözümden farklı ama doğru tahtasında ipucu "yanlış"
// göstermemeli; hatalı hamle varsa onu düzeltmeli.
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

void apply(PuzzleKind k, PLevel lv, PState s, (int, int, int) h) {
  final (layer, i, v) = h;
  if (layer == 0) {
    v < 0 ? k.onTap(lv, s, i) : s.cells[i] = v;
  } else if (layer == 1) {
    s.links[i] = v;
  } else {
    s.borders[i] = v;
  }
}

void main() {
  for (final id in ['isiklari-sondur', 'cevir', 'boru-dondurme', 'galaksiler', 'cit']) {
    test('durumdan ipucu: $id', () {
      final rules = gridRules('oyun-$id', id);
      final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
      for (final l in [1, 2, 3, 5, 10, 50, 500, 5000]) {
        final gl = rules.build(planner.spec(l));
        final lv = gl.puzzle;
        final k = rules.kindForSpec(gl.spec);
        final r = SeededRandom(l * 7 + 3);
        for (var trial = 0; trial < 3; trial++) {
          final s = k.initial(lv);
          // biraz rastgele (yanlış olabilir) oyuncu hamlesi
          for (var t = 0; t < trial * 3; t++) {
            if (k.usesBorders) {
              final e = r.nextInt(lv.borderCount);
              final (a, b) = lv.edgeCells(e);
              if (a >= 0 && b >= 0) s.borders[e] = 1 - (s.borders[e] == 1 ? 1 : 0);
            } else {
              k.onTap(lv, s, r.nextInt(lv.n));
            }
          }
          var steps = 0;
          final limit = 4 * (lv.n + lv.borderCount);
          while (!k.solved(lv, s) && steps++ < limit) {
            final h = k.stateHint(lv, s);
            expect(h, isNotNull, reason: '$id L$l: çözülmemiş tahtada ipucu yok');
            apply(k, lv, s, h!);
          }
          expect(k.solved(lv, s), isTrue, reason: '$id L$l: ipuçları çözüme götürmedi');
          expect(k.stateHint(lv, s), isNull, reason: '$id L$l: çözülmüş tahtada ipucu');
        }
      }
    }, timeout: const Timeout(Duration(minutes: 10)));
  }

  test('Boru Döndürme: simetrik parçada farklı ama doğru döndürme için ipucu yok', () {
    final rules = gridRules('oyun-boru-dondurme', 'boru-dondurme');
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    final lv = rules.build(planner.spec(20)).puzzle;
    const k = PipeKind();
    final s = PState(List.filled(lv.n, 0), List.filled(lv.linkCount, 0), List.filled(lv.borderCount, 0));
    var changed = 0;
    for (var i = 0; i < lv.n; i++) {
      final m = lv.clues[i];
      if (m == 5 || m == 10 || m == 15) {
        s.cells[i] = 2; // düz boru ve haç 180° döndürülünce aynı
        changed++;
      }
    }
    expect(k.solved(lv, s), isTrue);
    expect(k.stateHint(lv, s), isNull, reason: 'doğru tahtada ipucu gösterilmemeli ($changed simetrik parça)');
  });
}
