import 'dart:math';

import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart' show KarateGame;
import 'package:test/test.dart';

void main() {
  test('ШІ: покарання — б’є у вразливий момент, не чекаючи паузи', () {
    var punished = 0;
    const trials = 200;
    for (var s = 0; s < trials; s++) {
      final ai = Ai(Style.aggressive, rnd: Random(s), diff: 1.7)..cd = 10; // пауза не завершена
      final p = Fighter(300, 1)..stun(Act.hit, 0.25);
      final a = ai.decide(0.02, 60, Fighter(360, -1), player: p);
      if (a != null) punished++;
    }
    expect(punished, greaterThan(trials * 0.2), reason: 'покарання має спрацьовувати');
    expect(punished, lessThan(trials * 0.8));
  });

  test('ШІ: покарання не спрацьовує, коли гравець просто атакує', () {
    for (var s = 0; s < 50; s++) {
      final ai = Ai(Style.aggressive, rnd: Random(s), diff: 2.0)..cd = 10;
      final p = Fighter(300, 1)..start(Act.punch);
      final a = ai.decide(0.02, 60, Fighter(360, -1), player: p);
      expect(a == null || a == Act.block || a == Act.roll, isTrue, reason: 'без паузи ШІ не атакує');
    }
  });

  test('ШІ: шанс покарання росте зі складністю', () {
    final low = Ai(Style.aggressive, rnd: Random(1), diff: 1.0).punishChance;
    final mid = Ai(Style.aggressive, rnd: Random(1), diff: 1.35).punishChance;
    final high = Ai(Style.aggressive, rnd: Random(1), diff: 1.7).punishChance;
    expect(mid, greaterThan(low));
    expect(high, greaterThan(mid));
  });

  test('ШІ: підсічка проти довгого блоку', () {
    var sweeps = 0;
    const trials = 200;
    for (var s = 0; s < trials; s++) {
      final ai = Ai(Style.kicker, rnd: Random(s), diff: 1.7);
      final p = Fighter(300, 1)..act = Act.block;
      final me = Fighter(360, -1);
      for (var i = 0; i < 60; i++) {
        ai.decide(0.02, 60, me, player: p); // гравець тримає блок понад 1 с
      }
      ai.cd = 0;
      if (ai.decide(0.02, 60, me, player: p) == Act.sweep) sweeps++;
    }
    expect(sweeps, greaterThan(trials * 0.2), reason: 'підсічка має застосовуватись до блоку');
  });

  test('ШІ: різноманітність — не повторює удар двічі поспіль', () {
    for (final style in Style.values) {
      final ai = Ai(style, rnd: Random(11), diff: 1.35);
      final me = Fighter(600, -1);
      Act? last;
      for (var i = 0; i < 300; i++) {
        final a = ai.decide(1.0, 60, me);
        if (a != null) {
          expect(a, isNot(last), reason: '${style.name}: дві однакові дії поспіль');
          last = a;
        }
      }
    }
  });

  test('ШІ: дистанційний контроль — агресивний підходить ближче за кікера', () {
    double finalDist(Style st) {
      final b = Bout(width: 900, enemySpecs: [EnemySpec(st, 'r', diff: 1.0)], rnd: Random(1));
      for (var i = 0; i < 600; i++) {
        b.ai.cd = 100; // не атакуємо — міряємо лише дистанцію
        b.update(0.02, moveDir: 0, block: false);
      }
      return (b.e.x - b.p.x).abs();
    }
    final aggr = finalDist(Style.aggressive);
    final kick = finalDist(Style.kicker);
    expect(aggr, lessThan(kick), reason: 'агресивний $aggr, кікер $kick');
    expect(aggr, lessThan(80));
  });

  test('координація: двоє суперників не б’ять одночасно', () {
    var overlaps = 0;
    const trials = 60;
    for (var s = 0; s < trials; s++) {
      final b = Bout(width: 900, enemySpecs: KarateGame.levels[2], dazedChance: 0, rnd: Random(s))
        ..p.x = 300
        ..enemies[0].x = 360
        ..enemies[1].x = 380
        ..ready = 0;
      var maxConcurrent = 0;
      for (var i = 0; i < 300; i++) {
        b.update(0.02, moveDir: 0, block: false);
        final n = b.enemies.where((e) => e.attacking).length;
        if (n > maxConcurrent) maxConcurrent = n;
      }
      if (maxConcurrent > 1) overlaps++;
    }
    expect(overlaps, lessThan(trials ~/ 10), reason: 'одночасних атак має бути мало');
  });

  test('рівні: складність зростає (1.30 → 1.65 → 1.85)', () {
    final diffs = [for (final l in KarateGame.levels) l.first.diff];
    expect(diffs, [1.30, 1.65, 1.85]);
    expect(diffs[0], lessThan(diffs[1]));
    expect(diffs[1], lessThan(diffs[2]));
    expect(KarateGame.levels[2].length, 2, reason: 'на 3-му рівні двоє суперників');
  });
}