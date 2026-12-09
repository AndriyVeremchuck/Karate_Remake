import 'dart:convert';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flame/events.dart';
import 'package:flame/game.dart';
import 'package:flame_audio/flame_audio.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'combat.dart';

/// Мобільний пристрій із сенсорним екраном: сенсорні кнопки малюються лише тут.
bool get isTouchDevice =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  if (isTouchDevice) {
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  }
  final game = KarateGame();
  runApp(Directionality(
    textDirection: TextDirection.ltr,
    child: GameWidget<KarateGame>(
      game: game,
      overlayBuilderMap: {
        'touch': (ctx, g) => TouchOverlay(g),
        'sys': (ctx, g) => SystemOverlay(g),
      },
      initialActiveOverlays: isTouchDevice ? const ['touch'] : const ['sys'],
    ),
  ));
}

/// Налагодження колізій: залитий круг у точці колізії і пауза 2 с при кожній колізії (вимкнено).
const collisionDebug = false;

class KarateGame extends FlameGame with KeyboardEvents {
  bool debugHud = false; // F3 вмикає дебаг-панель
  /// Базові рівні: 1) червоний агресивний, 2) синій хитрий, 3) двоє суперників
  /// (сильніший головний + фланкер). Рівні не закінчуються: базові три повторюються,
  /// а кожні 3 рівні (4–6, 7–9, …) складність зростає на 20 %.
  static const levels = <List<EnemySpec>>[
    [EnemySpec(Style.aggressive, 'r', diff: 1.30)],
    [EnemySpec(Style.trickster, 'b', diff: 1.65)],
    [EnemySpec(Style.kicker, 'r', diff: 1.85), EnemySpec(Style.trickster, 'b', diff: 1.68)],
  ];

  /// Суперники для рівня [lv]: базовий рівень повторюється, множник складності
  /// +20 % за кожні пройдені 3 рівні (4-й рівень ×1,2; 7-й ×1,4; далі так само).
  static List<EnemySpec> specsFor(int lv) {
    final base = levels[lv % levels.length];
    final mult = 1.0 + 0.2 * (lv ~/ levels.length);
    return [for (final s in base) EnemySpec(s.style, s.skin, diff: s.diff * mult)];
  }
  int level = 0;

  Bout bout = Bout(enemySpecs: levels[0], readyTime: 0.4, collisionPause: collisionDebug ? 2.0 : 0);
  final keys = <LogicalKeyboardKey>{};
  bool isPaused = false;
  String? loadError;

  /// Логічна ігрова площина: висота завжди 720 одиниць, тож бійці мають однаковий
  /// розмір відносно екрана на будь-якому моніторі (а не 9% висоти на 4K).
  static const logicalH = 720.0;
  /// Максимальна ширина арени: на ultrawide бійці не розганяються на 2000 px.
  static const maxArenaW = 1024.0;

  /// Екранних пікселів на одну логічну одиницю.
  double get viewScale => size.y / logicalH;
  /// Логічна ширина екрана (зростає на широких моніторах).
  double get logicalW => size.x / viewScale;
  /// Ширина арени: обмежена, щоб дистанція бою лишалась однаковою.
  double get arenaW => min(logicalW, maxArenaW);
  /// Зсув арени по горизонталі (центрування).
  double get arenaLeft => (logicalW - arenaW) / 2;

  double get floorY => logicalH * (isTouchDevice ? 0.70 : 0.78); // ноги на смузі підлоги фону

  // ---------- DCE v1.0: ідеальний блок, потужний прийом ----------
  /// Скільки ще триває кінематографічне уповільнення (секунди реального часу).
  double slowmo = 0;
  /// Тост-повідомлення («БОНУСНИЙ УДАР ×2») і скільки його тримати.
  String toast = '';
  double toastTimer = 0;
  /// Фаза для пульсації сяйва потужного прийому.
  double _dcePhase = 0;

  /// Великий напис «РАУНД N» на початку раунду (1 с).
  String roundBanner = '';
  double roundBannerTimer = 0;
  /// Скільки ще тримаємо результат матчу (2:1 / 3:1) перед наступним рівнем.
  double matchResultTimer = 0;
  /// Рівень, на який перейдемо після показу результату.
  int nextLevel = 0;

  /// Рефері піднято на 10% висоти сцени (на всіх рівнях), щоб не ховався за бійцями.
  double get refLift => logicalH * 0.10;

  /// Ідеальний блок → кіноуповільнення та шанс потужного прийому.
  /// Арбітр із щитом не показуємо — лишається сама механіка бонусу.
  void _bonusFx() {
    slowmo = max(slowmo, 0.5);
  }
  final bgs = <ui.Image?>[null, null, null]; // фони трьох рівнів (assets/phon1..3.webp)
  static const scale = 2.575; // +3%

  final images_ = <String, ui.Image>{};
  final meta = <int, Map<String, dynamic>>{};
  final anims = <String, List<int>>{};


  @override
  Color backgroundColor() => const Color(0xFF000000);

  /// Вимкнути звук (для тестів і headless-перевірок: аудіо-пули не піднімаються без плагіна).
  bool disableAudio = false;

  /// Автодемо (збірка з --dart-define=KARATE_DEMO=true): гравець блокує сам і кидає удари.
  /// Потрібне для перевірки ідеального блоку й DCE без клавіатури (Wayland не приймає XTest).
  static const demoAuto = bool.fromEnvironment('KARATE_DEMO');
  double demoTimer = 0.8;

  /// Чи тримає гравець блок (у демо-режимі — завжди).
  bool _blockHeld(double dt) {
    if (!demoAuto) return keys.contains(LogicalKeyboardKey.space);
    demoTimer -= dt;
    if (demoTimer <= 0 && !bout.p.busy) {
      demoTimer = 1.1;
      act(Act.punch);
    }
    return true;
  }

