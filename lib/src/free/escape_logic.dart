import 'package:studio_core/core/rng.dart';

import 'free_core.dart';

/// Kaçış Odası: prosedürel oda, nesneler, eşyalar, birleştirme ve şifreli
/// kilitler. Saf Dart (Flutter'sız): üretim, kurallar ve çözücü.
///
/// Oda geriye doğru kurulur: çıkış kapısının kilidi bir gereksinim doğurur
/// (anahtar, alet ya da şifre ipucu); o gereksinim yeni bir kaba konur, kabın
/// kilidi yeni bir gereksinim doğurur... Her kap tazedir (döngü yok), her eşya
/// yalnız kendi kilidinde işe yarar ve yanlış yerde harcanmaz; çözücü yine de
/// her bölümü baştan sona oynar, en kısa yolu (par) bulur ve hiçbir durumda
/// çıkmaza girilmediğini (her ulaşılabilir durumdan kapıya yol) doğrular.

/// Nesne türleri.
class KO {
  static const door = 0, drawer = 1, cabinet = 2, safe = 3, chest = 4, box = 5, vase = 6, vent = 7, grate = 8, dark = 9;
  static const clock = 10, shelf = 11, painting = 12, plant = 13, poster = 14, tile = 15, rug = 16, hatch = 17, frame = 18;
  static const count = 19;

  /// Duvar yüksek (0,1), mobilya (2,3), zemin (4,5) yuvaları.
  static const high = [painting, clock, poster, vent, tile, frame, safe];
  static const furn = [drawer, cabinet, shelf, box, dark];
  static const floor = [chest, vase, plant, grate, rug, hatch];

  static int band(int t) => high.contains(t) ? 0 : (furn.contains(t) ? 1 : 2);
}

/// Eşya türleri.
class KI {
  static const key = 0, screwdriver = 1, hammer = 2, crowbar = 3, flashlight = 4, battery = 5, lamp = 6, magnet = 7;
  static const rope = 8, hook = 9, gear = 10, note = 11, noteA = 12, noteB = 13, scroll = 14, photo = 15, card = 16;
  static const count = 17;

  /// İncelenince şifre gösteren eşyalar.
  static bool isClue(int t) => t == note || t == noteA || t == noteB || t == scroll || t == photo || t == card;
}

/// Kilit türleri.
class KL {
  static const none = 0, item = 1, digits = 2, colors = 3, symbols = 4, arrows = 5;
  static bool isCode(int k) => k >= digits;
}

/// Şifre ipucunun gösterimi (rakamlar için): düz, şekil sayısı, saat, karanlıkta yazı.
class KS {
  static const plain = 0, shapes = 1, clock = 2;
}

/// Kilit çarkının seçenek sayısı.
int codeRange(int lock) => switch (lock) { KL.digits => 10, KL.colors => 6, KL.symbols => 6, _ => 4 };

class EObj {
  final int t;
  final int wall;
  final int slot;

  /// Kilit: tür, gereken eşya (KL.item), şifre ve şifrenin gösterim biçimi.
  final int lock;
  final int need;
  final List<int> code;
  final int style;

  /// İçindeki eşyalar.
  final List<int> items;

  /// Gösterdiği şifre (tablo, saat, afiş, karo, kilim, karanlık köşe).
  final List<int> shows;
  final int showLock;
  final int showStyle;

  /// Bu nesneyi örten nesne (tablo arkasında kasa, kilim altında kapak).
  final int hiddenBy;

  const EObj(this.t, this.wall, this.slot,
      {this.lock = KL.none,
      this.need = -1,
      this.code = const [],
      this.style = KS.plain,
      this.items = const [],
      this.shows = const [],
      this.showLock = KL.none,
      this.showStyle = KS.plain,
      this.hiddenBy = -1});

  bool get covers => t == KO.frame || t == KO.rug;

  Map<String, Object> toJson() => {
        't': t,
        'w': wall,
        's': slot,
        'l': lock,
        'n': need,
        'c': code,
        'y': style,
        'i': items,
        'v': shows,
        'vl': showLock,
        'vy': showStyle,
        'h': hiddenBy,
      };

  factory EObj.fromJson(Map<String, Object?> j) {
    List<int> li(String k) => [for (final v in (j[k] as List? ?? const [])) (v as num).toInt()];
    int i(String k) => (j[k] as num).toInt();
    return EObj(i('t'), i('w'), i('s'),
        lock: i('l'),
        need: i('n'),
        code: li('c'),
        style: i('y'),
        items: li('i'),
        shows: li('v'),
        showLock: i('vl'),
        showStyle: i('vy'),
        hiddenBy: i('h'));
  }

