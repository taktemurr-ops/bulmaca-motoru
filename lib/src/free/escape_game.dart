import 'dart:math' as math;

import 'package:flutter/material.dart';

import 'escape_logic.dart';
import 'escape_texts.dart';
import 'free_paint.dart';
import 'free_view.dart';

/// Kaçış Odası oyunu. Sahne: odanın bir duvarı (çok duvarlı odalarda yan
/// oklarla dönülür); nesneye dokununca yakın görünüm açılır. Altta envanter:
/// eşyaya dokun = seç, seçiliyken başka eşyaya dokun = birleştir, aynı eşyaya
/// yeniden dokun = incele; seçili eşyayla bir nesneye dokun = kullan.
class EscapeGame extends FreeGame {
  late final ERoom room = ERoom.of(lv);
  late final ESolver solver = ESolver(room);

  final Set<int> opened = {};
  final List<int> inv = [];
  final Set<int> used = {};
  final Map<int, List<int>> codes = {};
  int wall = 0;
  int sel = -1;
  int focus = -1;
  int inspect = -1;
  String msg = 'kc_tip';

  // İpucu vurgusu.
  int hintObj = -1;
  final Set<int> hintItems = {};
  double _hintT = 0;

  // Canlandırma.
  double _doorT = -1;
  double _shake = 0;
  int _shakeObj = -1;
  double _flash = 0;
  int _flashObj = -1;

  EscapeGame(super.lv);

  // ------------------------------------------------------------ durum

  EState get state {
    var o = 0, i = 0, u = 0;
    for (final x in opened) {
      o |= 1 << x;
    }
    for (final x in inv) {
      i |= 1 << x;
    }
    for (final x in used) {
      u |= 1 << x;
    }
    return EState(o, i, u);
  }

  bool get lit => inv.any((i) => room.items[i].t == KI.lamp);

  @override
  bool get won => _doorT >= 1;

  @override
  bool get busy => _doorT >= 0 && _doorT < 1;

  @override
  bool get hintChanges => false;

  /// Üst satırda kısa ileti; uzun anlatım sahnenin altında yazılır.
  @override
  String status(String lang) {
    final t = ekT(lang, msg);
    return t.length <= 30 ? t : '';
  }

  @override
  Map<String, Object?> save() => {
        'op': opened.toList(),
        'inv': List.of(inv),
        'used': used.toList(),
        'w': wall,
        'c': {for (final e in codes.entries) '${e.key}': e.value},
        'm': moves,
        'd': _doorT >= 1 ? 1 : 0,
      };

  @override
  void load(Map<String, Object?> j) {
    List<int> li(Object? v) => [for (final x in (v as List? ?? const [])) (x as num).toInt()];
    opened
      ..clear()
      ..addAll(li(j['op']));
    inv
      ..clear()
      ..addAll(li(j['inv']));
    used
      ..clear()
      ..addAll(li(j['used']));
    wall = (j['w'] as num?)?.toInt() ?? 0;
    codes.clear();
    final c = j['c'];
    if (c is Map) {
      c.forEach((k, v) => codes[int.parse('$k')] = li(v));
    }
    moves = (j['m'] as num?)?.toInt() ?? 0;
    _doorT = (j['d'] as num?)?.toInt() == 1 ? 1 : -1;
    sel = -1;
    focus = -1;
    inspect = -1;
    msg = 'kc_tip';
    hintObj = -1;
    hintItems.clear();
  }

  // ------------------------------------------------------------ yerleşim

  static const double _invH = 74;
  Rect _scene = Rect.zero;
  double _u = 1;

  /// İleti satırı için sahnenin altında bırakılan yükseklik.
  static const double _msgH = 46;

  /// Dikey esneme: uzun telefon ekranında oda boşluk bırakmadan uzar
  /// (nesne boyutları değişmez, yalnız aralıklar).
  double _fy = 1;

  void _layout() {
    final h = math.max(120.0, size.height - _invH - _msgH - 8);
    final w = size.width;
    _u = math.min(w / 100, h / 80);
    _fy = (h / _u / 80).clamp(1.0, 1.45);
    final sw = 100 * _u, sh = 80 * _u * _fy;
    _scene = Rect.fromLTWH((w - sw) / 2, (h - sh) / 2 + 4, sw, sh);
  }

  Offset _p(double x, double y) => _scene.topLeft + Offset(x * _u, y * _u * _fy);

  /// Yuva merkezi ve boyutu (mantıksal birim).
  static (double, double, double, double) slotBox(int slot) => switch (slot) {
        0 => (23, 21, 24, 20),
        1 => (77, 21, 24, 20),
        2 => (21, 50, 28, 24),
        3 => (79, 50, 28, 24),
        4 => (20, 70, 26, 14),
        5 => (80, 70, 26, 14),
        _ => (50, 45, 22, 46),
      };

  /// Sahnedeki merkez: duvar nesneleri esner, mobilya ve kapı zemine oturur.
  Offset _slotCenter(int slot) {
    final (x, y, _, h) = slotBox(slot);
    final floor = 60 * _fy;
    final ly = switch (slot) {
      0 || 1 => y * _fy,
      2 || 3 => floor - (60 - y),
      4 || 5 => y * _fy,
      _ => floor - h / 2 - 0.5,
    };
    return _scene.topLeft + Offset(x * _u, ly * _u);
  }

  Rect _objRect(EObj o) {
    final (_, _, w, h) = slotBox(o.slot);
    return Rect.fromCenter(center: _slotCenter(o.slot), width: w * _u, height: h * _u);
  }

  /// Bu duvarda görünen nesneler (örtülü olanlar örtü kalkana dek gizli).
  List<int> _onWall() => [
        for (var i = 0; i < room.objs.length; i++)
          if (room.objs[i].wall == wall && room.visible(i, opened) && !(room.objs[i].covers && opened.contains(i) && room.objs.any((x) => x.hiddenBy == i)))
            i,
      ];

  List<Rect> get _invCells {
    final n = math.max(6, inv.length);
    final cw = math.min(64.0, (size.width - 16) / n);
    final x0 = (size.width - cw * n) / 2;
    final y = size.height - _invH + 6;
    return [for (var i = 0; i < n; i++) Rect.fromLTWH(x0 + i * cw + 3, y, cw - 6, math.min(cw - 6, _invH - 12))];
  }

  Rect get _card {
    final w = math.min(_scene.width * 0.92, 420.0), h = math.min(_scene.height * 0.94, 420.0);
    return Rect.fromCenter(center: _scene.center, width: w, height: h);
  }

  Rect get _close => Rect.fromLTWH(_card.right - 44, _card.top + 4, 40, 40);

  double get _arrowY => (_slotCenter(0).dy + 10 * _u + _slotCenter(2).dy - 12 * _u) / 2;
  Rect get _leftArrow => Rect.fromCenter(center: Offset(_scene.left + 18, _arrowY), width: 32, height: 48);
  Rect get _rightArrow => Rect.fromCenter(center: Offset(_scene.right - 18, _arrowY), width: 32, height: 48);

  // ------------------------------------------------------------ girdi

  @override
  bool down(Offset p) {
    if (busy || won) return false;
    _layout();
    // Envanter.
    final cells = _invCells;
    for (var i = 0; i < inv.length && i < cells.length; i++) {
      if (cells[i].inflate(3).contains(p)) {
        _tapItem(i);
        return true;
      }
    }
    if (focus >= 0 || inspect >= 0) {
      if (_close.inflate(6).contains(p) || !_card.contains(p)) {
        focus = -1;
        inspect = -1;
        return true;
      }
      if (focus >= 0) _tapCard(p);
      return true;
    }
    if (room.walls > 1) {
      if (_leftArrow.contains(p)) {
        wall = (wall + room.walls - 1) % room.walls;
        return true;
      }
      if (_rightArrow.contains(p)) {
        wall = (wall + 1) % room.walls;
        return true;
      }
    }
    // Kapı ve nesneler (üstteki önce).
    final list = _onWall().reversed;
    for (final i in list) {
      if (_objRect(room.objs[i]).inflate(4).contains(p)) {
        _tapObj(i);
        return true;
      }
    }
    return false;
  }

  void _say(String k) {
    msg = k;
  }

  void _tapItem(int idx) {
    final it = inv[idx];
    if (sel < 0) {
      sel = it;
      _say('kc_select');
      return;
    }
    if (sel == it) {
      inspect = it;
      focus = -1;
      sel = -1;
      return;
    }
    // Birleştir.
    final c = room.combo(sel, it);
    moves++;
    if (c >= 0) {
      inv.remove(sel);
      inv.remove(it);
      used
        ..add(sel)
        ..add(it);
      inv.add(c);
      sel = -1;
      _say('kc_comb');
      _clearHint();
      bump('combines');
    } else {
      _say('kc_nocomb');
      sel = it;
    }
  }

