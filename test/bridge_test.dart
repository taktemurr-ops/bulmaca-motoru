import 'dart:math' as math;
import 'dart:ui' as ui;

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

/// Oyunun alt düğmesi (0 yol, 1 ahşap, 2 çelik, 3 sına) ekran konumu.
Offset buttonAt(Size size, int i) {
  final bw = math.min(110.0, (size.width - 50) / 4);
  final total = bw * 4 + 30;
  final x0 = (size.width - total) / 2;
  return Offset(x0 + i * (bw + 10) + bw / 2, size.height - 64 + 8 + (64 - 16) / 2);
}

void main() {
  const logic = BridgeLogic();

  test('metinler 33 dilde', () {
    for (final e in kBridgeTexts.entries) {
      expect(e.value.length, 33, reason: e.key);
    }
  });

  test('bölümler (1, 2, 3, 5, 10, 500, 50.000) üretilir, başvuru tasarımı bütçede ve sınamayı geçer', () {
    final rules = FreeRules(gameId: 'oyun-kopru-ustasi', logic: logic);
    final planner = LevelPlanner(gameId: rules.gameId, optionalMechanics: const []);
    var lastW = 0;
    for (final n in const [1, 2, 3, 5, 10, 500, 50000, 99999]) {
      final gl = rules.build(planner.spec(n));
      expect(gl.validation.ok, isTrue, reason: '$n ${gl.validation.reason}');
      final lv = FLevel.fromJson(gl.puzzle.toJson());
      expect(logic.check(lv), isNull);
      if (n <= 10) expect(lv.i('w'), greaterThanOrEqualTo(lastW - 1));
      lastW = lv.i('w');
    }
  });

  test('yalnız yol oynaktır; yol yoksa sınanmaz; aşırı yükte çubuk kopar', () {
    final lv = logic.make(3, SeededRandom(3));
    final sim = BridgeSim(lv);
    expect(sim.test().reason, 'road');
    for (var x = 0; x < sim.w; x++) {
      sim.members.add(BMember(BPt(x, 0), BPt(x + 1, 0), 0));
    }
    expect(sim.test().reason, 'unstable');
    // Başvuru tasarımını ahşaba indir ve yükü artır: bir çubuk kopar.
    final ref = [for (final m in lv.data['ref'] as List) BMember.fromList(m as List)];
    final heavy = FLevel(lv.kind, lv.difficulty, lv.seed, {...lv.data, 'load': 400});
    final weak = BridgeSim(heavy)..members.addAll([for (final m in ref) BMember(m.a, m.b, m.mat == 2 ? 1 : m.mat)]);
    final r = weak.test();
    expect(r.ok, isFalse);
    expect(r.reason, 'break');
    expect(r.broken, greaterThanOrEqualTo(0));
    expect(r.frames, isNotEmpty);
  });

  test('basınçta uzun çubuk daha erken burkulur', () {
    const short = BMember(BPt(0, 0), BPt(1, 0), 1);
    const long = BMember(BPt(0, 0), BPt(2, 1), 1);
    expect(BridgeSim.capacity(short, -1), BridgeSim.capacity(short, 1));
    expect(BridgeSim.capacity(long, -1), lessThan(BridgeSim.capacity(long, 1)));
  });

  test('oyun: sürükleyerek çubuk kurulur, dokununca silinir, ipuçlarıyla çözülür', () {
    final lv = logic.make(2, SeededRandom(21));
    final g = BridgeGame(lv)..size = const Size(400, 760);
    final pic = PictureRecorderCanvas();
    g.paint(pic.canvas, g.size, const FPalette(pieces: [Colors.blue], ink: Colors.black, accent: Colors.orange, colorBlind: false, reducedMotion: false, lang: 'tr'), 0);
    pic.end();
    // Sol çapadan (0,0) sağa (1,0) yol çek.
    Offset px(int x, int y) {
      final wu = g.sim.w + 3.0, hu = g.sim.height + 6.0;
      final h = math.max(100.0, g.size.height - 64 - 30);
      final cs = math.min(g.size.width / wu, h / hu);
      final o = Offset((g.size.width - cs * g.sim.w) / 2, 30 + (h - cs * hu) / 2 + (g.sim.height + 1.2) * cs);
      return o + Offset(x * cs, y * cs);
    }

    expect(g.down(px(0, 0)), isTrue);
    g.move(px(1, 0));
    g.up(Offset.infinite);
    expect(g.sim.members.length, 1);
    expect(g.sim.members.first.mat, 0);
    // Zincir: seçili düğümden dokunarak devam.
    g.down(px(2, 0));
    g.up(Offset.infinite);
    expect(g.sim.members.length, 2);
    // Çubuğa dokununca silinir.
    g.sel = null;
    final mid = (px(0, 0) + px(1, 0)) / 2;
    g.down(mid);
    g.up(Offset.infinite);
    expect(g.sim.members.length, 1);
    // İpuçlarıyla başvuru tasarımına ulaş.
    var guard = 0;
    while (g.hint() && guard++ < 200) {}
    final r = g.sim.test();
    expect(r.ok, isTrue);
    expect(g.sim.cost, lessThanOrEqualTo(g.sim.budget));
    final snap = g.save();
    final g2 = BridgeGame(lv)..load(snap);
    expect(g2.sim.members.length, g.sim.members.length);
  });

  for (final lang in const ['tr', 'ar', 'ja']) {
    testWidgets('ekran ($lang): telefon ve tablet, sınama canlandırması ve kazanma', (tester) async {
      for (final size in const [Size(393, 852), Size(1280, 800)]) {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        final rules = FreeRules(gameId: 'oyun-kopru-ustasi', logic: logic);
        final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(1));
        final out = <RoundResult>[];
        await tester.pumpWidget(MaterialApp(
          home: Directionality(
            textDirection: lang == 'ar' ? TextDirection.rtl : TextDirection.ltr,
            child: Scaffold(body: FreeView(ctx: _ctx(gl, lang, out), create: BridgeGame.new)),
          ),
        ));
        await tester.pump(const Duration(milliseconds: 100));
        expect(tester.takeException(), isNull);
        // İpucuyla tamamla, sına.
        for (var k = 0; k < 120; k++) {
          await tester.tap(find.byIcon(Icons.lightbulb_outline));
          await tester.pump(const Duration(milliseconds: 16));
        }
        final paint = find.byWidgetPredicate((w) => w is CustomPaint && w.painter.runtimeType.toString() == '_FreePainter');
        final rect = tester.getRect(paint);
        final game = ((tester.widget(paint) as CustomPaint).painter as dynamic).g as BridgeGame;
        expect(game.sim.test().ok, isTrue, reason: 'ipuçlarından sonra köprü: ${game.sim.members.length} çubuk, not ${game.note}');
        await tester.tapAt(rect.topLeft + buttonAt(rect.size, 3));
        await tester.pump();
        expect(game.res != null || game.won, isTrue, reason: 'sına düğmesi: not=${game.note} boyut=${game.size} rect=$rect');
        // Canlandırma kare başına en çok 0,05 sn ilerler.
        for (var k = 0; k < 120; k++) {
          await tester.pump(const Duration(milliseconds: 50));
        }
        await tester.pump(const Duration(seconds: 1));
        expect(tester.takeException(), isNull);
        expect(out, isNotEmpty);
        expect(out.first.won, isTrue);
        await tester.pumpWidget(const SizedBox());
        await tester.pump(const Duration(seconds: 1));
      }
      tester.view.reset();
    });
  }
}

/// Testte tuvale çizim için küçük yardımcı.
class PictureRecorderCanvas {
  final rec = ui.PictureRecorder();
  late final Canvas canvas = Canvas(rec);
  void end() => rec.endRecording().dispose();
}