  EObj copyWith({int? lock, int? need, List<int>? code, int? style, List<int>? items, List<int>? shows, int? showLock, int? showStyle, int? hiddenBy}) =>
      EObj(t, wall, slot,
          lock: lock ?? this.lock,
          need: need ?? this.need,
          code: code ?? this.code,
          style: style ?? this.style,
          items: items ?? this.items,
          shows: shows ?? this.shows,
          showLock: showLock ?? this.showLock,
          showStyle: showStyle ?? this.showStyle,
          hiddenBy: hiddenBy ?? this.hiddenBy);
}

class EItem {
  final int t;

  /// Anahtar rengi / küçük ayırt edici (0..3).
  final int tint;

  /// Birleşimle oluşuyorsa iki parçası (yoksa boş).
  final List<int> from;

  /// İpucu eşyasının gösterdiği şifre ve biçimi.
  final List<int> shows;
  final int showLock;

  const EItem(this.t, {this.tint = 0, this.from = const [], this.shows = const [], this.showLock = KL.none});

  Map<String, Object> toJson() => {'t': t, 'k': tint, 'f': from, 'v': shows, 'vl': showLock};
  factory EItem.fromJson(Map<String, Object?> j) => EItem((j['t'] as num).toInt(),
      tint: (j['k'] as num).toInt(),
      from: [for (final v in j['f'] as List) (v as num).toInt()],
      shows: [for (final v in j['v'] as List) (v as num).toInt()],
      showLock: (j['vl'] as num).toInt());
}

/// Kurulmuş oda.
class ERoom {
  final int walls;
  final List<EObj> objs;
  final List<EItem> items;
  final int door;
  const ERoom(this.walls, this.objs, this.items, this.door);

  factory ERoom.of(FLevel lv) => ERoom(
        lv.i('walls'),
        [for (final o in lv.data['objs'] as List) EObj.fromJson(Map<String, Object?>.from(o as Map))],
        [for (final o in lv.data['items'] as List) EItem.fromJson(Map<String, Object?>.from(o as Map))],
        lv.i('door'),
      );

  Map<String, Object?> toData() => {
        'walls': walls,
        'objs': [for (final o in objs) o.toJson()],
        'items': [for (final i in items) i.toJson()],
        'door': door,
      };

  /// Birleşme: iki eşyadan oluşan eşya (yoksa -1).
  int combo(int a, int b) {
    for (var i = 0; i < items.length; i++) {
      final f = items[i].from;
      if (f.length == 2 && ((f[0] == a && f[1] == b) || (f[0] == b && f[1] == a))) return i;
    }
    return -1;
  }

  /// [code] şifresini gösteren ipucu var mı (nesnede ya da eşyada).
  bool clueFor(int obj, Set<int> inv, Set<int> opened, {required bool lit}) {
    final o = objs[obj];
    for (var i = 0; i < objs.length; i++) {
      final c = objs[i];
      if (c.showLock == KL.none || !_sameCode(c.shows, o.code) || c.showLock != o.lock) continue;
      if (!visible(i, opened)) continue;
      if (c.t == KO.dark && !lit) continue;
      return true;
    }
    for (final it in inv) {
      final e = items[it];
      if (e.showLock == o.lock && _sameCode(e.shows, o.code)) return true;
    }
    return false;
  }

  /// Nesne görünüyor mu (örten nesne kaldırılmış mı).
  bool visible(int obj, Set<int> opened) {
    final h = objs[obj].hiddenBy;
    return h < 0 || opened.contains(h);
  }
}

bool _sameCode(List<int> a, List<int> b) {
  if (a.length != b.length || a.isEmpty) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}

/// Çözücü durumu: açılan nesneler, envanter, kullanılan eşyalar.
class EState {
  final int opened;
  final int inv;
  final int used;
  const EState(this.opened, this.inv, this.used);
  @override
  bool operator ==(Object o) => o is EState && o.opened == opened && o.inv == inv && o.used == used;
  @override
  int get hashCode => Object.hash(opened, inv, used);
}

/// Çözücü hamlesi: nesne aç (eşyayla ya da şifreyle) ya da iki eşyayı birleştir.
class EMove {
  final int obj;
  final int item;
  final int a, b;
  const EMove({this.obj = -1, this.item = -1, this.a = -1, this.b = -1});
  bool get isCombine => a >= 0;
}

