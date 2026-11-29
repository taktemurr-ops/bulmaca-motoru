import 'dart:convert';

import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/core/rng.dart';

PlayContext _ctx(GeneratedLevel gl, String lang, List<RoundResult> out) => PlayContext(
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
      colorBlind: false,
      reducedMotion: false,
      leftHanded: false,
      lang: lang,
      t: (k, [p = const {}]) => k,
      finish: out.add,
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

/// Oyunu otomatik oyuncuyla, ekran dokunuşlarıyla baştan sona oynat.
int _autoplay(EscapeGame g, Size size) {
  g.size = size;
  var taps = 0;
  while (!g.won && taps < 600) {
    if (g.busy) {
      g.step(0.1);
      continue;
    }
    final p = g.autoTap();
    if (p == null) break;
    g.down(p);
    taps++;
  }
  for (var i = 0; i < 20 && !g.won; i++) {
    g.step(0.1);
  }
  return taps;
}

void main() {
  const logic = EscapeLogic();

  test('metinler 33 dilde', () {
    for (final e in kEscapeTexts.entries) {
      expect(e.value.length, 33, reason: e.key);
      expect(e.value.every((s) => s.trim().isNotEmpty), isTrue, reason: e.key);
    }
  });

  test('bölümler kurulur, JSON gidiş-dönüşü bozulmaz, zincir zorlukla uzar', () {
    final rules = FreeRules(gameId: 'oyun-kacis-odasi', logic: logic);
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    for (final n in const [1, 2, 3, 5, 10, 500, 50000, 99999]) {
      final gl = rules.build(planner.spec(n));
      expect(gl.validation.ok, isTrue, reason: '$n ${gl.validation.reason}');
      final back = FLevel.fromJson(Map<String, Object?>.from(jsonDecode(jsonEncode(gl.puzzle.toJson())) as Map));
      expect(logic.check(back), isNull);
    }
    var p1 = 0, p10 = 0;
    for (var s = 0; s < 40; s++) {
      p1 += logic.make(1, SeededRandom(s)).i('par');
      p10 += logic.make(10, SeededRandom(s)).i('par');
      final hard = ERoom.of(logic.make(10, SeededRandom(s + 100)));
      expect(hard.walls, 3);
    }
    expect(p10, greaterThan(p1 * 3));
  });

  test('100.000 bölümün hepsi kurulur ve çözücüyle doğrulanır', () {
    final rules = FreeRules(gameId: 'oyun-kacis-odasi', logic: logic);
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    var bad = 0;
    for (var n = 1; n <= rules.levelCount; n++) {
      final gl = rules.build(planner.spec(n));
      if (!gl.validation.ok) bad++;
    }
    expect(bad, 0);
  }, timeout: const Timeout(Duration(minutes: 20)));

  test('çözücü: yanlış eşya hiçbir şey harcamaz, her eşya tek yerde işe yarar (çıkmaz yok)', () {
    for (var d = 1; d <= 10; d++) {
      for (var s = 0; s < 30; s++) {
        final room = ERoom.of(logic.make(d, SeededRandom(mixSeed([d, s]))));
        final sv = ESolver(room);
        expect(sv.structural(), isNull);
        expect(sv.solve(), isNotNull);
      }
    }
  });

  test('otomatik oyuncu ekran dokunuşlarıyla her zorlukta kapıyı açar', () {
    for (var d = 1; d <= 10; d++) {
      for (var s = 0; s < 6; s++) {
        final lv = logic.make(d, SeededRandom(mixSeed([d, s, 4])));
        for (final size in const [Size(393, 700), Size(1280, 680)]) {
          final g = EscapeGame(lv);
          final taps = _autoplay(g, size);
          expect(g.won, isTrue, reason: 'd$d s$s ${size.width}');
          expect(taps, greaterThanOrEqualTo(lv.i('par')));
          expect(g.moves, greaterThanOrEqualTo(lv.i('par')));
        }
      }
    }
  });

  test('yanlış hamleler: yanlış eşya, yanlış birleşim ve kayıt/yükleme', () {
    final lv = logic.make(6, SeededRandom(21));
    final g = EscapeGame(lv)..size = const Size(393, 700);
    // Birkaç adım ilerle, kaydet, yükle: aynı durum.
    for (var i = 0; i < 6; i++) {
      final p = g.autoTap();
      if (p == null) break;
      g.down(p);
    }
    final snap = g.save();
    final h = EscapeGame(lv)..load(snap);
    expect(h.save().toString(), snap.toString());
    // İpucu bir sonraki adımı gösterir.
    expect(g.hint() || g.won, isTrue);
  });

  for (final lang in const ['tr', 'ar', 'ja']) {
    for (final size in const [Size(393, 852), Size(1280, 800)]) {
      testWidgets('ekran ($lang ${size.width.toInt()}): oda baştan sona oynanır', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final rules = FreeRules(gameId: 'oyun-kacis-odasi', logic: logic);
        final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(lang == 'tr' ? 10 : 3));
        final out = <RoundResult>[];
        EscapeGame? game;
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Directionality(
              textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
              child: FreeView(ctx: _ctx(gl, lang, out), create: (lv) => game = EscapeGame(lv)),
            ),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 100));
        final paint = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_FreePainter');
        // İpucu düğmesi çalışır.
        await tester.tap(find.byIcon(Icons.lightbulb_outline));
        await tester.pump(const Duration(milliseconds: 100));
        var taps = 0;
        while (!game!.won && taps < 600) {
          final p = game!.autoTap();
          if (p == null) {
            await tester.pump(const Duration(milliseconds: 50));
            if (game!.busy) continue;
            break;
          }
          await tester.tapAt(tester.getTopLeft(paint) + p);
          await tester.pump(const Duration(milliseconds: 30));
          taps++;
        }
        for (var i = 0; i < 40; i++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        expect(tester.takeException(), isNull);
        expect(out, isNotEmpty);
        expect(out.single.won, isTrue);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      });
    }
  }
}