  void _tapObj(int i) {
    final o = room.objs[i];
    if (o.covers && o.showLock == KL.none && room.objs.any((x) => x.hiddenBy == i)) {
      // Örtüyü kaldır.
      opened.add(i);
      moves++;
      _say('kc_moved');
      _clearHint();
      return;
    }
    if (o.covers && o.showLock == KL.none && !opened.contains(i)) {
      opened.add(i);
      _say('kc_empty');
      return;
    }
    if (sel >= 0 && !opened.contains(i)) {
      _useOn(i);
      return;
    }
    focus = i;
    inspect = -1;
    if (o.t == KO.door && !opened.contains(i)) {
      _say(o.lock == KL.item ? 'kc_locked' : 'kc_code');
    } else if (o.t == KO.dark) {
      _say(lit ? 'kc_tip' : 'kc_dark');
    } else if (!opened.contains(i)) {
      if (o.lock == KL.none && o.showLock == KL.none) {
        _openObj(i);
      } else if (o.lock == KL.item) {
        _say('kc_locked');
      } else if (KL.isCode(o.lock)) {
        _say('kc_code');
      }
    } else if (o.items.every((x) => !_inWorld(x))) {
      _say('kc_empty');
    }
  }

  /// Eşya hâlâ kabın içinde mi (alınmamış).
  bool _inWorld(int it) => !inv.contains(it) && !used.contains(it);

  void _useOn(int i) {
    final o = room.objs[i];
    moves++;
    if (o.lock == KL.item && o.need == sel) {
      inv.remove(sel);
      used.add(sel);
      sel = -1;
      _openObj(i);
      if (i != room.door) focus = i;
      return;
    }
    _shake = 0.4;
    _shakeObj = i;
    _say('kc_wrong');
  }

  void _openObj(int i) {
    if (opened.contains(i)) return;
    opened.add(i);
    _flash = 0.6;
    _flashObj = i;
    _clearHint();
    bump('opened');
    if (i == room.door) {
      _doorT = 0;
      focus = -1;
      _say('kc_door');
      return;
    }
    // İçindekiler kendiliğinden envantere: kap açıldığında eşyalar görünür
    // ve bir dokunuşla alınır (yakın görünümde).
    _say(room.objs[i].items.isEmpty ? 'kc_empty' : 'kc_open');
  }

  void _tapCard(Offset p) {
    final o = room.objs[focus];
    final c = _card;
    // Seçili eşya: nesnenin resmine dokununca kullan.
    if (!opened.contains(focus) && o.lock != KL.none && KL.isCode(o.lock)) {
      final w = _wheels(o);
      for (var k = 0; k < w.length; k++) {
        if (w[k].inflate(4).contains(p)) {
          final cur = codes[focus] ??= List.filled(o.code.length, 0);
          final up = p.dy < w[k].center.dy;
          final n = codeRange(o.lock);
          cur[k] = (cur[k] + (up ? 1 : n - 1)) % n;
          _checkCode(focus);
          return;
        }
      }
    }
    if (sel >= 0 && !opened.contains(focus)) {
      _useOn(focus);
      return;
    }
    if (opened.contains(focus)) {
      // İçindekileri al.
      final rest = [for (final it in o.items) if (_inWorld(it)) it];
      final cells = _contentCells(rest.length);
      for (var k = 0; k < rest.length; k++) {
        if (cells[k].inflate(6).contains(p)) {
          inv.add(rest[k]);
          moves++;
          _say('kc_got');
          _clearHint();
          bump('items');
          if (rest.length == 1) focus = -1;
          return;
        }
      }
    }
    if (!c.contains(p)) focus = -1;
  }

  void _checkCode(int i) {
    final o = room.objs[i];
    final cur = codes[i]!;
    for (var k = 0; k < o.code.length; k++) {
      if (cur[k] != o.code[k]) return;
    }
    moves++;
    _openObj(i);
    if (i != room.door) focus = i;
  }

  void _clearHint() {
    hintObj = -1;
    hintItems.clear();
  }

  @override
  bool hint() {
    final m = solver.next(state);
    if (m == null) return false;
    _clearHint();
    focus = -1;
    inspect = -1;
    _hintT = 0;
    if (m.isCombine) {
      hintItems.addAll([m.a, m.b]);
      _say('kc_h_comb');
      return true;
    }
    final o = room.objs[m.obj];
    hintObj = m.obj;
    // Örtülü nesne: önce örtüyü göster.
    if (!room.visible(m.obj, opened)) hintObj = o.hiddenBy;
    wall = room.objs[hintObj].wall < 0 ? 0 : room.objs[hintObj].wall;
    if (o.lock == KL.item) {
      hintItems.add(o.need);
      _say('kc_h_use');
    } else if (KL.isCode(o.lock)) {
      // Şifrenin kaynağı: duvardaki gösterim ya da envanterdeki eşya.
      for (final it in inv) {
        final e = room.items[it];
        if (e.showLock == o.lock && _same(e.shows, o.code)) hintItems.add(it);
      }
      _say('kc_h_code');
    } else {
      _say('kc_h_look');
    }
    return true;
  }

  static bool _same(List<int> a, List<int> b) => a.length == b.length && [for (var i = 0; i < a.length; i++) a[i] == b[i]].every((x) => x);

  @override
  bool step(double dt) {
    var anim = false;
    if (_doorT >= 0 && _doorT < 1) {
      _doorT = math.min(1, _doorT + dt / 0.9);
      anim = true;
    }
    if (_shake > 0) {
      _shake = math.max(0, _shake - dt);
      anim = true;
    }
    if (_flash > 0) {
      _flash = math.max(0, _flash - dt);
      anim = true;
    }
    if (hintObj >= 0 || hintItems.isNotEmpty) {
      _hintT += dt;
      anim = true;
    }
    return anim;
  }

  /// Otomatik oyuncu: bir sonraki iyi dokunuşun ekran konumu (oyun alanına
  /// göre). Testler ve tanıtım görüntüleri bununla oyunu baştan sona oynar;
  /// şifreleri ipucuna bakmadan bildiği için yalnız arayüz akışını sınar,
  /// çözülebilirliği [ESolver] kanıtlar.
  Offset? autoTap() {
    if (busy || won) return null;
    _layout();
    if (inspect >= 0) return _close.center;
    if (focus >= 0) {
      final o = room.objs[focus];
      if (opened.contains(focus)) {
        final rest = [for (final it in o.items) if (_inWorld(it)) it];
        if (rest.isNotEmpty) return _contentCells(rest.length).first.center;
        return _close.center;
      }
      if (KL.isCode(o.lock) && sel < 0) {
        final cur = codes[focus] ?? List.filled(o.code.length, 0);
        final w = _wheels(o);
        for (var k = 0; k < o.code.length; k++) {
          if (cur[k] != o.code[k]) return Offset(w[k].center.dx, w[k].top + w[k].height * 0.2);
        }
      }
      return _close.center;
    }
    final m = solver.next(state);
    if (m == null) return null;
    Offset itemAt(int it) => _invCells[inv.indexOf(it)].center;
    if (m.isCombine) {
      if (sel == m.a) return itemAt(m.b);
      return itemAt(sel >= 0 ? sel : m.a);
    }
    var target = m.obj;
    if (!room.visible(target, opened)) target = room.objs[target].hiddenBy;
    final o = room.objs[target];
    final w = o.wall < 0 ? 0 : o.wall;
    if (w != wall) return _rightArrow.center;
    if (room.objs[m.obj].lock == KL.item && target == m.obj) {
      final need = room.objs[m.obj].need;
      if (sel != need) return itemAt(sel >= 0 ? sel : need);
    } else if (sel >= 0) {
      // Seçimi bırak: seçili eşyaya yeniden dokun (inceleme açılır, sonra kapanır).
      return itemAt(sel);
    }
    return _objRect(o).center;
  }

  // ------------------------------------------------------------ çizim

  static const _walls = [Color(0xFF5B7065), Color(0xFF7A5C61), Color(0xFF4E6378), Color(0xFF8B6F47), Color(0xFF6D5E8C), Color(0xFF4F6E6A)];
  static const _floors = [Color(0xFF6B4A33), Color(0xFF4F3B2C), Color(0xFF7D5A3E), Color(0xFF5A4636)];
  static const kCodeColors = [Color(0xFFD64541), Color(0xFF2F7FD1), Color(0xFFF2C230), Color(0xFF3FA357), Color(0xFF8E5CC4), Color(0xFFF08A24)];

  Color get _wallColor => _walls[(lv.seed + wall * 2 + lv.difficulty) % _walls.length];
  Color get _floorColor => _floors[(lv.seed + lv.difficulty) % _floors.length];