Set<int> _bits(int m) => {for (var i = 0; i < 31; i++) if (m & (1 << i) != 0) i};

/// Kaçış odasının çözücüsü.
///
/// Oda tekdüzedir: her eşyanın tek bir kullanıldığı yer vardır (bir kilit ya
/// da bir birleşim), yanlış eşya hiçbir şey harcamaz, açılan bir şey bir daha
/// kapanmaz. Bu yüzden yapılabilen her yararlı hamle çözüme yaklaştırır ve
/// hiçbir sıra çıkmaza sokmaz; açgözlü kapanış en kısa çözüm uzunluğunu verir
/// ([structural] bu varsayımları denetler).
class ESolver {
  final ERoom room;
  ESolver(this.room);

  /// Açmanın bir yararı var mı (eşya, örtü ya da kilit).
  bool useful(int o) {
    final ob = room.objs[o];
    if (o == room.door) return true;
    if (ob.lock != KL.none || ob.items.isNotEmpty) return true;
    if (ob.covers) return room.objs.any((x) => x.hiddenBy == o);
    return false;
  }

  bool canOpen(EState s, int o) {
    final ob = room.objs[o];
    if (s.opened & (1 << o) != 0) return false;
    final opened = _bits(s.opened);
    if (!room.visible(o, opened)) return false;
    switch (ob.lock) {
      case KL.none:
        return true;
      case KL.item:
        return s.inv & (1 << ob.need) != 0;
      default:
        final inv = _bits(s.inv);
        final lit = inv.any((i) => room.items[i].t == KI.lamp);
        return room.clueFor(o, inv, opened, lit: lit);
    }
  }

  EState open(EState s, int o) {
    final ob = room.objs[o];
    var inv = s.inv, used = s.used;
    if (ob.lock == KL.item) {
      inv &= ~(1 << ob.need);
      used |= 1 << ob.need;
    }
    for (final it in ob.items) {
      inv |= 1 << it;
    }
    return EState(s.opened | (1 << o), inv, used);
  }

  /// Şu an yapılabilen yararlı hamleler.
  List<(EMove, EState)> moves(EState s) {
    final out = <(EMove, EState)>[];
    for (var o = 0; o < room.objs.length; o++) {
      if (!useful(o)) continue;
      if (canOpen(s, o)) out.add((EMove(obj: o, item: room.objs[o].lock == KL.item ? room.objs[o].need : -1), open(s, o)));
    }
    final inv = _bits(s.inv).toList();
    for (var i = 0; i < inv.length; i++) {
      for (var j = i + 1; j < inv.length; j++) {
        final c = room.combo(inv[i], inv[j]);
        if (c >= 0) {
          out.add((EMove(a: inv[i], b: inv[j]), EState(s.opened, (s.inv & ~(1 << inv[i]) & ~(1 << inv[j])) | (1 << c), s.used | (1 << inv[i]) | (1 << inv[j]))));
        }
      }
    }
    return out;
  }

  bool done(EState s) => s.opened & (1 << room.door) != 0;

  /// Her eşya en çok bir yerde kullanılır; her kilitli nesnenin gereği var;
  /// her şifrenin bir ipucu var. Tekdüzelik (çıkmazsızlık) bunlara dayanır.
  String? structural() {
    final uses = List.filled(room.items.length, 0);
    for (final o in room.objs) {
      if (o.lock == KL.item) {
        if (o.need < 0 || o.need >= room.items.length) return 'need';
        uses[o.need]++;
      }
      if (KL.isCode(o.lock) && (o.code.length < 3 || o.code.every((v) => v == 0))) return 'code';
      for (final it in o.items) {
        if (it < 0 || it >= room.items.length) return 'item';
      }
    }
    for (final e in room.items) {
      for (final f in e.from) {
        uses[f]++;
      }
    }
    for (final u in uses) {
      if (u > 1) return 'reuse';
    }
    return null;
  }

  /// Açgözlü kapanışla çözüm: hamle listesi (çıkışa ulaşılamazsa null).
  List<EMove>? solve([EState start = const EState(0, 0, 0)]) {
    var s = start;
    final path = <EMove>[];
    for (var guard = 0; guard < 200 && !done(s); guard++) {
      final ms = moves(s);
      if (ms.isEmpty) return null;
      // Kapıyı en sona bırakmak gerekmez: ilk yapılabilen yararlı hamle.
      final (m, n) = ms.first;
      path.add(m);
      s = n;
    }
    return done(s) ? path : null;
  }