  @override
  Future<void> onLoad() async {
    try {
      final j = jsonDecode(await rootBundle.loadString('assets/sprites/atlas.json')) as Map<String, dynamic>;
      for (final f in j['frames'] as List) {
        meta[f['i'] as int] = f as Map<String, dynamic>;
      }
      for (final e in (j['animations'] as Map<String, dynamic>).entries) {
        anims[e.key] = List<int>.from(e.value as List);
      }
      for (var i = 0; i < bgs.length; i++) {
        final bgData = await rootBundle.load('assets/phon${i + 1}.webp');
        bgs[i] = (await (await ui.instantiateImageCodec(bgData.buffer.asUint8List())).getNextFrame()).image;
      }
      if (!disableAudio) await _initAudio();
      Future<void> load(String name) async {
        final data = await rootBundle.load('assets/sprites/$name.png');
        final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
        images_[name] = (await codec.getNextFrame()).image;
      }

      final ids = {for (final e in anims.entries) if (!e.key.startsWith('enemy') && !e.key.startsWith('bonus')) ...e.value};
      final names = <String>{
        for (final i in ids) ...['s', 'r', 'b'].map((p) => '$p${i.toString().padLeft(3, '0')}'),
        for (final i in [63, 69, 70, 71, 72, 73, 74, 75, 76, 77]) 's${i.toString().padLeft(3, '0')}',
      };
      await Future.wait(names.map(load)); // паралельно: швидший старт
    } catch (e, st) {
      loadError = '$e';
      debugPrint('Помилка завантаження: $e\n$st');
    }
  }

  // ---------- керування ----------
  void startFight() {
    bout = Bout(enemySpecs: specsFor(level), width: arenaW, readyTime: 0.4, collisionPause: collisionDebug ? 2.0 : 0);
    isPaused = false;
  }



  void act(Act a, {int? dir, bool air = false, bool dash = false}) {
    if (isPaused) return;
    bout.playerAct(a, dir: dir, air: air, dash: dash);
  }

  @override
  KeyEventResult onKeyEvent(KeyEvent event, Set<LogicalKeyboardKey> keysPressed) {
    keys
      ..clear()
      ..addAll(keysPressed)
      ..addAll(touchKeys);
    if (event is KeyDownEvent) keyDown(event.logicalKey);
    return _gameKeys.contains(event.logicalKey) ? KeyEventResult.handled : KeyEventResult.ignored;
  }

  static final _moveKeys = {
    LogicalKeyboardKey.keyW,
    LogicalKeyboardKey.keyA,
    LogicalKeyboardKey.keyD,
    LogicalKeyboardKey.arrowUp,
    LogicalKeyboardKey.arrowLeft,
    LogicalKeyboardKey.arrowRight,
  };

  /// Клавіші, які обробляє гра (решту не перехоплюємо).
  static final _gameKeys = {
    ..._moveKeys,
    LogicalKeyboardKey.keyS,
    LogicalKeyboardKey.arrowDown,
    LogicalKeyboardKey.space,
    LogicalKeyboardKey.keyY,
    LogicalKeyboardKey.keyU,
    LogicalKeyboardKey.keyI,
    LogicalKeyboardKey.keyO,
    LogicalKeyboardKey.keyP,
    LogicalKeyboardKey.keyH,
    LogicalKeyboardKey.keyJ,
    LogicalKeyboardKey.keyK,
    LogicalKeyboardKey.keyQ,
    LogicalKeyboardKey.keyE,
    LogicalKeyboardKey.keyV,
    LogicalKeyboardKey.keyT,
    LogicalKeyboardKey.keyR,
    LogicalKeyboardKey.enter,
    LogicalKeyboardKey.escape,
    LogicalKeyboardKey.f3,
  };

  /// Віртуально утримувані кнопки (сенсорні).
  final touchKeys = <LogicalKeyboardKey>{};
  final activePointers = <int>{}; // активні дотики (захист від «залиплих» кнопок)

  void touchHold(LogicalKeyboardKey k, bool on) {
    if (on) {
      touchKeys.add(k);
      keys.add(k);
      keyDown(k);
    } else {
      touchKeys.remove(k);
      keys.remove(k);
    }
  }

  /// Обробка натискання клавіші (клавіатура і сенсорні кнопки).
  /// Розклад: A/D — рух, W — прижок, S — сидіти, Space — блок, Q/E — фляг,
  /// Y/U/I/O/P — удари ногами, H/J/K/L — удари руками.
  void keyDown(LogicalKeyboardKey k) {
    if (k == LogicalKeyboardKey.escape) {
      level = 0; // Esc повертає на 1-й рівень
      startFight(); // новий бій: усе скидаємо
      restartMusic(); // …і саундтрек знову з початку
    }
    if (k == LogicalKeyboardKey.f3) debugHud = !debugHud;
    if (k == LogicalKeyboardKey.enter) isPaused = !isPaused;
    if (k == LogicalKeyboardKey.keyR) bout.restartMatch();
    if (k == LogicalKeyboardKey.keyV) cycleVolume();
    if (k == LogicalKeyboardKey.keyT) toggleMusic();
    // прижок: під час стрибка будь-який удар виконується в повітря
    if (k == LogicalKeyboardKey.keyW || k == LogicalKeyboardKey.arrowUp) act(Act.jump);
    // фляг: Q — вліво, E — вправо
    if (k == LogicalKeyboardKey.keyQ) act(Act.roll, dir: -1);
    if (k == LogicalKeyboardKey.keyE) act(Act.roll, dir: 1);
    // удари ногами: Y — нога, U — низ, I — підсічка, O — політ, P — нога з розбігом
    if (k == LogicalKeyboardKey.keyY) act(Act.kick);
    if (k == LogicalKeyboardKey.keyU) act(Act.low);
    if (k == LogicalKeyboardKey.keyI) act(Act.sweep);
    if (k == LogicalKeyboardKey.keyO) act(Act.flykick);
    if (k == LogicalKeyboardKey.keyP) act(Act.kick, dash: true);
    // удари руками: H — удар рукою, J — апперкот, K — випад, L — удар з розбігом
    if (k == LogicalKeyboardKey.keyH) act(Act.punch);
    if (k == LogicalKeyboardKey.keyJ) act(Act.uppercut);
    if (k == LogicalKeyboardKey.keyK) act(Act.lunge);
  }

  /// Гучність: 100% → 50% → вимкнено (кнопка 🔊 на телефоні, клавіша M на десктопі).
  final volumeN = ValueNotifier<double>(1.0);
  static const volumeSteps = [1.0, 0.5, 0.0];
  double volumeMsg = 0; // скільки ще показувати напис про гучність

  void cycleVolume() {
    final i = volumeSteps.indexOf(volumeN.value);
    volumeN.value = volumeSteps[(i + 1) % volumeSteps.length];
    volumeMsg = 1.2;
    _applyVolume();
  }

  /// Гучність музики — та сама, що й у звуків (клавіша V).
  void _applyVolume() {
    if (disableAudio) return;
    try {
      FlameAudio.bgm.audioPlayer.setVolume(volumeN.value);
    } catch (e) {
      debugPrint('Помилка гучності: $e');
    }
  }

