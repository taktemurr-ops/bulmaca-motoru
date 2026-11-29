// İnci havuzu üretici (yalnız CI "pool" işinde: --dart-define=POOL=true).
// Kampanya 1..COUNT bölümleri için planlanan zorlukta ve uyarlanır zorluğun
// -2, -1 ve +1 farklarında, kabul edilen bölümü ve doğrulamadan geçmeyen deneme
// tohumlarını yazar. Çıktı: build/pool/inci_<SHARD>.txt
import 'dart:io';

import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

const _on = bool.fromEnvironment('POOL');
const _shard = int.fromEnvironment('SHARD');
const _shards = int.fromEnvironment('SHARDS', defaultValue: 1);
const _count = int.fromEnvironment('COUNT', defaultValue: 2000);
// Uyarlanır zorluk farkları (virgülle), ör. "-2,-1,0,1".
const _offs = String.fromEnvironment('OFFSETS', defaultValue: '-2,-1,0,1');

void main() {
  test('İnci havuzu üret', skip: !_on, timeout: const Timeout(Duration(minutes: 170)), () {
    usePrebuiltPools = false;
    final rules = gridRules('oyun-inci', 'inci');
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: rules.optionalMechanics);
    final out = StringBuffer();
    final seen = <String>{};
    final sw = Stopwatch()..start();
    for (var lv = 1 + _shard; lv <= _count; lv += _shards) {
      for (final off in [for (final x in _offs.split(',')) int.parse(x)]) {
        final spec = planner.spec(lv, difficultyOffset: off);
        final gl = rules.build(spec);
        if (gl.attempts >= 40) continue; // son çare: kolay bölüm, havuza girmez
        final d = rules.mapDifficulty(campaignDifficulty(gl.spec));
        for (var a = 0; a < gl.attempts; a++) {
          final s = a == 0 ? spec : spec.copyWith(seed: mixSeed([spec.seed, a, 4049]));
          if (seen.add('${s.seed}:$d')) out.write('${s.seed}:$d:$kPoolSkip;');
        }
        if (seen.add('${gl.spec.seed}:$d')) out.write('${gl.spec.seed}:$d:${encodePearl(gl.puzzle)};');
      }
    }
    Directory('build/pool').createSync(recursive: true);
    File('build/pool/inci_$_shard.txt').writeAsStringSync(out.toString());
    // ignore: avoid_print
    print('havuz parçası $_shard/$_shards: ${seen.length} kayıt, ${sw.elapsed}');
  });
}