  @override
  void paint(Canvas c, Size size, FPalette pal, double t) {
    _layout();
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xFF1B1F27));
    _paintRoom(c, t);
    for (final i in _onWall()) {
      _paintObjAt(c, i, t);
    }
    if (room.walls > 1 && focus < 0 && inspect < 0) {
      _navArrow(c, _leftArrow, -1);
      _navArrow(c, _rightArrow, 1);
      for (var w = 0; w < room.walls; w++) {
        c.drawCircle(Offset(_scene.center.dx + (w - (room.walls - 1) / 2) * 14, _scene.top + 8), w == wall ? 4.5 : 3,
            Paint()..color = w == wall ? const Color(0xFFF4E3B5) : const Color(0x88F4E3B5));
      }
    }
    if (focus < 0 && inspect < 0) {
      final rtl = const {'ar', 'fa', 'he', 'ur'}.contains(pal.lang);
      final tp = TextPainter(
        text: TextSpan(text: ekT(pal.lang, msg), style: const TextStyle(fontSize: 14, color: Color(0xFFF4E3B5), fontWeight: FontWeight.w800, height: 1.15)),
        textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
        textAlign: TextAlign.center,
        maxLines: 2,
        ellipsis: '…',
      )..layout(maxWidth: size.width - 24);
      tp.paint(c, Offset((size.width - tp.width) / 2, _scene.bottom + (_msgH - tp.height) / 2 + 2));
    }
    if (focus >= 0) _paintFocus(c, pal, t);
    if (inspect >= 0) _paintInspect(c, pal);
    _paintInventory(c, pal, t);
    if (_doorT >= 0) {
      c.drawRect(Offset.zero & size, Paint()..color = Color.fromRGBO(255, 244, 214, 0.75 * _doorT));
    }
  }

  void _paintRoom(Canvas c, double t) {
    final s = _scene;
    final floorY = _p(0, 60).dy;
    c.drawRect(Rect.fromLTRB(s.left, s.top, s.right, floorY), Paint()..color = _wallColor);
    // Duvar kâğıdı deseni.
    final pat = Paint()..color = Colors.white.withValues(alpha: 0.05);
    for (var x = 0; x < 10; x++) {
      for (var y = 0; y < 6; y++) {
        final o = _p(5 + x * 10.0 + (y.isOdd ? 5 : 0), 6 + y * 9.0);
        c.drawCircle(o, 0.9 * _u, pat);
      }
    }
    // Süpürgelik ve zemin.
    c.drawRect(Rect.fromLTRB(s.left, floorY, s.right, s.bottom), Paint()..color = _floorColor);
    final plank = Paint()
      ..color = Colors.black.withValues(alpha: 0.18)
      ..strokeWidth = 1;
    for (var i = 1; i < 5; i++) {
      final y = floorY + (s.bottom - floorY) * i / 5;
      c.drawLine(Offset(s.left, y), Offset(s.right, y), plank);
    }
    c.drawRect(Rect.fromLTRB(s.left, floorY - 2 * _u, s.right, floorY), Paint()..color = Color.lerp(_wallColor, Colors.black, 0.35)!);
    // Tavan lambası.
    final lamp = _p(50, 0);
    c.drawLine(lamp, lamp + Offset(0, 5 * _u), Paint()
      ..color = const Color(0xFF222222)
      ..strokeWidth = 1.2);
    c.drawCircle(lamp + Offset(0, 7 * _u), 2.4 * _u, Paint()..color = const Color(0xFFF7E7B0));
    c.drawCircle(lamp + Offset(0, 7 * _u), 9 * _u, Paint()..color = const Color(0x22F7E7B0));
    // Kapısız duvarlarda pencere.
    if (wall != 0) {
      final r = Rect.fromCenter(center: _p(50, 30), width: 20 * _u, height: 24 * _u);
      c.drawRect(r, Paint()..color = const Color(0xFF2B3A55));
      c.drawCircle(r.topRight + Offset(-6 * _u, 6 * _u), 2.2 * _u, Paint()..color = const Color(0xFFF2EBD0));
      final f = Paint()
        ..color = const Color(0xFFE8DCC2)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6 * _u;
      c.drawRect(r, f);
      c.drawLine(Offset(r.center.dx, r.top), Offset(r.center.dx, r.bottom), f);
      c.drawLine(Offset(r.left, r.center.dy), Offset(r.right, r.center.dy), f);
    }
    // Hafif köşe gölgesi.
    c.drawRect(s, Paint()
      ..shader = RadialGradient(colors: const [Color(0x00000000), Color(0x66000000)], radius: 0.9).createShader(s));
  }

  void _navArrow(Canvas c, Rect r, int dir) {
    c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)), Paint()..color = const Color(0x88000000));
    final m = r.center;
    final path = Path()
      ..moveTo(m.dx - dir * 6, m.dy - 12)
      ..lineTo(m.dx + dir * 6, m.dy)
      ..lineTo(m.dx - dir * 6, m.dy + 12);
    c.drawPath(path, Paint()
      ..color = const Color(0xFFF4E3B5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round);
  }

  void _paintObjAt(Canvas c, int i, double t) {
    var r = _objRect(room.objs[i]);
    if (i == _shakeObj && _shake > 0) r = r.shift(Offset(math.sin(_shake * 60) * 3, 0));
    if (i == hintObj) {
      final a = 0.35 + 0.35 * math.sin(_hintT * 6);
      c.drawRRect(RRect.fromRectAndRadius(r.inflate(5), const Radius.circular(10)), Paint()
        ..color = Color.fromRGBO(255, 214, 102, a)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3);
    }
    paintObject(c, r, room.objs[i], opened.contains(i), t, doorT: i == room.door ? _doorT : -1, lit: lit, inWorld: _inWorld);
    if (i == _flashObj && _flash > 0) {
      c.drawRRect(RRect.fromRectAndRadius(r.inflate(3), const Radius.circular(10)), Paint()..color = Color.fromRGBO(255, 245, 200, _flash * 0.6));
    }
  }

  List<Rect> _wheels(EObj o) {
    final c = _card;
    final n = o.code.length;
    final ww = math.min(58.0, (c.width - 40) / n - 8);
    final total = n * ww + (n - 1) * 8;
    final x0 = c.center.dx - total / 2;
    final y = c.bottom - ww * 1.5 - 18;
    return [for (var k = 0; k < n; k++) Rect.fromLTWH(x0 + k * (ww + 8), y, ww, ww * 1.5)];
  }

  List<Rect> _contentCells(int n) {
    final c = _card;
    // Çok eşya olursa hücreler küçülür; hepsi kartın içinde kalır.
    final gap = n > 4 ? 6.0 : 12.0;
    final cw = math.min(64.0, (c.width - 24 - (n - 1) * gap) / math.max(1, n));
    final total = n * cw + (n - 1) * gap;
    final x0 = c.center.dx - total / 2;
    return [for (var k = 0; k < n; k++) Rect.fromLTWH(x0 + k * (cw + gap), c.bottom - cw - 22, cw, cw)];
  }

  void _paintCard(Canvas c) {
    c.drawRect(Offset.zero & size, Paint()..color = const Color(0xB0000000));
    final rr = RRect.fromRectAndRadius(_card, const Radius.circular(18));
    c.drawRRect(rr, Paint()..color = const Color(0xFF2A2F3A));
    c.drawRRect(rr, Paint()
      ..color = const Color(0xFFF4E3B5)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5);
    final x = _close;
    c.drawCircle(x.center, 16, Paint()..color = const Color(0xFF3C4352));
    final p = Paint()
      ..color = Colors.white
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round;
    c.drawLine(x.center + const Offset(-6, -6), x.center + const Offset(6, 6), p);
    c.drawLine(x.center + const Offset(6, -6), x.center + const Offset(-6, 6), p);
  }

  void _paintFocus(Canvas c, FPalette pal, double t) {
    _paintCard(c);
    final o = room.objs[focus];
    final isOpen = opened.contains(focus);
    final code = KL.isCode(o.lock) && !isOpen;
    final rest = isOpen ? [for (final it in o.items) if (_inWorld(it)) it] : const <int>[];
    final bottomH = code ? _wheels(o).first.height + 30 : (rest.isNotEmpty ? 90.0 : 20.0);
    final art = Rect.fromLTRB(_card.left + 24, _card.top + 44, _card.right - 24, _card.bottom - bottomH - 8);
    final (_, _, bw, bh) = slotBox(o.slot);
    final k = math.min(art.width / bw, art.height / bh);
    final r = Rect.fromCenter(center: art.center, width: bw * k, height: bh * k);
    if (o.showLock != KL.none) {
      paintClue(c, r, o.t, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: pal.colorBlind);
    } else {
      paintObject(c, r, o, isOpen, t, doorT: focus == room.door ? _doorT : -1, lit: lit, inWorld: _inWorld, big: true);
    }
    if (code) {
      final w = _wheels(o);
      final cur = codes[focus] ?? List.filled(o.code.length, 0);
      if (o.style == KS.shapes || o.style == KS.clock) {
        for (var k = 0; k < w.length; k++) {
          final g = Offset(w[k].center.dx, w[k].top - 12);
          if (o.style == KS.shapes) {
            paintShape(c, k, g, 8, const Color(0xFFF4E3B5));
          } else if (k == 0) {
            paintClockIcon(c, Offset(w.first.left - 22, w.first.center.dy), 12);
          }
        }
      }
      for (var k = 0; k < w.length; k++) {
        paintWheel(c, w[k], o.lock, cur[k], colorBlind: pal.colorBlind);
      }
    }
    if (rest.isNotEmpty) {
      final cells = _contentCells(rest.length);
      for (var k = 0; k < rest.length; k++) {
        c.drawRRect(RRect.fromRectAndRadius(cells[k], const Radius.circular(12)), Paint()..color = const Color(0xFF3C4352));
        c.drawRRect(RRect.fromRectAndRadius(cells[k], const Radius.circular(12)), Paint()
          ..color = Color.fromRGBO(255, 214, 102, 0.5 + 0.4 * math.sin(t * 5))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2);
        paintItem(c, cells[k].deflate(6), room.items[rest[k]]);
      }
    }
  }

  void _paintInspect(Canvas c, FPalette pal) {
    _paintCard(c);
    final e = room.items[inspect];
    final art = _card.deflate(48);
    final s = math.min(art.width, art.height);
    final r = Rect.fromCenter(center: art.center, width: s, height: s);
    if (KI.isClue(e.t)) {
      paintPaper(c, r, e, colorBlind: pal.colorBlind);
    } else {
      paintItem(c, r.deflate(s * 0.15), e);
    }
  }

  void _paintInventory(Canvas c, FPalette pal, double t) {
    final bar = Rect.fromLTWH(0, size.height - _invH, size.width, _invH);
    c.drawRect(bar, Paint()..color = const Color(0xFF151820));
    c.drawLine(bar.topLeft, bar.topRight, Paint()
      ..color = const Color(0x66F4E3B5)
      ..strokeWidth = 1);
    final cells = _invCells;
    for (var k = 0; k < cells.length; k++) {
      final r = RRect.fromRectAndRadius(cells[k], const Radius.circular(10));
      c.drawRRect(r, Paint()..color = const Color(0xFF262B36));
      if (k >= inv.length) continue;
      final it = inv[k];
      if (it == sel) {
        c.drawRRect(r, Paint()..color = const Color(0xFF4A5A3A));
        c.drawRRect(r, Paint()
          ..color = const Color(0xFFB8E07A)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5);
      }
      if (hintItems.contains(it)) {
        c.drawRRect(r.inflate(2), Paint()
          ..color = Color.fromRGBO(255, 214, 102, 0.45 + 0.4 * math.sin(_hintT * 6))
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3);
      }
      paintItem(c, cells[k].deflate(7), room.items[it]);
    }
  }
}

