// QA: hamle bulmacaları ve bütün türlerde geniş üretim taraması.
// - Hiçbir bölüm üretimi çökmemeli (StateError bölüm açılışında oyunu kırar).
// - Mayın Tarlası: ilk açılıştan tahmin gerektirmeden (tek nokta + alt küme
//   mantığıyla) çözülebilir olmalı; ilk dokunuş güvenli.
// - Sıralama (Su/Top/Vida/Altıgen): başlangıç çözülebilir; rastgele
//   oynanışta "hamle kalmadı" uyarısı yalnız gerçekten hamle yokken çıkar,
//   kazanılmış durumda çıkmaz.
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

void main() {
  test('bütün türler: 1–25. bölüm ve seyrek yüksek bölümler üretilir', () {
    final lv = [for (var l = 1; l <= 25; l++) l, 150, 4321, 77777];
    for (final id in kGridKinds.keys) {
      final rules = gridRules('oyun-$id', id);
      final planner = LevelPlanner(gameId: 'oyun-$id', optionalMechanics: const []);
      for (final l in lv) {
        final gl = rules.build(planner.spec(l));
        expect(gl.validation.ok, isTrue, reason: '$id L$l');
      }
    }
  }, timeout: const Timeout(Duration(minutes: 20)));

  test('Mayın Tarlası: tahminsiz çözülebilir, ilk açılış güvenli', () {
    const k = MinesKind();
    final rules = gridRules('oyun-mayin-tarlasi', 'mayin-tarlasi');
    final planner = LevelPlanner(gameId: 'oyun-mayin-tarlasi', optionalMechanics: const []);
    var guess = 0;
    for (final l in [for (var l = 1; l <= 60; l++) l, 200, 500, 1000, 5000, 20000, 50000, 99000]) {
      final p = rules.build(planner.spec(l)).puzzle;
      final start = p.extra[1][0];
      expect(p.extra[0][start], 0);
      for (final nb in p.neighbors(start, diag: true)) {
        expect(p.extra[0][nb], 0, reason: 'ilk açılışın komşusunda mayın');
      }
      if (!k.logicSolvable(p)) guess++;
      final s = k.initial(p);
      expect(k.failed(p, s), isFalse);
      expect(k.solved(p, s), isFalse);
    }
    expect(guess, 0, reason: 'tahmin gerektiren Mayın Tarlası bölümü');
  });

  test('Sıralama türleri: çözülebilir başlangıç, takılma uyarısı doğru', () {
    for (final (id, mode) in [('su-siralama', 0), ('top-siralama', 1), ('vida-sokme', 2), ('altigen-siralama', 3)]) {
      final k = SortKind(mode);
      final rules = gridRules('oyun-$id', id);
      final planner = LevelPlanner(gameId: 'oyun-$id', optionalMechanics: const []);
      for (final l in [1, 2, 3, 5, 10, 30, 100, 500, 5000, 50000]) {
        final p = rules.build(planner.spec(l)).puzzle;
        final s = k.initial(p);
        final t = SortKind.tubes(s.cells, p.w, p.h);
        final plain = [for (final tube in t) [for (final v in tube) v.abs()]];
        expect(SortKind.solvable(plain, p.h, mode, p.w, budget: 400000), isTrue, reason: '$id L$l çözülemez başlangıç');
        expect(k.solved(p, s), isFalse);
        final r = SeededRandom(l * 13 + mode);
        for (var step = 0; step < 300; step++) {
          if (k.solved(p, s)) {
            expect(k.stuck(p, s), isFalse);
            break;
          }
          final tt = SortKind.tubes(s.cells, p.w, p.h);
          final legal = <(int, int)>[];
          for (var a = 0; a < tt.length; a++) {
            for (var b = 0; b < tt.length; b++) {
              final c = [for (final x in tt) List.of(x)];
              if (SortKind.move(c, a, b, p.h, mode, p.w)) legal.add((a, b));
            }
          }
          expect(k.stuck(p, s), legal.isEmpty, reason: '$id L$l takılma uyarısı');
          if (legal.isEmpty) break;
          final (a, b) = legal[r.nextInt(legal.length)];
          expect(k.dragMove(p, s, a, b), isTrue);
          // top sayısı korunur
          expect(s.cells.where((v) => v != 0).length, p.extra[0].where((v) => v != 0).length);
        }
      }
    }
  });
}