  // ---------- фонова музика ----------
  /// Файл фону: assets/audio/music.mp3.
  static const musicAsset = 'music.mp3';
  /// Чи ввімкнена музика (кнопка з малюнком на екрані, клавіша T на десктопі).
  final musicOn = ValueNotifier<bool>(true);
  bool _musicStarted = false;

  /// Запустити фонову музику.
  Future<void> _startMusic() async {
    if (disableAudio) return;
    try {
      await FlameAudio.bgm.initialize();
      await FlameAudio.bgm.play(musicAsset, volume: volumeN.value);
      _musicStarted = true;
    } catch (e) {
      audioError = 'music: $e';
      debugPrint('Помилка музики: $e');
    }
  }

  /// Перезапустити фонову музику з початку (Esc — новий бій).
  Future<void> restartMusic() async {
    if (disableAudio || !musicOn.value) return;
    try {
      await FlameAudio.bgm.stop();
      debugPrint('Новий бій: саундтрек з початку');
      await _startMusic();
    } catch (e) {
      debugPrint('Помилка музики: $e');
    }
  }

  /// Вкл/викл музику: кнопка з малюнком або клавіша T.
  void toggleMusic() {
    final on = !musicOn.value;
    musicOn.value = on;
    toast = on ? 'МУЗИКА УВІМКНЕНА' : 'МУЗИКА ВИМКНЕНА';
    toastTimer = 1.2;
    if (disableAudio) return;
    try {
      if (on) {
        if (_musicStarted) {
          FlameAudio.bgm.resume();
        } else {
          _startMusic();
        }
      } else if (_musicStarted) {
        FlameAudio.bgm.pause();
      }
    } catch (e) {
      debugPrint('Помилка музики: $e');
    }
  }

  String? audioError; // остання помилка звуку (видно в дебаг-панелі F3)
  final pools = <String, AudioPool>{};

  /// Випадкові треки при нокдауні (з ~/Downloads): випадає один із семи.
  static const knockoutTracks = [
    'knock_karate.mp3',
    'knock_output_3_2.mp3',
    'knock_output_cut_2.mp3',
    'knock_output_cut.mp3',
    'knock_output_final_2.mp3',
    'knock_output_final.mp3',
    'knock_sorry.mp3',
  ];
  final _rng = Random();

  /// Трек при нокдауні: 1 з 3 (інакше — без додаткового звуку).
  String? maybeKnockoutTrack() {
    if (_rng.nextInt(3) != 0) return null;
    return knockoutTracks[_rng.nextInt(knockoutTracks.length)];
  }

  /// Фіксований пул плеєрів на кожен звук: без витоку ресурсів при тривалій грі.
  Future<void> _initAudio() async {
    for (final n in const ['swing', 'hit_half', 'hit_full', 'block', 'knockdown', 'round', 'roll', 'fly', 'dizzy', 'getup', 'tick', 'gong', 'win', 'lose', 'fight', 'stop', 'victory', 'bonus']) {
      try {
        pools[n] = await FlameAudio.createPool('$n.wav', minPlayers: 1, maxPlayers: 2);
      } catch (e) {
        audioError = '$n: $e';
        debugPrint('Помилка звуку $audioError');
      }
    }
    // випадкові треки при нокдауні
    for (final n in knockoutTracks) {
      try {
        pools[n] = await FlameAudio.createPool(n, minPlayers: 1, maxPlayers: 1);
      } catch (e) {
        audioError = '$n: $e';
        debugPrint('Помилка звуку $audioError');
      }
    }
    await _startMusic(); // фонова музика
  }

  void _sound(String n) {
    final pool = pools[n];
    final v = volumeN.value;
    if (pool == null || v <= 0) return;
    pool.start(volume: v).then((_) {}, onError: (Object e) {
      audioError = '$n: $e';
      debugPrint('Помилка звуку $audioError');
    });
  }

  @override
  void onRemove() {
    // звільняємо ресурси: аудіо-пули, зображення, кеш тексту
    for (final pool in pools.values) {
      pool.dispose();
    }
    pools.clear();
    for (final img in images_.values) {
      img.dispose();
    }
    images_.clear();
    for (final b in bgs) {
      b?.dispose();
    }
    for (final t in _tpCache.values) {
      t.dispose();
    }
    _tpCache.clear();
    super.onRemove();
  }

  // ---------- оновлення ----------
  bool _placed = false;

  @override
  void update(double dt) {
    super.update(dt);
    if (!_placed && size.x > 0) {
      _placed = true; // точки появи рахуються від ширини арени
      bout.width = arenaW;
      bout.respawn();
    }
    if (touchKeys.isNotEmpty && activePointers.isEmpty) {
      // жодного пальця на екрані, а кнопка «затиснута» — скидаємо
      keys.removeAll(touchKeys);
      touchKeys.clear();
    }
    if (volumeMsg > 0) volumeMsg -= dt;
    if (slowmo > 0) slowmo -= dt;
    if (roundBannerTimer > 0) roundBannerTimer -= dt;
    if (toastTimer > 0) toastTimer -= dt;
    _dcePhase += dt;
    if (isPaused) return;
    bout.width = arenaW;
    final dir = ((keys.contains(LogicalKeyboardKey.keyD) || keys.contains(LogicalKeyboardKey.arrowRight)) ? 1.0 : 0.0) -
        ((keys.contains(LogicalKeyboardKey.keyA) || keys.contains(LogicalKeyboardKey.arrowLeft)) ? 1.0 : 0.0);
    // DCE v1.0: кінематографічне уповільнення — час симуляції сповільнюється вдвічі
    final double step = slowmo > 0 ? dt.clamp(0, 0.05) * 0.25 : dt.clamp(0, 0.05);
    // «сидіти» (S): присідає — високі удари в голову проходять над ним
    final crouch = keys.contains(LogicalKeyboardKey.keyS) || keys.contains(LogicalKeyboardKey.arrowDown);
    bout.update(step, moveDir: dir, block: _blockHeld(dt), crouch: crouch);
    for (final ev in bout.events) {
      final n = switch (ev) {
        Ev.swing => 'swing',
        Ev.hitHalf => 'hit_half',
        Ev.hitFull => 'hit_full',
        Ev.blocked => 'block',
        Ev.bonus => 'bonus',
        Ev.dce => 'bonus',
        Ev.dceHit => 'hit_full',
        Ev.knockdown => 'knockdown',
        Ev.roundEnd => 'round',
        Ev.matchEnd => null,
        Ev.roll => 'roll',
        Ev.fly => 'fly',
        Ev.dizzy => 'dizzy',
        Ev.getup => 'getup',
        Ev.tick => 'tick',
        Ev.win => 'win',
        Ev.lose => 'lose',
        Ev.roundStart => 'gong',
        Ev.fight => 'fight',
        Ev.stop => 'stop',
        Ev.victory => 'victory',
      };
      if (n != null) _sound(n);
      if (ev == Ev.bonus) {
        if (demoAuto) debugPrint('DCE: ідеальний блок — бонус');
        _bonusFx();
      }
      if (ev == Ev.knockdown) {
        // нокдаун: з ймовірністю 1 до 3 вмикається випадковий трек (один із семи)
        final t = maybeKnockoutTrack();
        if (t != null) {
          debugPrint('НОКДАУН-трек: $t');
          _sound(t);
        }
      }
      if (ev == Ev.roundStart) {
        roundBanner = 'РАУНД ${bout.roundsPlayed + 1}';
        roundBannerTimer = 1.0;
      }
      if (ev == Ev.dce) {
        toast = 'БОНУСНИЙ УДАР ×2';
        toastTimer = 2.4;
      }
      if (ev == Ev.dceHit) {
        toast = 'ПОТУЖНИЙ УДАР!';
        toastTimer = 1.2;
      }
    }
    bout.events.clear();
    if (bout.matchOver && bout.pause <= 0 && matchResultTimer <= 0) {
      // результат матчу показуємо 2,8 с: перемога — наступний рівень, поразка — рівень менше
      nextLevel = bout.playerWonMatch
          ? level + 1 // рівні не закінчуються: далі складність зростає блоками по 20 %
          : (bout.p.rounds < bout.e.rounds ? max(0, level - 1) : level);
      matchResultTimer = 2.8;
    }
    if (matchResultTimer > 0) {
      matchResultTimer -= dt;
      if (matchResultTimer <= 0) {
        level = nextLevel;
        startFight(); // новий матч: знову три раунди, починаючи з «РАУНД 1»
      }
    }
  }