// ------------------------------------------------------------------ çizimler

Paint _f(Color c) => Paint()..color = c;
Paint _s(Color c, double w) => Paint()
  ..color = c
  ..style = PaintingStyle.stroke
  ..strokeWidth = w
  ..strokeCap = StrokeCap.round
  ..strokeJoin = StrokeJoin.round;

const _wood = Color(0xFF8A5A36), _woodD = Color(0xFF5E3B22), _metal = Color(0xFF9AA3AD), _metalD = Color(0xFF5F6872), _brass = Color(0xFFD6A93E);

/// Nesnenin sahne çizimi ([r]: nesnenin kutusu).
void paintObject(Canvas c, Rect r, EObj o, bool open, double t,
    {double doorT = -1, bool lit = false, required bool Function(int) inWorld, bool big = false}) {
  final w = r.width, h = r.height;
  final lw = math.max(1.2, w * 0.025);
  void shadow() => c.drawOval(Rect.fromCenter(center: Offset(r.center.dx, r.bottom), width: w * 0.9, height: h * 0.12), _f(const Color(0x44000000)));
  void lockMark(Offset at, double s) {
    if (open) return;
    switch (o.lock) {
      case KL.item:
        c.drawCircle(at, s, _f(_brass));
        c.drawCircle(at + Offset(0, -s * 0.15), s * 0.3, _f(const Color(0xFF222222)));
        c.drawRect(Rect.fromCenter(center: at + Offset(0, s * 0.35), width: s * 0.22, height: s * 0.6), _f(const Color(0xFF222222)));
      case KL.digits:
        final k = Rect.fromCenter(center: at, width: s * 2.4, height: s * 2.4);
        c.drawRRect(RRect.fromRectAndRadius(k, Radius.circular(s * 0.3)), _f(const Color(0xFF30353D)));
        for (var i = 0; i < 9; i++) {
          c.drawCircle(k.topLeft + Offset(s * (0.45 + (i % 3) * 0.75), s * (0.45 + (i ~/ 3) * 0.75)), s * 0.17, _f(const Color(0xFFB9C2CC)));
        }
      case KL.colors:
        for (var i = 0; i < 4; i++) {
          c.drawCircle(at + Offset((i - 1.5) * s * 0.8, 0), s * 0.32, _f(EscapeGame.kCodeColors[i]));
        }
      case KL.symbols:
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: s * 3, height: s * 1.3), Radius.circular(s * 0.3)), _f(_brass));
        for (var i = 0; i < 3; i++) {
          paintSymbol(c, i, at + Offset((i - 1) * s * 0.9, 0), s * 0.32, const Color(0xFF3B2A12));
        }
      case KL.arrows:
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: at, width: s * 2.2, height: s * 2.2), Radius.circular(s * 0.4)), _f(const Color(0xFF30353D)));
        for (var i = 0; i < 4; i++) {
          paintArrow(c, i, at + Offset([0.0, 0.6, 0.0, -0.6][i] * s, [-0.6, 0.0, 0.6, 0.0][i] * s), s * 0.32, const Color(0xFFE8EDF2));
        }
    }
  }

  switch (o.t) {
    case KO.door:
      final fr = r;
      c.drawRect(fr.inflate(w * 0.06), _f(const Color(0xFF3B2A1C)));
      if (open) {
        c.drawRect(fr, _f(Color.lerp(const Color(0xFF111111), const Color(0xFFFFF2C8), math.max(0, doorT))!));
        // Açılan kanat.
        final k = math.max(0.0, doorT);
        final leaf = Path()
          ..moveTo(fr.left, fr.top)
          ..lineTo(fr.left + w * (1 - k * 0.8), fr.top + h * 0.04 * k)
          ..lineTo(fr.left + w * (1 - k * 0.8), fr.bottom - h * 0.04 * k)
          ..lineTo(fr.left, fr.bottom)
          ..close();
        c.drawPath(leaf, _f(_wood));
      } else {
        c.drawRect(fr, _f(_wood));
        for (var i = 0; i < 2; i++) {
          final p = Rect.fromLTWH(fr.left + w * 0.15, fr.top + h * (0.08 + i * 0.47), w * 0.7, h * 0.38);
          c.drawRect(p, _s(_woodD, lw));
        }
        c.drawCircle(Offset(fr.right - w * 0.16, fr.center.dy), w * 0.06, _f(_brass));
        lockMark(Offset(fr.right - w * 0.16, fr.center.dy + h * 0.12), w * 0.09);
        // Çıkış işareti.
        final ex = Rect.fromCenter(center: Offset(fr.center.dx, fr.top - h * 0.06), width: w * 0.5, height: h * 0.07);
        c.drawRRect(RRect.fromRectAndRadius(ex, const Radius.circular(3)), _f(const Color(0xFF2F8F4E)));
        final man = Path()
          ..moveTo(ex.center.dx - ex.width * 0.18, ex.bottom - ex.height * 0.2)
          ..lineTo(ex.center.dx, ex.center.dy)
          ..lineTo(ex.center.dx + ex.width * 0.2, ex.bottom - ex.height * 0.2);
        c.drawPath(man, _s(Colors.white, math.max(1, ex.height * 0.12)));
        c.drawCircle(Offset(ex.center.dx, ex.top + ex.height * 0.3), ex.height * 0.14, _f(Colors.white));
      }
    case KO.drawer:
      shadow();
      final top = Rect.fromLTWH(r.left, r.top + h * 0.25, w, h * 0.12);
      c.drawRect(top, _f(_woodD));
      c.drawRect(Rect.fromLTWH(r.left + w * 0.06, top.bottom, w * 0.08, h * 0.63), _f(_woodD));
      c.drawRect(Rect.fromLTWH(r.right - w * 0.14, top.bottom, w * 0.08, h * 0.63), _f(_woodD));
      final dr = Rect.fromLTWH(r.left + w * 0.2, top.bottom + h * 0.03, w * 0.6, h * 0.26);
      c.drawRect(open ? dr.shift(Offset(0, h * 0.08)) : dr, _f(_wood));
      if (open) c.drawRect(dr, _f(const Color(0xFF2A1A10)));
      c.drawLine(Offset(dr.center.dx - w * 0.08, dr.center.dy + (open ? h * 0.08 : 0)), Offset(dr.center.dx + w * 0.08, dr.center.dy + (open ? h * 0.08 : 0)), _s(_brass, lw * 1.5));
      lockMark(Offset(dr.center.dx, dr.top + dr.height * 0.25), w * 0.04);
      // Masada küçük bir lamba ve kitap.
      c.drawRect(Rect.fromLTWH(r.left + w * 0.62, top.top - h * 0.1, w * 0.22, h * 0.1), _f(const Color(0xFF7A2E2E)));
      c.drawLine(Offset(r.left + w * 0.25, top.top), Offset(r.left + w * 0.25, top.top - h * 0.2), _s(_metalD, lw));
      c.drawPath(Path()
        ..moveTo(r.left + w * 0.15, top.top - h * 0.16)
        ..lineTo(r.left + w * 0.35, top.top - h * 0.16)
        ..lineTo(r.left + w * 0.3, top.top - h * 0.27)
        ..lineTo(r.left + w * 0.2, top.top - h * 0.27)
        ..close(), _f(const Color(0xFFE9C46A)));
    case KO.cabinet:
      shadow();
      final b = Rect.fromLTWH(r.left + w * 0.15, r.top, w * 0.7, h);
      c.drawRect(b, _f(_wood));
      c.drawRect(b, _s(_woodD, lw));
      if (open) {
        c.drawRect(b.deflate(w * 0.04), _f(const Color(0xFF2A1A10)));
        c.drawLine(Offset(b.left, b.center.dy), Offset(b.right, b.center.dy), _s(_woodD, lw * 2));
      } else {
        c.drawLine(Offset(b.center.dx, b.top), Offset(b.center.dx, b.bottom), _s(_woodD, lw));
        c.drawCircle(Offset(b.center.dx - w * 0.05, b.center.dy), w * 0.025, _f(_brass));
        c.drawCircle(Offset(b.center.dx + w * 0.05, b.center.dy), w * 0.025, _f(_brass));
        lockMark(Offset(b.center.dx, b.center.dy + h * 0.14), w * 0.05);
      }
    case KO.safe:
      final b = r.deflate(w * 0.12);
      c.drawRRect(RRect.fromRectAndRadius(b, Radius.circular(w * 0.04)), _f(_metalD));
      final d = b.deflate(w * 0.05);
      if (open) {
        c.drawRect(d, _f(const Color(0xFF1C1F24)));
      } else {
        c.drawRRect(RRect.fromRectAndRadius(d, Radius.circular(w * 0.03)), _f(_metal));
        c.drawCircle(d.center.translate(-w * 0.12, 0), w * 0.09, _f(_metalD));
        c.drawCircle(d.center.translate(-w * 0.12, 0), w * 0.06, _f(const Color(0xFFC9D1D9)));
        lockMark(d.center.translate(w * 0.16, 0), w * 0.06);
      }
    case KO.chest:
      shadow();
      final b = Rect.fromLTWH(r.left + w * 0.08, r.top + h * 0.3, w * 0.84, h * 0.7);
      c.drawRect(b, _f(_wood));
      final lid = Rect.fromLTWH(b.left, b.top - h * 0.25, b.width, h * 0.28);
      if (open) {
        c.drawRect(Rect.fromLTWH(b.left, b.top - h * 0.02, b.width, h * 0.1), _f(const Color(0xFF2A1A10)));
        c.drawRect(lid.shift(Offset(0, -h * 0.25)), _f(_woodD));
      } else {
        c.drawRRect(RRect.fromRectAndCorners(lid, topLeft: Radius.circular(w * 0.1), topRight: Radius.circular(w * 0.1)), _f(_woodD));
        lockMark(Offset(b.center.dx, b.top + h * 0.06), w * 0.06);
      }
      for (final x in [0.25, 0.75]) {
        c.drawLine(Offset(b.left + b.width * x, b.top), Offset(b.left + b.width * x, b.bottom), _s(_metalD, lw * 1.6));
      }
    case KO.box:
      shadow();
      c.drawRect(Rect.fromLTWH(r.left + w * 0.2, r.top + h * 0.55, w * 0.6, h * 0.08), _f(_woodD));
      c.drawRect(Rect.fromLTWH(r.left + w * 0.28, r.top + h * 0.63, w * 0.06, h * 0.37), _f(_woodD));
      c.drawRect(Rect.fromLTWH(r.left + w * 0.66, r.top + h * 0.63, w * 0.06, h * 0.37), _f(_woodD));
      final b = Rect.fromLTWH(r.left + w * 0.3, r.top + h * 0.25, w * 0.4, h * 0.3);
      c.drawRect(b, _f(const Color(0xFF6B3E5E)));
      c.drawRect(b, _s(_brass, lw));
      if (open) {
        c.drawRect(Rect.fromLTWH(b.left, b.top - h * 0.12, b.width, h * 0.06), _f(const Color(0xFF6B3E5E)));
        c.drawRect(Rect.fromLTWH(b.left + 2, b.top, b.width - 4, h * 0.05), _f(const Color(0xFF1C1015)));
      } else {
        lockMark(b.center, w * 0.06);
      }
    case KO.vase:
      shadow();
      if (open) {
        for (var i = 0; i < 5; i++) {
          final p = Offset(r.left + w * (0.2 + i * 0.15), r.bottom - h * (0.1 + (i % 2) * 0.1));
          c.drawPath(Path()
            ..moveTo(p.dx, p.dy)
            ..lineTo(p.dx + w * 0.08, p.dy - h * 0.12)
            ..lineTo(p.dx + w * 0.12, p.dy)
            ..close(), _f(const Color(0xFF3E7CB1)));
        }
      } else {
        final v = Path()
          ..moveTo(r.center.dx - w * 0.1, r.top + h * 0.05)
          ..lineTo(r.center.dx + w * 0.1, r.top + h * 0.05)
          ..quadraticBezierTo(r.center.dx + w * 0.05, r.top + h * 0.25, r.center.dx + w * 0.22, r.top + h * 0.55)
          ..quadraticBezierTo(r.center.dx + w * 0.25, r.bottom, r.center.dx, r.bottom)
          ..quadraticBezierTo(r.center.dx - w * 0.25, r.bottom, r.center.dx - w * 0.22, r.top + h * 0.55)
          ..quadraticBezierTo(r.center.dx - w * 0.05, r.top + h * 0.25, r.center.dx - w * 0.1, r.top + h * 0.05)
          ..close();
        c.drawPath(v, _f(const Color(0xFF3E7CB1)));
        c.drawPath(v, _s(const Color(0xFFF2EAD3), lw));
        c.drawLine(Offset(r.center.dx - w * 0.18, r.top + h * 0.65), Offset(r.center.dx + w * 0.18, r.top + h * 0.65), _s(const Color(0xFFF2EAD3), lw * 1.5));
      }
    case KO.vent:
      final b = r.deflate(w * 0.18);
      c.drawRect(b, _f(open ? const Color(0xFF15171B) : _metal));
      if (!open) {
        for (var i = 1; i < 6; i++) {
          c.drawLine(Offset(b.left + 3, b.top + b.height * i / 6), Offset(b.right - 3, b.top + b.height * i / 6), _s(_metalD, lw * 1.4));
        }
        for (final p in [b.topLeft, b.topRight, b.bottomLeft, b.bottomRight]) {
          final q = p + Offset(p.dx < b.center.dx ? 4 : -4, p.dy < b.center.dy ? 4 : -4);
          c.drawCircle(q, lw * 1.6, _f(const Color(0xFF3A3F45)));
          c.drawLine(q - Offset(lw * 1.2, 0), q + Offset(lw * 1.2, 0), _s(_metal, lw * 0.6));
        }
      }
    case KO.grate:
      final b = Rect.fromLTWH(r.left + w * 0.15, r.top + h * 0.25, w * 0.7, h * 0.6);
      c.drawRect(b, _f(const Color(0xFF0E0F12)));
      if (!open) {
        for (var i = 1; i < 7; i++) {
          c.drawLine(Offset(b.left + b.width * i / 7, b.top), Offset(b.left + b.width * i / 7, b.bottom), _s(_metal, lw * 1.4));
        }
        // Derinde parlayan bir şey.
        if (o.items.any(inWorld)) c.drawCircle(b.center + Offset(0, b.height * 0.2), lw * 2, _f(const Color(0xAAFFD966)));
      }
      c.drawRect(b, _s(_metalD, lw * 2));
    case KO.dark:
      final arch = Path()
        ..moveTo(r.left + w * 0.15, r.bottom)
        ..lineTo(r.left + w * 0.15, r.top + h * 0.35)
        ..arcToPoint(Offset(r.right - w * 0.15, r.top + h * 0.35), radius: Radius.circular(w * 0.35))
        ..lineTo(r.right - w * 0.15, r.bottom)
        ..close();
      c.drawPath(arch, _f(const Color(0xFF07080A)));
      if (lit || open) c.drawPath(arch, _f(const Color(0x33FFE9A8)));
      c.drawPath(arch, _s(const Color(0xFF3B3328), lw * 1.5));
      if (!open && o.lock == KL.item) lockMark(Offset(r.center.dx, r.top + h * 0.2), w * 0.04);
    case KO.clock when o.showLock != KL.none:
      paintClue(c, r, KO.clock, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: false, framed: true);
    case KO.clock:
      final cc = r.center;
      final rad = math.min(w, h) * 0.42;
      c.drawCircle(cc, rad, _f(_woodD));
      c.drawCircle(cc, rad * 0.86, _f(const Color(0xFFF5EEDC)));
      for (var i = 0; i < 12; i++) {
        final a = i * math.pi / 6;
        c.drawLine(cc + Offset(math.cos(a), math.sin(a)) * rad * 0.72, cc + Offset(math.cos(a), math.sin(a)) * rad * 0.8, _s(const Color(0xFF333333), lw));
      }
      if (open) {
        c.drawCircle(cc, rad * 0.5, _f(const Color(0xFF1C1712)));
      } else {
        // Durmuş saat; dişli yuvası boş.
        c.drawLine(cc, cc + Offset(0, -rad * 0.5), _s(const Color(0xFF222222), lw * 1.5));
        c.drawLine(cc, cc + Offset(rad * 0.35, 0), _s(const Color(0xFF222222), lw * 1.5));
        if (o.lock == KL.item) paintGear(c, cc + Offset(0, rad * 0.38), rad * 0.18, const Color(0x55333333));
      }
    case KO.shelf:
      shadow();
      final b = Rect.fromLTWH(r.left + w * 0.1, r.top, w * 0.8, h);
      c.drawRect(b, _f(_woodD));
      const cols = [Color(0xFFB23A48), Color(0xFF2E5E8C), Color(0xFFD9A441), Color(0xFF4F7F52), Color(0xFF7A4E7E), Color(0xFFE07A5F)];
      for (var row = 0; row < 3; row++) {
        final y = b.top + b.height * (row + 1) / 3;
        c.drawLine(Offset(b.left, y), Offset(b.right, y), _s(_wood, lw * 2));
        var x = b.left + w * 0.04;
        var k = row * 3 + o.slot;
        while (x < b.right - w * 0.08) {
          final bw = w * (0.05 + (k % 3) * 0.015);
          final bh = b.height / 3 * (0.6 + (k % 4) * 0.08);
          if (!(open && row == 1 && k % 5 == 0)) c.drawRect(Rect.fromLTWH(x, y - bh - lw, bw, bh), _f(cols[k % cols.length]));
          x += bw + w * 0.01;
          k++;
        }
      }
    case KO.painting:
    case KO.frame:
      final b = r.deflate(w * 0.06);
      c.drawRect(b, _f(const Color(0xFFB08D57)));
      final inner = b.deflate(w * 0.06);
      if (o.t == KO.painting && o.showLock != KL.none) {
        paintClue(c, inner, o.t, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: false, framed: true);
      } else {
        // Manzara.
        c.drawRect(inner, _f(const Color(0xFF9CC5D8)));
        c.drawPath(Path()
          ..moveTo(inner.left, inner.bottom)
          ..lineTo(inner.left + inner.width * 0.35, inner.top + inner.height * 0.35)
          ..lineTo(inner.left + inner.width * 0.6, inner.bottom - inner.height * 0.2)
          ..lineTo(inner.left + inner.width * 0.8, inner.top + inner.height * 0.5)
          ..lineTo(inner.right, inner.bottom)
          ..close(), _f(const Color(0xFF4F7F52)));
        c.drawCircle(inner.topRight + Offset(-inner.width * 0.2, inner.height * 0.25), inner.height * 0.12, _f(const Color(0xFFF2D27A)));
      }
    case KO.plant:
      shadow();
      final pot = Path()
        ..moveTo(r.center.dx - w * 0.16, r.top + h * 0.5)
        ..lineTo(r.center.dx + w * 0.16, r.top + h * 0.5)
        ..lineTo(r.center.dx + w * 0.11, r.bottom)
        ..lineTo(r.center.dx - w * 0.11, r.bottom)
        ..close();
      for (var i = 0; i < 7; i++) {
        final a = -math.pi / 2 + (i - 3) * 0.35;
        final tip = Offset(r.center.dx, r.top + h * 0.5) + Offset(math.cos(a), math.sin(a)) * h * (0.55 + (i % 2) * 0.1);
        c.drawLine(Offset(r.center.dx, r.top + h * 0.5), tip, _s(const Color(0xFF3F7D3A), lw * 3));
      }
      c.drawPath(pot, _f(const Color(0xFFB5643C)));
      if (open) c.drawOval(Rect.fromCenter(center: Offset(r.center.dx, r.top + h * 0.52), width: w * 0.3, height: h * 0.1), _f(const Color(0xFF3A2416)));
    case KO.poster:
      final b = Rect.fromCenter(center: r.center, width: h * 0.75, height: h * 0.95);
      c.drawRect(b, _f(const Color(0xFFF1E7D0)));
      if (o.showLock != KL.none) {
        paintClue(c, b.deflate(b.width * 0.1), o.t, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: false, framed: true);
      } else {
        c.drawCircle(b.center, b.width * 0.25, _f(const Color(0xFFE07A5F)));
      }
      c.drawCircle(Offset(b.center.dx, b.top + 3), 2, _f(const Color(0xFFB23A48)));
    case KO.tile:
      final b = Rect.fromCenter(center: r.center, width: h * 0.9, height: h * 0.9);
      c.drawRect(b, _f(const Color(0xFF2E6F8E)));
      c.drawRect(b.deflate(b.width * 0.05), _s(const Color(0xFFF1E7D0), lw));
      if (o.showLock != KL.none) paintClue(c, b.deflate(b.width * 0.12), o.t, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: false, framed: true);
    case KO.rug:
      final b = Rect.fromLTWH(r.left, r.top + h * 0.2, w, h * 0.75);
      if (open && o.showLock == KL.none) {
        // Kenara dürülmüş kilim.
        c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(b.right - w * 0.18, b.top, w * 0.18, b.height), Radius.circular(w * 0.08)), _f(const Color(0xFF9E2B25)));
      } else {
        c.drawRect(b, _f(const Color(0xFF9E2B25)));
        c.drawRect(b.deflate(w * 0.04), _s(const Color(0xFFE9C46A), lw * 1.5));
        if (o.showLock != KL.none) {
          paintClue(c, b.deflate(w * 0.08), o.t, o.shows, o.showLock, o.showStyle, lit: lit, colorBlind: false, framed: true);
        } else {
          for (var i = 0; i < 4; i++) {
            final p = Offset(b.left + b.width * (i + 0.5) / 4, b.center.dy);
            c.drawPath(Path()
              ..moveTo(p.dx, p.dy - b.height * 0.25)
              ..lineTo(p.dx + b.width * 0.06, p.dy)
              ..lineTo(p.dx, p.dy + b.height * 0.25)
              ..lineTo(p.dx - b.width * 0.06, p.dy)
              ..close(), _f(const Color(0xFFE9C46A)));
          }
        }
      }
    case KO.hatch:
      final b = Rect.fromLTWH(r.left + w * 0.15, r.top + h * 0.2, w * 0.7, h * 0.7);
      if (open) {
        c.drawRect(b, _f(const Color(0xFF0E0F12)));
      } else {
        c.drawRect(b, _f(_woodD));
        for (var i = 1; i < 4; i++) {
          c.drawLine(Offset(b.left, b.top + b.height * i / 4), Offset(b.right, b.top + b.height * i / 4), _s(const Color(0xFF3A2416), lw));
        }
        c.drawCircle(Offset(b.center.dx, b.top + b.height * 0.2), w * 0.03, _s(_metal, lw * 1.5));
        lockMark(b.center + Offset(0, b.height * 0.15), w * 0.04);
      }
      c.drawRect(b, _s(_metalD, lw));
  }
}

