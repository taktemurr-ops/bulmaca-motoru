// EK6 deneyim: bulmacalarda ekran okuyucu hücre adları, hamle kaydı ve
// çözüme göre koç değerlendirmesi.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:bulmaca_motoru/bulmaca_motoru.dart';
import 'package:bulmaca_motoru/src/studio_chrome.dart';
import 'package:studio_core/app/game_api.dart';
import 'package:studio_core/core/game_rules.dart';
import 'package:studio_core/core/level_plan.dart';
import 'package:studio_core/experience/replay.dart';

PlayContext _ctx(GeneratedLevel gl, PlayExtras x) => PlayContext(
      extrasOrNull: x,
      spec: gl.spec,
      generated: gl,
      resume: const {},
      pieceColors: const [Color(0xFF3E6FB0), Color(0xFFC8553D)],
      background: const [Color(0xFF1A2E5C), Color(0xFF3A6FC4)],
      colorBlind: false,
      reducedMotion: true,
      leftHanded: false,
      lang: x.lang,
      t: (k, [p = const {}]) => k,
      finish: (_) {},
      saveResume: (_) {},
      requestHint: () async => true,
      requestBooster: () async => true,
      requestContinue: () async => false,
      sfx: (_) {},
    );

Widget _host(Widget child) => MaterialApp(
      theme: ThemeData(brightness: Brightness.light, extensions: const [StudioLook()]),
      home: Scaffold(body: SafeArea(child: child)),
    );

Finder _sem(RegExp re) => find.byWidgetPredicate((w) => w is Semantics && re.hasMatch(w.properties.label ?? ''));

void main() {
  for (final (id, lang, re) in [
    ('nonogram', 'tr', RegExp(r'^Satır \d+, sütun \d+: ')),
    ('binairo', 'en', RegExp(r'^Row \d+, column \d+: ')),
  ]) {
    testWidgets('$id: hücreler adıyla okunur; ekran okuyucuyla dokunulur, hamle çözüme göre puanlanır', (t) async {
      t.view.physicalSize = const Size(1080, 2160);
      t.view.devicePixelRatio = 2.5;
      addTearDown(t.view.reset);
      final rules = gridRules('oyun-$id', id);
      final gl = rules.build(LevelPlanner(gameId: rules.gameId, optionalMechanics: const []).spec(3));
      final rec = MatchRecorder();
      await t.pumpWidget(_host(PuzzleView(ctx: _ctx(gl, PlayExtras(lang: lang, recorder: rec)), rules: rules)));
      await t.pump(const Duration(milliseconds: 300));
      final cells = _sem(re);
      final lv = gl.puzzle as PLevel;
      expect(cells, findsNWidgets(lv.n));
      // Kilitli olmayan ilk hücreye ekran okuyucuyla dokun.
      final open = [
        for (final e in cells.evaluate())
          if ((e.widget as Semantics).properties.button == true) e.widget as Semantics
      ];
      expect(open, isNotEmpty);
      open.first.properties.onTap!();
      await t.pump(const Duration(milliseconds: 300));
      expect(rec.moves, isNotEmpty);
      final m = rec.moves.last;
      expect(re.hasMatch(m.label), isTrue, reason: m.label);
      expect(m.evaluated, isTrue);
      final rep = Coach.analyze(rec.moves, scale: rec.scale);
      expect(rep.movesAnalyzed, rec.moves.length);
      await t.pumpWidget(const SizedBox());
      await t.pump(const Duration(seconds: 2));
    });
  }
}