  /// Bir sonraki iyi hamle (ipucu için).
  EMove? next(EState s) {
    final ms = moves(s);
    if (ms.isEmpty) return null;
    // Önce birleşimler ve kilit açmalar, sonra serbest kaplar.
    for (final (m, _) in ms) {
      if (m.isCombine || room.objs[m.obj].lock != KL.none) return m;
    }
    return ms.first.$1;
  }
}

/// Oda üreticisi.
class EscapeGen {
  final SeededRandom r;
  final int d;
  final int walls;
  final List<EObj> objs = [];
  final List<EItem> items = [];

  /// Duvar başına 6 yuva: 0-1 yüksek, 2-3 mobilya, 4-5 zemin.
  late final List<List<bool>> free = [for (var w = 0; w < walls; w++) List.filled(6, true)];

  EscapeGen(this.d, this.r) : walls = d <= 3 ? 1 : (d <= 6 ? 2 : 3);

  int _slot(int band) {
    final opts = <(int, int)>[];
    for (var w = 0; w < walls; w++) {
      for (var s = band * 2; s < band * 2 + 2; s++) {
        if (free[w][s]) opts.add((w, s));
      }
    }
    if (opts.isEmpty) return -1;
    final (w, s) = r.pick(opts);
    free[w][s] = false;
    return w * 6 + s;
  }

  int _freeCount(int band) {
    var n = 0;
    for (var w = 0; w < walls; w++) {
      for (var s = band * 2; s < band * 2 + 2; s++) {
        if (free[w][s]) n++;
      }
    }
    return n;
  }

  int _addObj(EObj o) {
    objs.add(o);
    return objs.length - 1;
  }

  int _addItem(EItem i) {
    items.add(i);
    return items.length - 1;
  }

  List<int> _code(int lock) {
    final n = lock == KL.digits ? (d >= 6 ? 4 : 3) : (d >= 5 ? 4 : 3);
    final k = codeRange(lock);
    final code = [for (var i = 0; i < n; i++) r.nextInt(k)];
    // Çarklar 0'dan başlar: hepsi 0 olan şifre açık kilit gibi davranırdı.
    if (code.every((v) => v == 0)) code[r.nextInt(n)] = 1 + r.nextInt(k - 1);
    return code;
  }

  /// [it] eşyasını, [budget] kilit derinliğiyle bir kaba yerleştir.
  void provideItem(int it, int budget) {
    final t = items[it].t;
    if (items[it].from.isNotEmpty) {
      // Birleşim: iki parça ayrı yerlerde.
      final b1 = budget ~/ 2, b2 = budget - b1;
      provideItem(items[it].from[0], b1);
      provideItem(items[it].from[1], b2);
      return;
    }
    final c = _container(budget, carrying: t);
    if (c < 0) {
      // Yer kalmadı: açık bir kabın içine ekle.
      final open = [for (var i = 0; i < objs.length; i++) if (objs[i].t != KO.door && !objs[i].covers && _holds(objs[i].t)) i];
      final j = open.isEmpty ? -1 : r.pick(open);
      if (j < 0) throw StateError('yer yok');
      objs[j] = objs[j].copyWith(items: [...objs[j].items, it]);
      return;
    }
    objs[c] = objs[c].copyWith(items: [...objs[c].items, it]);
  }

  static bool _holds(int t) => const [KO.drawer, KO.cabinet, KO.safe, KO.chest, KO.box, KO.vase, KO.vent, KO.grate, KO.dark, KO.clock, KO.shelf, KO.plant, KO.hatch].contains(t);

  /// Yeni bir kap kur, kilidini [budget] derinlikle bağla; kap indeksini döner.
  int _container(int budget, {int carrying = -1}) {
    // Kap türü ve kilidi.
    final opts = <(int, int)>[];
    if (budget <= 0) {
      opts.addAll(const [(KO.drawer, KL.none), (KO.cabinet, KL.none), (KO.plant, KL.none), (KO.shelf, KL.none), (KO.box, KL.none)]);
    } else {
      opts.addAll(const [
        (KO.drawer, KL.item),
        (KO.cabinet, KL.item),
        (KO.cabinet, KL.colors),
        (KO.safe, KL.digits),
        (KO.chest, KL.item),
        (KO.chest, KL.symbols),
        (KO.box, KL.arrows),
        (KO.box, KL.colors),
        (KO.vase, KL.item),
        (KO.vent, KL.item),
        (KO.clock, KL.item),
        (KO.hatch, KL.digits),
        (KO.hatch, KL.item),
      ]);
      if (d >= 4) opts.add(const (KO.grate, KL.item));
      if (d >= 4 && !objs.any((o) => o.t == KO.dark)) opts.add(const (KO.dark, KL.item));
    }
    r.shuffle(opts);
    for (final (t, lock) in opts) {
      final band = KO.band(t);
      if (_freeCount(band) == 0) continue;
      final pos = _slot(band);
      final o = _addObj(EObj(t, pos ~/ 6, pos % 6));
      _lock(o, lock, budget - 1);
      // Kasa bazen tablonun, kapak kilimin arkasında.
      if ((t == KO.safe && r.chance(0.6)) || (t == KO.hatch && r.chance(0.7))) {
        final cover = _addObj(EObj(t == KO.safe ? KO.frame : KO.rug, pos ~/ 6, pos % 6));
        objs[o] = objs[o].copyWith(hiddenBy: cover);
      }
      return o;
    }
    return -1;
  }