/// Şifre çarkı.
void paintWheel(Canvas c, Rect r, int lock, int v, {bool colorBlind = false}) {
  c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), _f(const Color(0xFFE9E2D0)));
  c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(10)), _s(const Color(0xFF6B5B3E), 2));
  final up = Offset(r.center.dx, r.top + r.height * 0.13), dn = Offset(r.center.dx, r.bottom - r.height * 0.13);
  final ch = r.width * 0.16;
  c.drawPath(Path()
    ..moveTo(up.dx - ch, up.dy + ch * 0.5)
    ..lineTo(up.dx, up.dy - ch * 0.5)
    ..lineTo(up.dx + ch, up.dy + ch * 0.5), _s(const Color(0xFF6B5B3E), 3));
  c.drawPath(Path()
    ..moveTo(dn.dx - ch, dn.dy - ch * 0.5)
    ..lineTo(dn.dx, dn.dy + ch * 0.5)
    ..lineTo(dn.dx + ch, dn.dy - ch * 0.5), _s(const Color(0xFF6B5B3E), 3));
  final m = r.center;
  final s = r.width * 0.3;
  switch (lock) {
    case KL.digits:
      freeText(c, '$v', m, r.width * 0.5, const Color(0xFF22303F), bold: true);
    case KL.colors:
      c.drawCircle(m, s, _f(EscapeGame.kCodeColors[v]));
      if (colorBlind) _pips(c, m, s * 0.7, v + 1);
    case KL.symbols:
      paintSymbol(c, v, m, s, const Color(0xFF22303F));
    default:
      paintArrow(c, v, m, s, const Color(0xFF22303F));
  }
}