  // ---------- малювання ----------
  /// Бали для підсумку: 3, 2.5, 0.25 (без хвостів .0).
  static String _fmtPts(double v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    final s = v.toStringAsFixed(2);
    return s.endsWith('0') ? s.substring(0, s.length - 1) : s;
  }

  /// Кадр для бійця за поточною дією.
  int frameFor(Fighter f) {
    List<int> a(String n) => anims[n] ?? const [0];
    List<int> list;
    double t;
    switch (f.act) {
      case Act.idle:
        if (f.crouching) return a('low').first; // присідає (сидіти)
        if (f.moving) {
          // ходьба: кадр залежить від пройденої відстані, назад — у зворотному порядку
          list = a('walk');
          final i = f.walkPhase.floor() * f.walkDir;
          return list[i % list.length];
        }
        return a('idle').first; // стоїть нерухомо
      case Act.fall:
        list = a(f.fallVariant == 0 ? 'fall' : 'fall${f.fallVariant + 1}');
        // падіння ~0.5 с, далі лежить на останньому кадрі
        return list[min(list.length - 1, (f.elapsed / 0.5 * (list.length - 1)).floor())];
      case Act.dazed:
        list = a('dazed');
        return list[min(list.length - 1, (f.elapsed / 0.4 * list.length).floor())];
      case Act.getup:
        list = a('getup');
        return list[min(list.length - 1, (f.elapsed / getupDur * list.length).floor())];
      case Act.hit:
        return a('hit').first;
      case Act.block:
        return a('block').first;
      case Act.bow:
        return a('bow').first; // поклін (кадр 27)
      case Act.jump:
        return a('idle').first; // прижок: та сама стойка, спрайт лише піднімається-опускається
      case Act.roll:
        list = a('roll');
        final ri = min(list.length - 1, (f.elapsed / rollDur * list.length).floor());
        // фляг від противника (проти напряму погляду) — кадри у зворотному порядку
        return list[f.rollDir != f.facing ? list.length - 1 - ri : ri];
      default:
        final m = moves[f.act]!;
        list = a(f.act.name);
        if (list.isEmpty) return 0;
        t = (f.elapsed / m.dur).clamp(0.0, 0.999);
        return list[(t * list.length).floor()];
    }
  }

