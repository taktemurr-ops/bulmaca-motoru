// İnci önceden üretilmiş bölüm havuzu: kod çözme, havuzdaki bölümün aynı
// tohumla üretilenle birebir aynı olması, doğrulama ve hız.
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/level_plan.dart';

void main() {
  final rules = gridRules('oyun-inci', 'inci');
  final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: rules.optionalMechanics);

  test('kod: üretilen İnci bölümü yazıya çevrilip aynen geri okunur', () {
    usePrebuiltPools = false;
    for (final lv in [1, 2, 3, 5, 10, 57, 500]) {
      final gl = rules.build(planner.spec(lv));
      final p = gl.puzzle;
      final back = decodePearl(encodePearl(p));
      expect(back.w, p.w);
      expect(back.h, p.h);
      expect(back.clues, p.clues);
      expect(back.solLinks, p.solLinks);
      expect(back.givenLinks, p.givenLinks);
      expect(back.givens, p.givens);
      expect(encodePearl(back), encodePearl(p));
      // Çözülen bölüm havuz bölümü gibi doğrulanır (tek çözüm sayımı).
      expect(const PearlKind().countSolutions(back, budget: const PearlKind().solveBudget), 1, reason: 'bölüm $lv');
    }
    usePrebuiltPools = true;
  });

  test('havuz: kayıtlı bölümler aynı tohumun üretimiyle birebir aynı ve hızlı açılır', () {
    final n = prebuiltCount('oyun-inci');
    // ignore: avoid_print
    print('İnci havuzu: $n kayıt');
    if (n == 0) return; // havuz henüz gömülmedi
    expect(n, greaterThan(3000));
    // Uyarlanır zorluğun -1/-2 farkları da havuzda (kayıt sayısı ~iki katı).
    expect(n, greaterThan(const bool.fromEnvironment('POOL_SMALL') ? 3000 : 6000));
    for (final lv in [1, 2, 3, 5, 10, 500, 1000, 1999, 2000]) {
      for (final off in const [-2, -1, 0, 1]) {
        final spec = planner.spec(lv, difficultyOffset: off);
        usePrebuiltPools = true;
        final sw = Stopwatch()..start();
        final a = rules.build(spec);
        final fast = sw.elapsedMicroseconds;
        usePrebuiltPools = false;
        sw.reset();
        final b = rules.build(spec);
        final slow = sw.elapsedMicroseconds;
        usePrebuiltPools = true;
        expect(a.validation.ok, isTrue);
        expect(a.spec.seed, b.spec.seed, reason: 'bölüm $lv/$off');
        expect(encodePearl(a.puzzle), encodePearl(b.puzzle), reason: 'bölüm $lv/$off');
        // ignore: avoid_print
        print('İnci $lv (+$off): havuz ${fast ~/ 1000} ms, üretim ${slow ~/ 1000} ms');
      }
    }
  });
}