void _pips(Canvas c, Offset m, double r, int n) {
  for (var i = 0; i < n; i++) {
    final a = 2 * math.pi * i / n;
    c.drawCircle(m + Offset(math.cos(a), math.sin(a)) * r * (n == 1 ? 0 : 0.6), r * 0.16, _f(Colors.white));
  }
}

/// Altı simge: güneş, ay, yıldız, kalp, damla, yaprak.
void paintSymbol(Canvas c, int k, Offset m, double s, Color col) {
  final p = _f(col);
  switch (k % 6) {
    case 0:
      c.drawCircle(m, s * 0.45, p);
      for (var i = 0; i < 8; i++) {
        final a = i * math.pi / 4;
        c.drawLine(m + Offset(math.cos(a), math.sin(a)) * s * 0.62, m + Offset(math.cos(a), math.sin(a)) * s * 0.95, _s(col, s * 0.14));
      }
    case 1:
      final path = Path()
        ..addOval(Rect.fromCircle(center: m, radius: s * 0.8))
        ..addOval(Rect.fromCircle(center: m + Offset(s * 0.38, -s * 0.2), radius: s * 0.7));
      path.fillType = PathFillType.evenOdd;
      c.save();
      c.clipPath(Path()..addOval(Rect.fromCircle(center: m, radius: s * 0.8)));
      c.drawPath(path, p);
      c.restore();
    case 2:
      final path = Path();
      for (var i = 0; i < 10; i++) {
        final a = -math.pi / 2 + i * math.pi / 5;
        final rr = i.isEven ? s * 0.95 : s * 0.4;
        final q = m + Offset(math.cos(a), math.sin(a)) * rr;
        i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
      }
      c.drawPath(path..close(), p);
    case 3:
      final path = Path()
        ..moveTo(m.dx, m.dy + s * 0.8)
        ..cubicTo(m.dx - s * 1.2, m.dy - s * 0.1, m.dx - s * 0.5, m.dy - s * 0.95, m.dx, m.dy - s * 0.35)
        ..cubicTo(m.dx + s * 0.5, m.dy - s * 0.95, m.dx + s * 1.2, m.dy - s * 0.1, m.dx, m.dy + s * 0.8)
        ..close();
      c.drawPath(path, p);
    case 4:
      final path = Path()
        ..moveTo(m.dx, m.dy - s * 0.95)
        ..quadraticBezierTo(m.dx + s * 0.75, m.dy + s * 0.05, m.dx + s * 0.55, m.dy + s * 0.45)
        ..arcToPoint(Offset(m.dx - s * 0.55, m.dy + s * 0.45), radius: Radius.circular(s * 0.6))
        ..quadraticBezierTo(m.dx - s * 0.75, m.dy + s * 0.05, m.dx, m.dy - s * 0.95)
        ..close();
      c.drawPath(path, p);
    default:
      final path = Path()
        ..moveTo(m.dx - s * 0.8, m.dy + s * 0.8)
        ..quadraticBezierTo(m.dx - s * 0.8, m.dy - s * 0.8, m.dx + s * 0.8, m.dy - s * 0.8)
        ..quadraticBezierTo(m.dx + s * 0.8, m.dy + s * 0.8, m.dx - s * 0.8, m.dy + s * 0.8)
        ..close();
      c.drawPath(path, p);
      c.drawLine(m + Offset(-s * 0.8, s * 0.8), m + Offset(s * 0.4, -s * 0.4), _s(const Color(0x88FFFFFF), s * 0.08));
  }
}