  void drawFighter(Canvas c, Fighter f, String prefix) {
    final fr = frameFor(f);
    final s = fr.toString().padLeft(3, '0');
    // у спокої суперника показуємо оригінальні 76/77
    ui.Image? img;
    int meta0 = fr;
    if (f.act == Act.idle && !f.moving && prefix != 's') {
      final id = prefix == 'r' ? '076' : '077';
      img = images_['s$id'];
      meta0 = prefix == 'r' ? 76 : 77;
    }
    img ??= images_['$prefix$s'];
    if (img == null) {
      if (_missing.add('$prefix$s')) debugPrint('Немає спрайта $prefix$s');
      return;
    }
    final m = meta[meta0];
    var fx = (m?['anchor_x'] as num?)?.toDouble() ?? (m?['foot_x'] as num?)?.toDouble() ?? img.width / 2;
    if (f.act == Act.roll) fx = img.width / 2; // у перевернутих кадрах центр по ширині
    final fy = ((m?['foot_y'] as num?)?.toDouble() ?? img.height - 1) + 1;
    c.save();
    // позиції бійців — у координатах арени; додаємо її зсув до центрування
    c.translate(arenaLeft + f.x + f.laneDx, floorY + f.laneDy - f.lift);
    c.scale(f.facing.toDouble(), 1);
    c.drawImageRect(
      img,
      Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble()),
      Rect.fromLTWH(-fx * scale, -fy * scale, img.width * scale, img.height * scale),
      _spritePaint,
    );
    c.restore();
    // зірки літають лише в нокдауні «сидить приголомшений», біля голови
    if (f.act == Act.dazed) _stars(c, f, m, fx);
  }

  void _stars(Canvas c, Fighter f, Map<String, dynamic>? m, double fx) {
    final hx = (m?['head_x'] as num?)?.toDouble() ?? fx;
    final hy = (m?['head_y'] as num?)?.toDouble() ?? 0;
    final fy = ((m?['foot_y'] as num?)?.toDouble() ?? 40) + 1;
    final cx0 = arenaLeft + f.x + f.laneDx + f.facing * (hx - fx) * scale;
    final cy = floorY + f.laneDy - f.lift - (fy - hy) * scale - 8;
    for (var i = 0; i < 3; i++) {
      final ang = f.elapsed * 5 + i * 2 * pi / 3;
      final cx = cx0 + cos(ang) * 29; // коло на 15% менше
      final y = cy + sin(ang) * 7.7;
      final r = sin(ang) > 0 ? 8.1 : 6.3; // зірки на 10% менші
      final path = _starPath..reset();
      for (var k = 0; k < 10; k++) {
        final rad = k.isEven ? r : r * 0.45;
        final a = -pi / 2 + k * pi / 5;
        final px = cx + cos(a) * rad, py = y + sin(a) * rad;
        k == 0 ? path.moveTo(px, py) : path.lineTo(px, py);
      }
      path.close();
      c.drawPath(path, _starFill);
      c.drawPath(path, _starStroke);
    }
  }

  final _missing = <String>{};
  final _spritePaint = Paint()..filterQuality = FilterQuality.none;
  final _bgPaint = Paint()..filterQuality = FilterQuality.medium;
  final _ballOff = Paint()..color = const Color(0xFF555555);
  final _ballOn = Paint()..color = const Color(0xFFFFEB3B);
  /// Кружки раундів комп'ютера — праворуч від таймера.
  final _ballComp = Paint()..color = const Color(0xFFFF7043);
  final _ballRing = Paint()
    ..color = const Color(0xFFFFFFFF)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 3;
  final _starFill = Paint()..color = const Color(0xFFFFEB3B);
  final _starStroke = Paint()
    ..color = const Color(0xFFFF8F00)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 1.5;
  final _starPath = Path();

  final _tpCache = <String, TextPainter>{};

  TextPainter _makeTp(String s, double sz, Color color) => TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: sz, fontWeight: FontWeight.bold)),
      textDirection: TextDirection.ltr)
    ..layout();

  /// [cache] = false для рядків, що змінюються щокадру (дебаг): без накопичення в кеші.
  void text(Canvas c, String s, Offset o, double sz, {Color color = const Color(0xFFFFFFFF), bool cache = true}) {
    if (!cache) {
      final tp = _makeTp(s, sz, color);
      tp.paint(c, o - Offset(tp.width / 2, 0));
      tp.dispose();
      return;
    }
    final key = '$sz|${color.toARGB32()}|$s';
    var tp = _tpCache[key];
    if (tp == null) {
      if (_tpCache.length >= 200) {
        for (final t in _tpCache.values) {
          t.dispose(); // звільняємо нативні ресурси перед очищенням
        }
        _tpCache.clear();
      }
      tp = _tpCache[key] = _makeTp(s, sz, color);
    }
    tp.paint(c, o - Offset(tp.width / 2, 0));
  }

  /// Де починається земля на кожному фоні (частка висоти картинки).
  static const groundStart = [0.62, 0.58, 0.50];

  /// Фон рівня: піднятий на 10% висоти екрана, заповнює екран без розтягування (зайве обрізається),
  /// лінія початку землі вирівняна на однакову висоту для будь-якого екрана.
  void _drawBackground(Canvas c, ui.Image b, int lv) {
    final iw = b.width.toDouble(), ih = b.height.toDouble();
    final dst = Rect.fromLTWH(0, -logicalH * 0.10, logicalW, logicalH * 1.10);
    final srcH = min(ih, iw * dst.height / dst.width); // висота джерела при заповненні за шириною
    // земля має починатися на 55% висоти екрана
    final k = (0.55 * logicalH - dst.top) / dst.height;
    final srcTop = (ih * groundStart[lv] - k * srcH).clamp(0.0, ih - srcH);
    c.drawImageRect(b, Rect.fromLTWH(0, srcTop, iw, srcH), dst, _bgPaint);
  }

  @override
  void render(Canvas canvas) {
    final c = canvas;
    super.render(canvas);
    // увесь світ малюємо в логічних одиницях і масштабуємо на весь екран:
    // так бійці мають однаковий розмір на будь-якому моніторі
    c.save();
    c.scale(viewScale);
    final lv = level % bgs.length; // фони повторюються разом з базовими рівнями
    final b = bgs[lv];
    if (b != null) _drawBackground(c, b, lv);
    if (loadError != null) {
      text(c, 'Помилка: $loadError', Offset(logicalW / 2, 100), 16, color: const Color(0xFFFF6060));
      return;
    }
    _drawReferee(c);
    drawFighter(c, bout.p, 's');
    for (final en in bout.enemies) {
      drawFighter(c, en, en.skin);
    }
    _drawDceAura(c);
    _drawToast(c);
    if (collisionDebug && bout.hitFreeze > 0) _collisionDot(c);
    // на сенсорному екрані згори ліворуч — кнопка паузи, тому напис зсуваємо вправо
    text(c, 'РІВЕНЬ ${level + 1}', Offset(isTouchDevice ? 78 : 46, 3), 15, color: const Color(0xFFB0BEC5));
    text(c, 'РАУНД ${min(bout.roundsPlayed + 1, bout.roundsPerMatch)}/${bout.roundsPerMatch}', Offset(logicalW / 2, 0), 20);
    text(c, '${bout.roundTime.ceil().clamp(0, 99)}', Offset(logicalW / 2, 22), 32);
    _roundMarks(c); // кружки раундів: жовтий — виграний, порожній — програний
    // смуги життя: ліворуч — гравець (над ним), праворуч — комп'ютер.
    // Значення — скільки життя ЛИШИЛОСЬ: 3 мінус очки, якими тебе побили.
    // Праву смугу трохи відсуваємо вліво — там, у правому верхньому куті, кнопки звуку й музики.
    final btnGap = 46 / viewScale;
    _scoreBalls(c, Bout.pointsToWin - bout.ePoints, 30, 1, 'ТИ');
    _scoreBalls(c, Bout.pointsToWin - bout.p.points, logicalW - 30 - btnGap, -1, 'КОМП');
    if (roundBannerTimer > 0) {
      final fade = (roundBannerTimer / 0.3).clamp(0.0, 1.0);
      text(c, roundBanner, Offset(logicalW / 2, logicalH / 2 - 80), 64,
          color: Color.fromRGBO(255, 235, 59, (fade * 255).roundToDouble()), cache: false);
    }
    if (matchResultTimer > 0 && bout.matchOver) {
      final fade = (matchResultTimer / 0.4).clamp(0.0, 1.0);
      final col = Color.fromRGBO(255, 235, 59, (fade * 255).roundToDouble());
      // велике число — бали вирішального раунду (варіанти перемоги: 3:0, 3:1, 3:2)
      final dr = bout.decidingRound;
      final big = dr == null ? '${bout.p.rounds} : ${bout.e.rounds}' : '${_fmtPts(dr.$1)} : ${_fmtPts(dr.$2)}';
      text(c, bout.msg, Offset(logicalW / 2, logicalH / 2 - 150), 44, color: col, cache: false);
      text(c, 'ОЧКИ РАУНДУ', Offset(logicalW / 2, logicalH / 2 - 104), 16, color: col, cache: false);
      text(c, big, Offset(logicalW / 2, logicalH / 2 - 86), 60, color: col, cache: false);
      text(c, 'РАУНДИ ${bout.p.rounds} : ${bout.e.rounds}', Offset(logicalW / 2, logicalH / 2 - 18), 26, color: col, cache: false);
    }
    if (debugHud) _debug(c);
    if (volumeMsg > 0) {
      final v = volumeN.value;
      text(c, v <= 0 ? 'ЗВУК ВИМКНЕНО' : 'ЗВУК ${(v * 100).round()}%', Offset(logicalW / 2, 86), 22);
    }
    if (isPaused) text(c, 'ПАУЗА', Offset(logicalW / 2, logicalH / 2), 40);
    if (bout.msg.isNotEmpty && bout.pause > 0) text(c, bout.msg, Offset(logicalW / 2, logicalH / 2 - 60), 40);
  }

  /// Кружки раундів навколо таймера: ліворуч — виграні раунди гравця (жовті),
  /// праворуч — виграні раунди комп'ютера (заповнені); незайняті — лише контур.
  void _roundMarks(Canvas c) {
    const r = 10.0, gap = 26.0, y = 30.0;
    const barEdge = 198.0; // внутрішній край смуг життя
    final n = bout.roundsPerMatch;
    final mid = logicalW / 2;
    void group(int dir, int wins, Paint fill, double center) {
      for (var i = 0; i < n; i++) {
        // i = 0 — кружок, найближчий до таймера
        final cx = center - dir * ((n - 1) / 2 - i) * gap;
        if (i < wins) c.drawCircle(Offset(cx, y), r, fill);
        c.drawCircle(Offset(cx, y), r - 1.5, _ballRing); // контур завжди
      }
    }
    // посередині між смугами життя та відліком часу: ліворуч — раунди гравця, праворуч — комп'ютера
    group(-1, bout.p.rounds, _ballOn, (barEdge + mid) / 2);
    group(1, bout.e.rounds, _ballComp, (mid + logicalW - barEdge) / 2);
  }

  /// Рейтинг-запас: 3 кола, спочатку всі заповнені. Від ударів стають заповнені навпіл (−½ бала)
  /// або порожні (лише контур, −1 бал). [left] — скільки лишилось (3 − очки суперника).
  void _scoreBalls(Canvas c, double left, double x0, int dir, String label) {
    const gap = 70.0, r = 14.0, y = 70.0;
    final off = _ballOff, on = _ballOn, ring = _ballRing;
    for (var i = 0; i < 2; i++) {
      final xa = x0 + dir * (r + i * gap), xb = x0 + dir * (r + (i + 1) * gap);
      c.drawRect(Rect.fromPoints(Offset(xa, y - 2), Offset(xb, y + 2)), left > i + 1 ? on : off);
    }
    for (var i = 0; i < 3; i++) {
      final cx = x0 + dir * (r + i * gap);
      final fill = (left - i).clamp(0.0, 1.0);
      if (fill >= 1) {
        c.drawCircle(Offset(cx, y), r, on);
      } else if (fill > 0) {
        // частина кола секторами по чверті (0.25 бала = чверть): від верху проти/за годинниковою
        c.drawArc(Rect.fromCircle(center: Offset(cx, y), radius: r), -pi / 2, -dir * fill * 2 * pi, true, on);
      }
      c.drawCircle(Offset(cx, y), r - 1.5, ring); // контур завжди
    }
    text(c, label, Offset(x0 + dir * (r + gap), 26), 22);
  }

  /// Арбітр позаду бійців по центру арени. Перед боєм піднімає руку вгору (0.4 с),
  /// кричить «Fight!» і опускає руку: бій починається одразу.
  void _drawReferee(Canvas c) {
    double raise = 0;
    int fr = 71;
    if (bout.stopping) {
      // «Stop!»: рука вгору, ворушить ротом
      raise = (bout.stopElapsed / 0.25).clamp(0.0, 1.0);
      fr = bout.stopElapsed < 0.6 ? 70 + (bout.stopElapsed * 10).floor() % 3 : 71;
    } else if (bout.pause > 0 && bout.winner != null && bout.pauseElapsed >= 0.5) {
      // «Victory!»: рука вгору, окрема анімація (кадри 73–75)
      raise = 1;
      fr = 73 + (bout.pauseElapsed * 8).floor() % 3;
    } else if (bout.ready > 0) {
      raise = ((bout.readyTime - bout.ready) / (bout.readyTime * 0.7)).clamp(0.0, 1.0);
    } else if (bout.fightCall > 0) {
      raise = (bout.fightCall / 0.3).clamp(0.0, 1.0);
      fr = 70 + (bout.fightCall * 20).floor() % 3;
    }
    final img = images_['s0$fr'];
    if (img == null) return;
    final m = meta[fr];
    final fx = (m?['foot_x'] as num?)?.toDouble() ?? img.width / 2;
    final fy = ((m?['foot_y'] as num?)?.toDouble() ?? img.height - 1) + 1;
    const sc = scale * 0.9;
    final left = logicalW / 2 - fx * sc;
    final top = floorY - 10 - fy * sc - refLift; // на 1-му рівні арбітр вище на 10%
    final all = Rect.fromLTWH(left, top, img.width * sc, img.height * sc);
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    final paint = _spritePaint;
    if (raise <= 0) {
      c.drawImageRect(img, src, all, paint);
      return;
    }
    // тіло без правого рукава
    const armX = 20.0, armY = 10.0, armW = 8.0, armH = 16.0;
    final armRect = Rect.fromLTWH(left + armX * sc, top + armY * sc, armW * sc, armH * sc);
    c.save();
    c.clipPath(Path.combine(PathOperation.difference, Path()..addRect(all), Path()..addRect(armRect)));
    c.drawImageRect(img, src, all, paint);
    c.restore();
    // рукав піднімається вгору навколо плеча
    final ease = Curves.easeOut.transform(raise);
    c.save();
    c.translate(left + armX * sc, top + 13 * sc);
    c.rotate(-ease * 2.7);
    c.drawImageRect(
      img,
      Rect.fromLTWH(armX, armY, armW, armH),
      Rect.fromLTWH(0, (armY - 13) * sc, armW * sc, armH * sc),
      paint,
    );
    c.restore();
  }

  final _dotPaint = Paint()..color = const Color(0xCCFF0000);
  final _dceAuraPaint = Paint()
    ..color = const Color(0xFFFFC107)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 5;
  final _dceAuraPaint2 = Paint()
    ..color = const Color(0x55FFC107)
    ..style = PaintingStyle.stroke
    ..strokeWidth = 10;
  final _toastBg = Paint()..color = const Color(0xCC101010);

  /// Потужний прийом готовий: золоте сяйво навколо бійця.
  void _drawDceAura(Canvas c) {
    if (!bout.dceArmed) return;
    final x = arenaLeft + bout.p.x + bout.p.laneDx;
    final y = floorY + bout.p.laneDy - bout.p.lift;
    final r = 78.0 + 8 * sin(_dcePhase * 6);
    c.drawCircle(Offset(x, y - 168), r, _dceAuraPaint);
    c.drawCircle(Offset(x, y - 168), r * 0.7, _dceAuraPaint2);
  }

  /// Тост-повідомлення («БОНУСНИЙ УДАР ×2») на темній підкладці.
  void _drawToast(Canvas c) {
    if (toastTimer <= 0 || toast.isEmpty) return;
    const sz = 30.0;
    final tp = _makeTp(toast, sz, const Color(0xFFFFD54F));
    final x = arenaLeft + arenaW / 2 - tp.width / 2;
    const y = 176.0;
    c.drawRRect(
      ui.RRect.fromRectAndRadius(
          ui.Rect.fromLTWH(x - 16, y - 6, tp.width + 32, tp.height + 12), const ui.Radius.circular(10)),
      _toastBg,
    );
    tp.paint(c, Offset(x, y));
    tp.dispose();
  }

  /// Точка колізії у світових координатах: кінчик кінцівки того, хто вдарив (за кадром удару).
  Offset? collisionPoint() {
    final a = bout.collisionBy;
    if (a == null) return null;
    final m = meta[frameFor(a)];
    final tx = (m?['tip_x'] as num?)?.toDouble();
    final ty = (m?['tip_y'] as num?)?.toDouble();
    if (tx == null || ty == null) return Offset(bout.collisionX, floorY - bout.collisionH);
    final fx = (m?['anchor_x'] as num?)?.toDouble() ?? (m?['foot_x'] as num?)?.toDouble() ?? 0;
    final fy = ((m?['foot_y'] as num?)?.toDouble() ?? 0) + 1;
    return Offset(a.x + a.facing * (tx + 0.5 - fx) * scale, floorY - a.lift - (fy - ty - 0.5) * scale);
  }

  /// Залитий круг у точці колізії (видно, поки триває пауза колізії).
  void _collisionDot(Canvas c) {
    final p = collisionPoint();
    if (p != null) c.drawCircle(p, 16, _dotPaint);
  }

  void _debug(Canvas c) {
    final p = bout.p, e = bout.e;
    text(c, 'DEBUG ${audioError == null ? 'звук ок' : 'ЗВУК: $audioError'}  ти: ${p.act.name} x=${p.x.toStringAsFixed(0)}  суперник: ${e.act.name} x=${e.x.toStringAsFixed(0)}  dist=${(p.x - e.x).abs().toStringAsFixed(0)}  стиль: ${bout.ai.style.name}',
        Offset(logicalW / 2, 110), 13, color: const Color(0xFFFFEE58), cache: false); // змінюється щокадру
  }
}