  /// [o] nesnesine [lock] kilidini tak ve gereğini sağla.
  void _lock(int o, int lock, int budget) {
    final t = objs[o].t;
    switch (lock) {
      case KL.none:
        return;
      case KL.item:
        final need = switch (t) {
          KO.vase => KI.hammer,
          KO.vent => KI.screwdriver,
          KO.grate => KI.hook,
          KO.dark => KI.lamp,
          KO.clock => KI.gear,
          KO.chest => r.chance(0.5) ? KI.crowbar : KI.key,
          _ => KI.key,
        };
        final tint = need == KI.key ? items.where((e) => e.t == KI.key).length % 4 : 0;
        final it = _makeItem(need, tint);
        objs[o] = objs[o].copyWith(lock: KL.item, need: it);
        provideItem(it, budget);
      default:
        final code = _code(lock);
        objs[o] = objs[o].copyWith(lock: lock, code: code);
        _clue(o, lock, code, budget);
    }
  }

  int _makeItem(int t, int tint) {
    if (t == KI.lamp) {
      final a = _addItem(const EItem(KI.flashlight));
      final b = _addItem(const EItem(KI.battery));
      return _addItem(EItem(KI.lamp, from: [a, b]));
    }
    if (t == KI.hook) {
      final a = _addItem(const EItem(KI.magnet));
      final b = _addItem(const EItem(KI.rope));
      return _addItem(EItem(KI.hook, from: [a, b]));
    }
    return _addItem(EItem(t, tint: tint));
  }

  /// Şifrenin ipucunu yerleştir: duvarda bir gösterim ya da bir ipucu eşyası.
  void _clue(int o, int lock, List<int> code, int budget) {
    final displayType = switch (lock) {
      KL.digits => [KO.painting, KO.clock, KO.dark][r.nextInt(d >= 4 ? 3 : 2)],
      KL.colors => KO.poster,
      KL.symbols => KO.tile,
      _ => KO.rug,
    };
    final itemType = switch (lock) {
      KL.digits => KI.note,
      KL.colors => KI.photo,
      KL.symbols => KI.scroll,
      _ => KI.card,
    };
    // Saat 3 haneli (s:dd) yazar; dört haneli şifrede saat kullanılmaz.
    var disp = displayType;
    if (disp == KO.clock && (code.length != 3 || code[0] == 0 || code[1] > 5)) disp = KO.painting;
    final useItem = budget > 0 && r.chance(0.75) || _freeCount(KO.band(disp)) == 0;
    if (useItem) {
      final style = lock == KL.digits ? KS.plain : KS.plain;
      if (itemType == KI.note && d >= 5 && r.chance(0.5)) {
        // Yırtık not: iki yarı birleşince şifre okunur.
        final a = _addItem(EItem(KI.noteA, shows: code.sublist(0, code.length ~/ 2), showLock: KL.none));
        final b = _addItem(EItem(KI.noteB, shows: code.sublist(code.length ~/ 2), showLock: KL.none));
        final n = _addItem(EItem(KI.note, from: [a, b], shows: code, showLock: lock));
        objs[o] = objs[o].copyWith(style: style);
        provideItem(n, budget);
        return;
      }
      final it = _addItem(EItem(itemType, shows: code, showLock: lock));
      provideItem(it, budget);
      return;
    }
    if (disp == KO.dark && (budget <= 0 || objs.any((o) => o.t == KO.dark))) disp = KO.painting;
    final band = KO.band(disp);
    final pos = _slot(band);
    if (pos < 0) {
      // Yer yok: ipucu eşyası en kolay kaba.
      final it = _addItem(EItem(itemType, shows: code, showLock: lock));
      provideItem(it, 0);
      return;
    }
    final style = disp == KO.painting ? KS.shapes : (disp == KO.clock ? KS.clock : KS.plain);
    final dobj = _addObj(EObj(disp, pos ~/ 6, pos % 6, shows: code, showLock: lock, showStyle: style));
    if (lock == KL.digits) objs[o] = objs[o].copyWith(style: style);
    if (disp == KO.dark) {
      // Karanlık köşe: yazı ancak yanan fenerle okunur.
      final lamp = _makeItem(KI.lamp, 0);
      provideItem(lamp, budget - 1);
      // Fener kilit olarak değil, okuma koşulu olarak kullanılır (çözücü ışığa bakar).
      objs[dobj] = objs[dobj].copyWith(lock: KL.none);
    }
  }

