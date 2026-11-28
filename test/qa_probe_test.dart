import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/global_daily.dart';
import 'package:studio_core/core/level_plan.dart';

// QA ölçüm: bütün benzersiz türlerde çok sayıda bölümün çözüm sayısı.
void main() {
  final rules = <String, PuzzleRules>{
    for (final id in kGridKinds.keys) id: gridRules('oyun-$id', id),
    for (final v in kSudokuPack.keys) 'pack-$v': sudokuPackRules('oyun-sudoku-$v', v),
  };
  const lvls = [1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 12, 15, 20, 30, 50, 75, 100, 200, 350, 500, 1000, 2500, 10000, 50000];
  const only = String.fromEnvironment('KINDS');
  for (final e in rules.entries) {
    if (!e.value.unique) continue;
    if (only.isNotEmpty && !only.split(',').contains(e.key)) continue;
    test('QA ${e.key}', () {
      final r = e.value;
      final planner = LevelPlanner(gameId: r.gameId, optionalMechanics: const []);
      final specs = <(String, LevelSpec)>[
        for (final l in lvls) ('L$l', planner.spec(l)),
        for (var d = 0; d < 4; d++) ('D$d', r.globalDailySpec(GlobalDaily.shift('2026-11-23', d))),
      ];
      var bad = 0;
      for (final (tag, spec) in specs) {
        final sw = Stopwatch()..start();
        final gl = r.build(spec);
        final ms = sw.elapsedMilliseconds;
        final p = gl.puzzle;
        final k = r.kindForSpec(gl.spec);
        final c = k.countSolutions(p, budget: 2000000);
        if (c != 1) bad++;
        // ignore: avoid_print
        print('QAPROBE ${e.key} $tag d=${campaignDifficulty(gl.spec)} ${p.w}x${p.h} sols=$c ok=${gl.validation.ok} att=${gl.attempts} ms=$ms');
      }
      // ignore: avoid_print
      print('QASUM ${e.key} bad=$bad/${specs.length}');
    }, timeout: const Timeout(Duration(minutes: 10)));
  }
}