/// Прозорі сенсорні кнопки. Зліва: ходьба ◀ ▶ і блок.
/// Справа зверху вниз: фляги, удари рукою, удари ногою. Кнопки ударів намальовані кадрами бійця.
class TouchOverlay extends StatelessWidget {
  const TouchOverlay(this.game, {super.key});
  final KarateGame game;

  Widget _btn(String label, double size,
      {LogicalKeyboardKey? hold, VoidCallback? tap, Color color = const Color(0xFFFFFFFF), int? frame, bool flip = false, String badge = '', double? badgeSize}) {
    final img = frame == null ? null : game.images_['s${frame.toString().padLeft(3, '0')}'];
    Widget content;
    if (img != null) {
      content = Stack(alignment: Alignment.center, children: [
        Padding(
          padding: EdgeInsets.all(size * 0.14),
          child: Transform.scale(
            scaleX: flip ? -1 : 1,
            child: RawImage(image: img, fit: BoxFit.contain, filterQuality: FilterQuality.none),
          ),
        ),
        if (badge.isNotEmpty)
          Positioned(
            right: size * 0.04,
            bottom: 0,
            child: Text(badge,
                style: TextStyle(color: const Color(0xFFFFFFFF), fontSize: badgeSize ?? size * 0.3, fontWeight: FontWeight.bold, decoration: TextDecoration.none)),
          ),
      ]);
    } else {
      content = Text(label,
          style: TextStyle(color: const Color(0xCCFFFFFF), fontSize: size * 0.3, fontWeight: FontWeight.bold, decoration: TextDecoration.none));
    }
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        HapticFeedback.lightImpact(); // вібрація при натисканні кнопки
        hold != null ? game.touchHold(hold, true) : tap?.call();
      },
      onPointerUp: (_) => hold != null ? game.touchHold(hold, false) : null,
      onPointerCancel: (_) => hold != null ? game.touchHold(hold, false) : null,
      child: Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: color.withAlpha(60),
          shape: BoxShape.circle,
          border: Border.all(color: color.withAlpha(150), width: 2),
        ),
        child: content,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<void>(
      future: game.loaded, // кадри для кнопок доступні після завантаження
      builder: (ctx, _) => _build(ctx),
    );
  }

  Widget _build(BuildContext context) {
    final h = MediaQuery.of(context).size.height;
    final u = (h / 10.9).clamp(43.0, 57.0);
    final gap = u * 0.25;
    Widget row(List<Widget> c) => Row(mainAxisSize: MainAxisSize.min, children: [
          for (var i = 0; i < c.length; i++) ...[if (i > 0) SizedBox(width: gap), c[i]]
        ]);
    // крок сходинки кнопок: відстань між центрами
    final step = u * 1.2 + gap;
    Widget at(double dx, double dy, Widget w) => Positioned(left: dx, bottom: dy, child: w);
    void act(Act a, {int? dir}) => game.act(a, dir: dir);
    const hand = Color(0xFFFFCC80), leg = Color(0xFF90CAF9), flip = Color(0xFFCE93D8);
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => game.activePointers.add(e.pointer),
      onPointerUp: (e) => game.activePointers.remove(e.pointer),
      onPointerCancel: (e) => game.activePointers.remove(e.pointer),
      child: Stack(children: [
        Positioned(
          left: 12,
          bottom: 8,
          child: Stack(children: [
            // сходинка кнопок: [◀ | СИДІ | ▶] внизу, над «СИДІ» — прижок,
            // праворуч і вище — блок
            SizedBox(width: 3 * step, height: 3 * step),
            at(0, 0, _btn('◀', u * 1.2, hold: LogicalKeyboardKey.keyA)),
            at(step, 0, _btn('⬇', u * 1.2, hold: LogicalKeyboardKey.keyS)), // сидіти — стрілка вниз, як ◀/▶
            at(2 * step, 0, _btn('▶', u * 1.2, hold: LogicalKeyboardKey.keyD)),
            at(step, step, _btn('⬆', u * 1.2, tap: () => act(Act.jump))), // прижок — стрілка вгору
            at(2 * step, 2 * step, _btn('', u * 1.2, hold: LogicalKeyboardKey.space, frame: 58, badge: 'БЛОК', badgeSize: u * 0.28)),
          ]),
        ),
        Positioned(
          right: 12,
          bottom: 4,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            row([
              _btn('⟲', u, tap: () => act(Act.roll, dir: -1), color: flip, frame: 4, flip: true, badge: '←'),
              _btn('⟳', u, tap: () => act(Act.roll, dir: 1), color: flip, frame: 4, badge: '→'),
            ]),
            SizedBox(height: gap),
            row([
              _btn('✊', u, tap: () => act(Act.punch), color: hand, frame: 20),
              _btn('✊→', u, tap: () => act(Act.lunge), color: hand, frame: 18, badge: '→'),
            ]),
            SizedBox(height: gap),
            row([
              _btn('🦵', u, tap: () => act(Act.kick), color: leg, frame: 16),
              _btn('✈', u, tap: () => act(Act.flykick), color: leg, frame: 69),
            ]),
            SizedBox(height: gap),
            row([
              _btn('ПРИЖ', u, tap: () => act(Act.jump), color: flip), // прижок
            ]),
            SizedBox(height: gap),
            row([
              _btn('↘', u, tap: () => act(Act.low), color: leg, frame: 14),
              _btn('🦵↓', u, tap: () => act(Act.sweep), color: leg, frame: 21, badge: '↓'),
            ]),
          ]),
        ),
        Positioned(
          top: 10,
          left: MediaQuery.of(context).size.width / 2 + 80,
          child: ValueListenableBuilder<double>(
            valueListenable: game.volumeN,
            builder: (ctx, v, _) => _btn(v <= 0 ? '🔇' : (v < 1 ? '🔉' : '🔊'), 34, tap: game.cycleVolume),
          ),
        ),
        Positioned(top: 8, right: 8, child: MusicButton(game)),
        Positioned(top: 8, left: 8, child: _btn('II', 34, tap: () => game.keyDown(LogicalKeyboardKey.enter))),
        // рестарт — під кнопкою музики: кнопки в правому верхньому куті одна під одною
        Positioned(top: 50, right: 8, child: _btn('↻', 34, tap: () => game.keyDown(LogicalKeyboardKey.keyR))),
      ]),
    );
  }
}