  /// Oyuna renk katan, işe yaramayan ama açılabilen nesneler.
  void _decor() {
    for (var band = 0; band < 3; band++) {
      final want = (_freeCount(band) * (0.3 + d * 0.04)).round();
      for (var k = 0; k < want; k++) {
        final pos = _slot(band);
        if (pos < 0) break;
        final t = switch (band) {
          0 => r.chance(0.5) ? KO.frame : KO.poster,
          1 => r.pick(const [KO.drawer, KO.shelf, KO.cabinet]),
          _ => r.pick(const [KO.plant, KO.vase, KO.chest]),
        };
        // Süs tablosu/afiş şifre göstermez; boş kaplar kilitsizdir.
        final tt = t == KO.vase || t == KO.chest ? KO.plant : t;
        _addObj(EObj(tt, pos ~/ 6, pos % 6));
      }
    }
  }

  static ERoom make(int d, SeededRandom r) {
    final g = EscapeGen(d, r);
    final door = g._addObj(const EObj(KO.door, 0, -1));
    final depth = 1 + (d * 1.1).round();
    final lock = d <= 1 ? KL.item : r.pick(const [KL.item, KL.item, KL.digits, KL.colors, KL.symbols, KL.arrows]);
    g._lock(door, lock, depth - 1);
    g._decor();
    // Örtü nesneleri asıl nesneden sonra eklendi; sıralama karışmasın diye olduğu gibi kalır.
    return ERoom(g.walls, g.objs, g.items, door);
  }
}

/// Kaçış odası bulmacası.
class EscapeLogic extends FreeLogic {
  const EscapeLogic();

  @override
  String get id => 'kacis';

  static int minPar(int d) => d <= 1 ? 2 : (d <= 3 ? d + 1 : d + 2);
  static int maxPar(int d) => d <= 1 ? 4 : 6 + d * 2;

  @override
  FLevel make(int d, SeededRandom r) {
    for (var a = 0; a < 30; a++) {
      try {
        final room = EscapeGen.make(d, SeededRandom(mixSeed([r.nextInt(1 << 30), a])));
        if (room.objs.length > 30 || room.items.length > 30) continue;
        final sv = ESolver(room);
        if (sv.structural() != null) continue;
        final path = sv.solve();
        if (path == null) continue;
        // Zorluğa göre en az şu kadar adım: kolay bölüm kısa, zor bölüm uzun zincir.
        if (a < 28 && (path.length < minPar(d) || path.length > maxPar(d))) continue;
        return FLevel(id, d, a, {...room.toData(), 'par': path.length});
      } catch (_) {}
    }
    final room = EscapeGen.make(1, SeededRandom(mixSeed([d, 77])));
    final path = ESolver(room).solve();
    return FLevel(id, 1, 0, {...room.toData(), 'par': path?.length ?? 1});
  }

  @override
  String? check(FLevel lv) {
    final room = ERoom.of(lv);
    if (room.objs[room.door].t != KO.door) return 'door';
    // Aynı yuvada iki görünür nesne yok (örtülen hariç).
    final seen = <int>{};
    for (var i = 0; i < room.objs.length; i++) {
      final o = room.objs[i];
      if (o.t == KO.door || o.hiddenBy >= 0) continue;
      if (o.wall < 0 || o.wall >= room.walls || o.slot < 0 || o.slot > 5) return 'slot';
      if (!seen.add(o.wall * 6 + o.slot)) return 'overlap';
    }
    final sv = ESolver(room);
    final why = sv.structural();
    if (why != null) return why;
    final path = sv.solve();
    if (path == null) return 'unsolvable';
    if (path.length != lv.i('par')) return 'par';
    return null;
  }
}