/// Yön oku: 0 yukarı, 1 sağ, 2 aşağı, 3 sol.
void paintArrow(Canvas c, int k, Offset m, double s, Color col) {
  c.save();
  c.translate(m.dx, m.dy);
  c.rotate(k * math.pi / 2);
  final path = Path()
    ..moveTo(0, -s)
    ..lineTo(s * 0.8, 0)
    ..lineTo(s * 0.3, 0)
    ..lineTo(s * 0.3, s)
    ..lineTo(-s * 0.3, s)
    ..lineTo(-s * 0.3, 0)
    ..lineTo(-s * 0.8, 0)
    ..close();
  c.drawPath(path, _f(col));
  c.restore();
}

/// Tablodaki sayılan şekiller: daire, üçgen, kare, eşkenar dörtgen.
void paintShape(Canvas c, int k, Offset m, double s, Color col) {
  final p = _f(col);
  switch (k % 4) {
    case 0:
      c.drawCircle(m, s, p);
    case 1:
      c.drawPath(Path()
        ..moveTo(m.dx, m.dy - s)
        ..lineTo(m.dx + s, m.dy + s * 0.8)
        ..lineTo(m.dx - s, m.dy + s * 0.8)
        ..close(), p);
    case 2:
      c.drawRect(Rect.fromCenter(center: m, width: s * 1.7, height: s * 1.7), p);
    default:
      c.drawPath(Path()
        ..moveTo(m.dx, m.dy - s * 1.1)
        ..lineTo(m.dx + s * 0.8, m.dy)
        ..lineTo(m.dx, m.dy + s * 1.1)
        ..lineTo(m.dx - s * 0.8, m.dy)
        ..close(), p);
  }
}

void paintClockIcon(Canvas c, Offset m, double s) {
  c.drawCircle(m, s, _f(const Color(0xFFF5EEDC)));
  c.drawCircle(m, s, _s(const Color(0xFF6B5B3E), 2));
  c.drawLine(m, m + Offset(0, -s * 0.6), _s(const Color(0xFF222222), 2));
  c.drawLine(m, m + Offset(s * 0.45, 0), _s(const Color(0xFF222222), 2));
}

void paintGear(Canvas c, Offset m, double s, Color col) {
  final path = Path();
  for (var i = 0; i < 16; i++) {
    final a = i * math.pi / 8;
    final rr = i.isEven ? s : s * 0.75;
    final q = m + Offset(math.cos(a), math.sin(a)) * rr;
    i == 0 ? path.moveTo(q.dx, q.dy) : path.lineTo(q.dx, q.dy);
  }
  path.close();
  path.addOval(Rect.fromCircle(center: m, radius: s * 0.3));
  path.fillType = PathFillType.evenOdd;
  c.drawPath(path, _f(col));
}

/// Duvardaki şifre gösterimi (tablo, saat, afiş, karo, kilim, karanlık köşe).
void paintClue(Canvas c, Rect r, int objType, List<int> code, int lock, int style,
    {required bool lit, required bool colorBlind, bool framed = false}) {
  if (objType == KO.dark) {
    c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(12)), _f(const Color(0xFF050608)));
    if (!lit) return;
    c.drawCircle(r.center, r.shortestSide * 0.45, _f(const Color(0x40FFE9A8)));
    final n = code.length;
    for (var i = 0; i < n; i++) {
      freeText(c, '${code[i]}', Offset(r.left + r.width * (i + 0.5) / n, r.center.dy), r.shortestSide * 0.28, const Color(0xFFFFE27A), bold: true);
    }
    return;
  }
  if (objType == KO.clock || style == KS.clock) {
    final cc = r.center;
    final rad = r.shortestSide * 0.45;
    c.drawCircle(cc, rad, _f(_woodD));
    c.drawCircle(cc, rad * 0.86, _f(const Color(0xFFF5EEDC)));
    for (var i = 0; i < 12; i++) {
      final a = i * math.pi / 6 - math.pi / 2;
      final big = i % 3 == 0;
      c.drawLine(cc + Offset(math.cos(a), math.sin(a)) * rad * (big ? 0.62 : 0.7), cc + Offset(math.cos(a), math.sin(a)) * rad * 0.8,
          _s(const Color(0xFF333333), math.max(1, rad * (big ? 0.06 : 0.03))));
    }
    final hh = code[0], mm = code[1] * 10 + code[2];
    final ha = (hh % 12 + mm / 60) * math.pi / 6 - math.pi / 2;
    final ma = mm * math.pi / 30 - math.pi / 2;
    c.drawLine(cc, cc + Offset(math.cos(ha), math.sin(ha)) * rad * 0.45, _s(const Color(0xFF222222), rad * 0.08));
    c.drawLine(cc, cc + Offset(math.cos(ma), math.sin(ma)) * rad * 0.7, _s(const Color(0xFF222222), rad * 0.05));
    c.drawCircle(cc, rad * 0.06, _f(const Color(0xFF222222)));
    return;
  }
  if (!framed) c.drawRRect(RRect.fromRectAndRadius(r, const Radius.circular(8)), _f(const Color(0xFFF1E7D0)));
  final n = code.length;
  switch (lock) {
    case KL.digits:
      if (style == KS.shapes) {
        // Her şekilden kod hanesi kadar (sabit dağılım: şeklin sırası ve sayısı).
        c.drawRect(r, _f(const Color(0xFF213A4F)));
        final cells = <Offset>[];
        const cols = 6, rows = 5;
        for (var y = 0; y < rows; y++) {
          for (var x = 0; x < cols; x++) {
            cells.add(Offset(r.left + r.width * (x + 0.5) / cols, r.top + r.height * (y + 0.5) / rows));
          }
        }
        // Yerleşim: hücreler sabit bir karışık sırayla doldurulur.
        final order = [for (var i = 0; i < cells.length; i++) (i * 7 + 3) % cells.length];
        var k = 0;
        final s = math.min(r.width / cols, r.height / rows) * 0.32;
        const tint = [Color(0xFFF2C230), Color(0xFFE07A5F), Color(0xFF8BD3C7), Color(0xFFF1E7D0)];
        for (var sh = 0; sh < n; sh++) {
          for (var j = 0; j < code[sh] && k < cells.length; j++) {
            paintShape(c, sh, cells[order[k++]], s, tint[sh]);
          }
        }
      } else {
        for (var i = 0; i < n; i++) {
          freeText(c, '${code[i]}', Offset(r.left + r.width * (i + 0.5) / n, r.center.dy), math.min(r.height * 0.5, r.width / n * 0.8), const Color(0xFF22303F),
              bold: true);
        }
      }
    case KL.colors:
      for (var i = 0; i < n; i++) {
        final band = Rect.fromLTWH(r.left + r.width * i / n, r.top, r.width / n, r.height);
        c.drawRect(band.deflate(1), _f(EscapeGame.kCodeColors[code[i]]));
        if (colorBlind) _pips(c, band.center, band.width * 0.3, code[i] + 1);
      }
    case KL.symbols:
      for (var i = 0; i < n; i++) {
        paintSymbol(c, code[i], Offset(r.left + r.width * (i + 0.5) / n, r.center.dy), math.min(r.height * 0.32, r.width / n * 0.36), const Color(0xFFF2C230));
      }
    default:
      for (var i = 0; i < n; i++) {
        paintArrow(c, code[i], Offset(r.left + r.width * (i + 0.5) / n, r.center.dy), math.min(r.height * 0.3, r.width / n * 0.34), const Color(0xFFE9C46A));
      }
  }
}