/// Кнопка вкл/викл фонувої музики: намальована восьма нота.
/// Коли музика вимкнена — нота блякла, через неї червона смуга.
class MusicButton extends StatelessWidget {
  const MusicButton(this.game, {super.key});
  final KarateGame game;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: game.musicOn,
      builder: (ctx, on, _) => Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) {
          HapticFeedback.lightImpact();
          game.toggleMusic();
        },
        child: Container(
          width: 34,
          height: 34,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: const Color(0xFFFFFFFF).withAlpha(60),
            shape: BoxShape.circle,
            border: Border.all(color: const Color(0xFFFFFFFF).withAlpha(150), width: 2),
          ),
          child: CustomPaint(size: const Size(20, 20), painter: MusicIconPainter(on: on)),
        ),
      ),
    );
  }
}

/// Малюнок восьмої ноти: головка, ніжка й прапор.
class MusicIconPainter extends CustomPainter {
  MusicIconPainter({required this.on});
  final bool on;

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 20.0;
    final col = on ? const Color(0xFFFFFFFF) : const Color(0x88FFFFFF);
    final fill = Paint()..color = col;
    final stroke = Paint()
      ..color = col
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.8 * s
      ..strokeCap = StrokeCap.round;
    final c = canvas;
    // головка ноти
    c.save();
    c.translate(6.4 * s, 15.4 * s);
    c.rotate(-0.35);
    c.drawOval(Rect.fromCenter(center: Offset.zero, width: 7.4 * s, height: 5.0 * s), fill);
    c.restore();
    // ніжка
    c.drawLine(Offset(9.8 * s, 14.8 * s), Offset(9.8 * s, 4.0 * s), stroke);
    // прапор
    final flag = Path()
      ..moveTo(9.8 * s, 4.0 * s)
      ..quadraticBezierTo(15.0 * s, 5.4 * s, 16.6 * s, 9.2 * s)
      ..quadraticBezierTo(13.6 * s, 7.6 * s, 9.8 * s, 8.4 * s)
      ..close();
    c.drawPath(flag, fill);
    if (!on) {
      // музику вимкнено — червона смуга через ноту
      c.drawLine(
        Offset(2 * s, 18 * s),
        Offset(18 * s, 2 * s),
        Paint()
          ..color = const Color(0xFFFF5252)
          ..strokeWidth = 2.4 * s
          ..strokeCap = StrokeCap.round,
      );
    }
  }

  @override
  bool shouldRepaint(covariant MusicIconPainter oldDelegate) => oldDelegate.on != on;
}

/// Системний оверлей для десктопа: кнопка музики в правому верхньому куті — поруч із написом «КОМП».
class SystemOverlay extends StatelessWidget {
  const SystemOverlay(this.game, {super.key});
  final KarateGame game;

  @override
  Widget build(BuildContext context) {
    return Stack(children: [
      Positioned(top: 8, right: 10, child: MusicButton(game)),
    ]);
  }
}

