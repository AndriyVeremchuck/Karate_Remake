import 'dart:math';

import 'package:flame/game.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart';

KarateGame mk() {
  final g = KarateGame()..disableAudio = true; // у тестах аудіоплагін не доступний
  g.onGameResize(Vector2(900, 500));
  g.bout = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), width: 900);
  return g;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  test('фляг: Q — вліво, E — вправо; прижок — W', () {
    final g = mk();
    g.keyDown(LogicalKeyboardKey.keyZ);
    expect(g.bout.p.act, isNot(Act.roll), reason: 'Z не повинна давати фляг');
    final q = mk();
    q.keyDown(LogicalKeyboardKey.keyQ);
    expect(q.bout.p.act, Act.roll);
    expect(q.bout.p.rollDir, -1, reason: 'Q — фляг вліво');
    final e = mk();
    e.keyDown(LogicalKeyboardKey.keyE);
    expect(e.bout.p.act, Act.roll);
    expect(e.bout.p.rollDir, 1, reason: 'E — фляг вправо');
    final w = mk();
    w.keyDown(LogicalKeyboardKey.keyW);
    expect(w.bout.p.act, Act.jump, reason: 'W — прижок');
  });
  test('розклад клавіш: Y/U/I/O/P — ноги, H/J/K/L — руки', () {
    void check(LogicalKeyboardKey k, Act act, {bool dash = false}) {
      final g = mk();
      g.keyDown(k);
      expect(g.bout.p.act, act, reason: '$k');
      if (dash) expect(g.bout.p.dashSpeed, greaterThan(0), reason: '$k — з розбігом');
    }
    check(LogicalKeyboardKey.keyY, Act.kick);
    check(LogicalKeyboardKey.keyU, Act.low);
    check(LogicalKeyboardKey.keyI, Act.sweep);
    check(LogicalKeyboardKey.keyO, Act.flykick);
    check(LogicalKeyboardKey.keyP, Act.kick, dash: true); // нога з розбігом
    check(LogicalKeyboardKey.keyH, Act.punch);
    check(LogicalKeyboardKey.keyJ, Act.uppercut);
    check(LogicalKeyboardKey.keyK, Act.lunge);
    final l = mk();
    l.keyDown(LogicalKeyboardKey.keyL);
    expect(l.bout.p.act, isNot(Act.punch), reason: 'L відключено — нічого не робить');
  });

  test('блок — на Space, «сидіти» — на S', () {
    final g = mk()..keys.add(LogicalKeyboardKey.space);
    g.update(0.02);
    expect(g.bout.p.act, Act.block, reason: 'Space — блок');
    final c = mk()..keys.add(LogicalKeyboardKey.keyS);
    c.update(0.02);
    expect(c.bout.p.crouching, isTrue, reason: 'S — сидіти');
  });

  test('onKeyEvent перехоплює лише ігрові клавіші', () {
    final g = mk();
    KeyEvent ev(LogicalKeyboardKey k) => KeyDownEvent(
        physicalKey: PhysicalKeyboardKey.keyA, logicalKey: k, timeStamp: Duration.zero);
    expect(g.onKeyEvent(ev(LogicalKeyboardKey.keyH), {LogicalKeyboardKey.keyH}), KeyEventResult.handled);
    expect(g.onKeyEvent(ev(LogicalKeyboardKey.keyZ), {LogicalKeyboardKey.keyZ}), KeyEventResult.ignored);
  });

  test('гучність: 100% → 50% → вимкнено → 100%, клавіша V', () {
    final g = mk();
    expect(g.volumeN.value, 1.0);
    g.keyDown(LogicalKeyboardKey.keyV);
    expect(g.volumeN.value, 0.5);
    g.keyDown(LogicalKeyboardKey.keyV);
    expect(g.volumeN.value, 0.0);
    g.keyDown(LogicalKeyboardKey.keyV);
    expect(g.volumeN.value, 1.0);
    expect(g.volumeMsg, greaterThan(0), reason: 'показуємо напис про гучність');
    KeyEvent ev(LogicalKeyboardKey k) =>
        KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyV, logicalKey: k, timeStamp: Duration.zero);
    expect(g.onKeyEvent(ev(LogicalKeyboardKey.keyV), {LogicalKeyboardKey.keyV}), KeyEventResult.handled);
  });

  testWidgets('сенсорні кнопки: вібрація при натисканні, кнопка звуку міняє гучність', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    final g = mk();
    var haptics = 0;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics++;
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(data: const MediaQueryData(size: Size(800, 360)), child: TouchOverlay(g)),
    ));
    expect(find.text('🔊'), findsOneWidget);
    await tester.tap(find.text('🔊'));
    await tester.pump();
    expect(g.volumeN.value, 0.5);
    expect(find.text('🔉'), findsOneWidget);
    expect(haptics, 1, reason: 'вібрація на кнопці звуку');
    await tester.tap(find.text('✊'));
    await tester.pump();
    expect(haptics, 2, reason: 'вібрація на кнопці удару');
    expect(g.bout.p.act, Act.punch);
  });

  testWidgets('кнопка музики з малюнком вмикає і вимикає фон', (tester) async {
    tester.view.physicalSize = const Size(800, 360);
    tester.view.devicePixelRatio = 1.0;
    final g = mk();
    await tester.pumpWidget(Directionality(
      textDirection: TextDirection.ltr,
      child: MediaQuery(data: const MediaQueryData(size: Size(800, 360)), child: TouchOverlay(g)),
    ));
    expect(find.byType(MusicButton), findsOneWidget, reason: 'кнопка з малюнком ноти');
    expect(g.musicOn.value, isTrue);
    await tester.tap(find.byType(MusicButton));
    await tester.pump();
    expect(g.musicOn.value, isFalse, reason: 'натискання вимикає музику');
    await tester.tap(find.byType(MusicButton));
    await tester.pump();
    expect(g.musicOn.value, isTrue, reason: 'повторне натискання вмикає музику');
  });

  test('рівні: кожні 3 рівні складність зростає на 20 %', () {
    expect(KarateGame.specsFor(0).first.diff, closeTo(1.30, 0.001));
    expect(KarateGame.specsFor(2).first.diff, closeTo(1.85, 0.001));
    expect(KarateGame.specsFor(3).first.diff, closeTo(1.30 * 1.2, 0.001), reason: '4-й рівень: +20 %');
    expect(KarateGame.specsFor(5).first.diff, closeTo(1.85 * 1.2, 0.001), reason: '6-й рівень: +20 %');
    expect(KarateGame.specsFor(6).first.diff, closeTo(1.30 * 1.4, 0.001), reason: '7-й рівень: ще +20 %');
    expect(KarateGame.specsFor(8).map((e) => e.diff), [1.85 * 1.4, 1.68 * 1.4], reason: '9-й рівень: двоє суперників');
    expect(KarateGame.specsFor(3).length, 1, reason: 'базові рівні повторюються');
    expect(KarateGame.specsFor(5).length, 2);
  });

  test('Esc: скидає бій (раунди, очки), повертає на 1-й рівень і перезапускає музику', () {
    final g = mk()..level = 5;
    g.bout.p.rounds = 2;
    g.bout.e.rounds = 1;
    g.bout.roundsPlayed = 2;
    g.bout.matchOver = true;
    g.keyDown(LogicalKeyboardKey.escape);
    expect(g.bout.p.rounds, 0);
    expect(g.bout.e.rounds, 0);
    expect(g.bout.roundsPlayed, 0);
    expect(g.bout.matchOver, isFalse);
    expect(g.isPaused, isFalse);
    expect(g.level, 0, reason: 'Esc повертає на 1-й рівень');
    expect(g.bout.enemies.length, 1, reason: 'на 1-му рівні один суперник');
  });

  test('нокдаун: випадковий трек випадає приблизно 1 з 3', () {
    final g = mk();
    var hits = 0;
    for (var i = 0; i < 600; i++) {
      final t = g.maybeKnockoutTrack();
      if (t != null) {
        hits++;
        expect(KarateGame.knockoutTracks, contains(t));
      }
    }
    expect(hits, greaterThan(120), reason: 'приблизно 1 з 3 (600 спроб → ~200)');
    expect(hits, lessThan(300), reason: 'не частіше, ніж 1 з 2');
    expect(KarateGame.knockoutTracks.length, 7, reason: 'сім треків на вибір');
  });

  test('музика: клавіша T вмикає і вимикає фон', () {
    final g = mk();
    expect(g.musicOn.value, isTrue);
    g.keyDown(LogicalKeyboardKey.keyT);
    expect(g.musicOn.value, isFalse);
    g.keyDown(LogicalKeyboardKey.keyT);
    expect(g.musicOn.value, isTrue);
    KeyEvent ev(LogicalKeyboardKey k) =>
        KeyDownEvent(physicalKey: PhysicalKeyboardKey.keyT, logicalKey: k, timeStamp: Duration.zero);
    expect(g.onKeyEvent(ev(LogicalKeyboardKey.keyT), {LogicalKeyboardKey.keyT}), KeyEventResult.handled);
  });

  test('рівні: перемога — вгору, поразка — вниз (на 1-му лишаємось); спершу показуємо результат', () {
    Bout done(int pr, int er) => Bout(width: 900, enemySpecs: KarateGame.levels[0], rnd: Random(1))
      ..p.rounds = pr
      ..e.rounds = er
      ..roundsPlayed = 3
      ..matchOver = true
      ..pause = 0;
    int after(int level, int pr, int er, {double seconds = 0}) {
      final g = mk()..level = level;
      g.bout = done(pr, er);
      for (var t = 0.0; t < seconds; t += 0.016) {
        g.update(0.016);
      }
      return g.level;
    }
    expect(after(0, 3, 0), 0, reason: 'спершу 2,8 с показуємо результат — рівень ще той самий');
    expect(after(0, 3, 0, seconds: 3.0), 1, reason: '3:0 — наступний рівень');
    expect(after(0, 2, 1, seconds: 3.0), 1, reason: '2:1 — наступний рівень');
    expect(after(1, 2, 1, seconds: 3.0), 2);
    expect(after(2, 3, 0, seconds: 3.0), 3, reason: 'після 3-го рівня — 4-й (рівні не закінчуються)');
    expect(after(1, 0, 3, seconds: 3.0), 0, reason: '0:3 — рівень вниз');
    expect(after(2, 0, 3, seconds: 3.0), 1, reason: '0:3 — рівень вниз');
    expect(after(0, 0, 3, seconds: 3.0), 0, reason: 'на 1-му рівні при 0:3 лишаємось');
    expect(after(1, 1, 2, seconds: 3.0), 0, reason: '1:2 — поразка, рівень вниз');
    expect(after(2, 1, 1, seconds: 3.0), 2, reason: '1:1 (нічия) — той самий рівень');
    // новий матч починається з рахунку 0 - 0 (після показу результату)
    final g = mk()..level = 1;
    g.bout = done(0, 3);
    for (var t = 0.0; t < 3.0; t += 0.016) {
      g.update(0.016);
    }
    expect(g.bout.p.rounds, 0);
    expect(g.bout.e.rounds, 0);
    expect(g.bout.roundsPlayed, 0);
    expect(g.bout.matchOver, isFalse);
  });
}