/// İpucu eşyasının büyük görünümü (not, yırtık not, tomar, fotoğraf, kart).
void paintPaper(Canvas c, Rect r, EItem e, {required bool colorBlind}) {
  final paper = e.t == KI.photo ? Rect.fromCenter(center: r.center, width: r.width * 0.8, height: r.height * 0.7) : r.deflate(r.width * 0.05);
  final path = Path()..addRect(paper);
  if (e.t == KI.noteA || e.t == KI.noteB) {
    // Yırtık kenar.
    final half = Path();
    final left = e.t == KI.noteA;
    final x0 = left ? paper.left : paper.center.dx, x1 = left ? paper.center.dx : paper.right;
    half.moveTo(left ? x0 : x1, paper.top);
    half.lineTo(left ? x1 : x0, paper.top);
    for (var i = 1; i <= 10; i++) {
      half.lineTo((left ? x1 : x0) + (i.isEven ? 6 : -6), paper.top + paper.height * i / 10);
    }
    half.lineTo(left ? x0 : x1, paper.bottom);
    half.close();
    c.drawPath(half, _f(const Color(0xFFF4ECD8)));
    final n = e.shows.length;
    for (var i = 0; i < n; i++) {
      final x = left ? paper.left + (paper.width / 2) * (i + 0.5) / n : paper.center.dx + (paper.width / 2) * (i + 0.5) / n;
      freeText(c, '${e.shows[i]}', Offset(x, paper.center.dy), paper.height * 0.22, const Color(0xFF22303F), bold: true);
    }
    return;
  }
  c.drawPath(path, _f(e.t == KI.scroll ? const Color(0xFFE9D8AE) : const Color(0xFFF4ECD8)));
  if (e.t == KI.scroll) {
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(paper.left - 6, paper.top - 4, 12, paper.height + 8), const Radius.circular(6)), _f(_woodD));
    c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(paper.right - 6, paper.top - 4, 12, paper.height + 8), const Radius.circular(6)), _f(_woodD));
  }
  for (var i = 1; i < 6; i++) {
    c.drawLine(Offset(paper.left + 10, paper.top + paper.height * i / 6), Offset(paper.right - 10, paper.top + paper.height * i / 6), _s(const Color(0x22000000), 1));
  }
  final inner = paper.deflate(paper.width * 0.12);
  paintClue(c, Rect.fromCenter(center: inner.center, width: inner.width, height: inner.height * 0.5), -1, e.shows, e.showLock,
      KS.plain, lit: true, colorBlind: colorBlind, framed: true);
}

/// Envanterdeki eşyanın simgesi.
void paintItem(Canvas c, Rect r, EItem e) {
  final m = r.center;
  final s = r.shortestSide / 2;
  final lw = math.max(1.5, s * 0.12);
  switch (e.t) {
    case KI.key:
      const tints = [Color(0xFFD6A93E), Color(0xFFC0C7CF), Color(0xFFB87333), Color(0xFF6FA8DC)];
      final col = tints[e.tint % 4];
      c.drawCircle(m + Offset(-s * 0.45, 0), s * 0.35, _s(col, lw * 1.4));
      c.drawLine(m + Offset(-s * 0.1, 0), m + Offset(s * 0.85, 0), _s(col, lw * 1.4));
      c.drawLine(m + Offset(s * 0.55, 0), m + Offset(s * 0.55, s * 0.3), _s(col, lw * 1.2));
      c.drawLine(m + Offset(s * 0.8, 0), m + Offset(s * 0.8, s * 0.35), _s(col, lw * 1.2));
    case KI.screwdriver:
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: m + Offset(-s * 0.45, 0), width: s * 0.8, height: s * 0.4), Radius.circular(s * 0.15)), _f(const Color(0xFFD64541)));
      c.drawLine(m + Offset(-s * 0.05, 0), m + Offset(s * 0.85, 0), _s(_metal, lw));
    case KI.hammer:
      c.drawLine(m + Offset(-s * 0.7, s * 0.7), m + Offset(s * 0.25, -s * 0.25), _s(_wood, lw * 1.6));
      c.save();
      c.translate(m.dx + s * 0.3, m.dy - s * 0.3);
      c.rotate(math.pi / 4);
      c.drawRect(Rect.fromCenter(center: Offset.zero, width: s * 1.0, height: s * 0.4), _f(_metalD));
      c.restore();
    case KI.crowbar:
      final p = Path()
        ..moveTo(m.dx - s * 0.8, m.dy + s * 0.8)
        ..lineTo(m.dx + s * 0.5, m.dy - s * 0.5)
        ..quadraticBezierTo(m.dx + s * 0.8, m.dy - s * 0.85, m.dx + s * 0.55, m.dy - s * 0.85);
      c.drawPath(p, _s(const Color(0xFFD64541), lw * 1.4));
    case KI.flashlight:
    case KI.lamp:
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: m + Offset(-s * 0.2, 0), width: s * 1.1, height: s * 0.45), Radius.circular(s * 0.1)), _f(const Color(0xFF3C4352)));
      c.drawPath(Path()
        ..moveTo(m.dx + s * 0.35, m.dy - s * 0.22)
        ..lineTo(m.dx + s * 0.6, m.dy - s * 0.38)
        ..lineTo(m.dx + s * 0.6, m.dy + s * 0.38)
        ..lineTo(m.dx + s * 0.35, m.dy + s * 0.22)
        ..close(), _f(_metal));
      if (e.t == KI.lamp) {
        c.drawPath(Path()
          ..moveTo(m.dx + s * 0.6, m.dy - s * 0.3)
          ..lineTo(m.dx + s * 1.0, m.dy - s * 0.7)
          ..lineTo(m.dx + s * 1.0, m.dy + s * 0.7)
          ..lineTo(m.dx + s * 0.6, m.dy + s * 0.3)
          ..close(), _f(const Color(0x99FFE27A)));
      }
    case KI.battery:
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromCenter(center: m, width: s * 1.2, height: s * 0.6), Radius.circular(s * 0.1)), _f(const Color(0xFF3FA357)));
      c.drawRect(Rect.fromCenter(center: m + Offset(s * 0.68, 0), width: s * 0.14, height: s * 0.26), _f(_metal));
      freeText(c, '+', m + Offset(s * 0.3, 0), s * 0.45, Colors.white, bold: true);
    case KI.magnet:
    case KI.hook:
      final p = Path()
        ..moveTo(m.dx - s * 0.45, m.dy - s * 0.5)
        ..lineTo(m.dx - s * 0.45, m.dy + s * 0.05)
        ..arcToPoint(Offset(m.dx + s * 0.45, m.dy + s * 0.05), radius: Radius.circular(s * 0.45), clockwise: false)
        ..lineTo(m.dx + s * 0.45, m.dy - s * 0.5);
      c.drawPath(p, _s(const Color(0xFFD64541), lw * 2.2));
      c.drawLine(m + Offset(-s * 0.45, -s * 0.5), m + Offset(-s * 0.45, -s * 0.3), _s(_metal, lw * 2.2));
      c.drawLine(m + Offset(s * 0.45, -s * 0.5), m + Offset(s * 0.45, -s * 0.3), _s(_metal, lw * 2.2));
      if (e.t == KI.hook) {
        c.drawLine(m + Offset(0, s * 0.5), m + Offset(0, s * 0.95), _s(const Color(0xFFC9A66B), lw));
        c.drawLine(m + Offset(-s * 0.45, -s * 0.5), m + Offset(0, -s * 0.95), _s(const Color(0xFFC9A66B), lw));
        c.drawLine(m + Offset(s * 0.45, -s * 0.5), m + Offset(0, -s * 0.95), _s(const Color(0xFFC9A66B), lw));
      }
    case KI.rope:
      for (var i = 0; i < 3; i++) {
        c.drawOval(Rect.fromCenter(center: m + Offset(0, (i - 1) * s * 0.15), width: s * (1.5 - i * 0.2), height: s * 0.7), _s(const Color(0xFFC9A66B), lw));
      }
    case KI.gear:
      paintGear(c, m, s * 0.85, const Color(0xFFB0B7BF));
    default:
      // İpucu eşyaları: küçük kâğıt.
      final paper = Rect.fromCenter(center: m, width: s * 1.4, height: s * 1.7);
      if (e.t == KI.scroll) {
        c.drawRect(paper.deflate(s * 0.1), _f(const Color(0xFFE9D8AE)));
        c.drawLine(paper.topLeft + Offset(s * 0.05, 0), paper.topRight - Offset(s * 0.05, 0), _s(_woodD, lw * 1.6));
        c.drawLine(paper.bottomLeft + Offset(s * 0.05, 0), paper.bottomRight - Offset(s * 0.05, 0), _s(_woodD, lw * 1.6));
      } else if (e.t == KI.photo) {
        c.drawRect(paper, _f(Colors.white));
        final inner = Rect.fromLTWH(paper.left + s * 0.1, paper.top + s * 0.1, paper.width - s * 0.2, paper.height * 0.65);
        for (var i = 0; i < e.shows.length; i++) {
          c.drawRect(Rect.fromLTWH(inner.left + inner.width * i / e.shows.length, inner.top, inner.width / e.shows.length, inner.height), _f(EscapeGame.kCodeColors[e.shows[i]]));
        }
      } else {
        final torn = e.t == KI.noteA || e.t == KI.noteB;
        final pr = torn ? Rect.fromLTWH(e.t == KI.noteA ? paper.left : paper.center.dx, paper.top, paper.width / 2, paper.height) : paper;
        c.drawRect(pr, _f(const Color(0xFFF4ECD8)));
        for (var i = 1; i < 5; i++) {
          c.drawLine(Offset(pr.left + 3, pr.top + pr.height * i / 5), Offset(pr.right - 3, pr.top + pr.height * i / 5), _s(const Color(0x55000000), 1));
        }
        if (e.t == KI.card) paintArrow(c, 1, pr.center, s * 0.35, const Color(0xFF2F7FD1));
      }
  }
}
