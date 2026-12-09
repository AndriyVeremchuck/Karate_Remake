import 'dart:math';

import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart' show KarateGame;
import 'package:test/test.dart';

Bout make() => Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1));

void step(Bout b, double sec, {bool block = false}) {
  for (var t = 0.0; t < sec; t += 0.02) {
    b.update(0.02, moveDir: 0, block: block);
  }
}

void main() {
  aiTests();
  multiTests();
  levelTests();
  zoneTests();
  reactionTests();
  auditTests();
  bowTests();
  collisionTests();
  walkTests();
  dazedTests();
  stopTests();
  scoreTests();
  readyTests();
  finalKnockdownTests();
  extraTests();
  fallTests();
  handTests();
  moreTests();
  rollTests();
  test('удар рукою поза дальністю не б\'є', () {
    final b = make()..p.x = 100..e.x = 700;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.p.points, 0);
  });

  test('удар рукою дає пів бала', () {
    final b = make()..p.x = 300..e.x = 350;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.p.points, 0.5);
    expect(b.e.act, Act.hit);
  });

  test('удар ногою б\'є в голову: 0.75', () {
    final b = make()..p.x = 300..e.x = 350;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.p.points, 0.75);
  });

  test('блок гасить удар, але не підсічку (нокдаун на 1.5 бала)', () {
    final b = make()..p.x = 300..e.x = 350;
    b.e.act = Act.block;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.p.points, 0);
    expect(b.events, contains(Ev.blocked));

    final c = make()..p.x = 300..e.x = 350;
    c.p.points = 1.25;
    c.e.act = Act.block;
    c.p.start(Act.sweep);
    c.p.elapsed = 0.3;
    c.strike(c.p, c.e);
    expect(c.p.points, 1.5, reason: 'підсічка (нога) = 0.25');
    expect(c.e.act, Act.fall);
    expect(c.events, contains(Ev.knockdown));
  });

  test('лежачого не б\'ють двічі, потім він встає', () {
    final b = make()..p.x = 300..e.x = 350;
    b.e.stun(Act.fall, 1.2);
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.p.points, 0);
    b.e.tick(1.25);
    expect(b.e.act, Act.getup);
    b.e.tick(getupDur + 0.05);
    expect(b.e.act, Act.idle);
  });

  test('одну атаку зараховано лише раз', () {
    final b = make()..p.x = 300..e.x = 350;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    b.e.act = Act.idle;
    b.strike(b.p, b.e);
    expect(b.p.points, 0.75);
  });

  test('раунд закінчується на 3 очках; матч — рівно 3 раунди, граються всі', () {
    final b = make();
    for (var r = 1; r <= 3; r++) {
      expect(b.matchOver, isFalse, reason: 'раунд $r ще йде');
      b.p.points = Bout.pointsToWin;
      b.update(0.02, moveDir: 0, block: false);
      expect(b.p.rounds, r);
      expect(b.pause, greaterThan(0));
      if (r < 3) {
        expect(b.matchOver, isFalse, reason: 'після $r раунду матч триває (навіть при 2 перемогах)');
        b.resetRound();
        b.pause = 0;
      }
    }
    expect(b.matchOver, isTrue);
    expect(b.roundsPlayed, 3);
    expect(b.msg, contains('ПЕРЕМОГА'));
    expect(b.playerWonMatch, isTrue);
  });

  test('по таймеру перемагає той, хто має більше очок; рівність — нічия', () {
    final b = make();
    b.p.points = 0.5;
    b.roundTime = 0.01;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.p.rounds, 1);

    final d = make();
    d.roundTime = 0.01;
    d.update(0.02, moveDir: 0, block: false);
    expect(d.msg, 'НІЧИЯ');
    expect(d.p.rounds + d.e.rounds, 0);
  });

  test('рух гравця обмежений ареною і рестарт скидає матч', () {
    final b = make();
    for (var i = 0; i < 200; i++) {
      b.update(0.02, moveDir: -1, block: false);
    }
    expect(b.p.x, greaterThanOrEqualTo(edgeMargin));
    for (var i = 0; i < 300; i++) {
      b.update(0.02, moveDir: 1, block: false);
    }
    expect(b.p.x, lessThanOrEqualTo(800 - edgeMargin));
    expect(b.e.x, lessThanOrEqualTo(800 - edgeMargin));
    b.p.rounds = 1;
    b.restartMatch();
    expect(b.p.rounds, 0);
    expect(b.p.x, closeTo(800 * respawnFrac, 0.001));
  });

  test('ШІ усіх стилів видає різні дії', () {
    for (final s in Style.values) {
      final ai = Ai(s, rnd: Random(3));
      final f = Fighter(600, -1);
      final seen = <Act>{};
      for (var i = 0; i < 400; i++) {
        final a = ai.decide(1.0, 50, f);
        if (a != null) seen.add(a);
      }
      expect(seen.length, greaterThan(2), reason: s.name);
    }
  });

  test('повний бій за кілька хвилин завершується', () {
    final b = make();
    for (var i = 0; i < 20000 && !b.matchOver; i++) {
      b.update(0.02, moveDir: 0, block: false);
      if (i % 10 == 0) b.playerAct(Act.kick);
      if (b.pause > 0) b.pause = 0.01;
    }
    expect(b.matchOver, isTrue);
  });
}

void rollTests() {
  test('кувирок: рух уперед і невразливість', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 360;
    b.playerAct(Act.roll, dir: 1);
    expect(b.p.act, Act.roll);
    final x0 = b.p.x;
    b.e.start(Act.kick);
    b.e.elapsed = 0.3;
    b.strike(b.e, b.p);
    expect(b.e.points, 0);
    for (var i = 0; i < 10; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.p.x, greaterThan(x0 + 30));
    for (var i = 0; i < 40; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.p.act, isNot(Act.roll));
  });
}

void moreTests() {
  test('нокдаун не залежить від удару: нога на 0 очок не валить, на 1.5 валить', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.p.points, 0.75);
    expect(b.e.act, Act.hit, reason: 'нога сама по собі не валить');
    final c = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    c.p.points = 1.0;
    c.p.start(Act.kick);
    c.p.elapsed = 0.3;
    c.strike(c.p, c.e);
    expect(c.e.act, Act.fall);
    expect(c.events, contains(Ev.knockdown));
    final d = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    d.p.points = 1.0;
    d.p.start(Act.punch);
    d.p.elapsed = 0.2;
    d.strike(d.p, d.e);
    expect(d.e.act, Act.fall, reason: 'слабкий удар теж валить, коли набралось 1.5');
    final f = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    f.p.points = 1.0;
    f.playerAct(Act.flykick);
    f.p.elapsed = 0.3;
    f.strike(f.p, f.e);
    expect(f.e.act, Act.fall);
    expect(f.p.lift, greaterThan(0));
  });
  test('фляг ліворуч рухається ліворуч', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 400..e.x = 700;
    b.playerAct(Act.roll, dir: -1);
    for (var i = 0; i < 10; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.p.x, lessThan(370));
  });
}

void handTests() {
  test('усі удари рукою мають параметри; апперкот б\'є в голову', () {
    for (final a in [Act.punch, Act.lunge, Act.uppercut]) {
      expect(moves[a], isNotNull, reason: a.name);
    }
    expect(zoneAt(moves[Act.uppercut]!.hitHeight, 20), Zone.head);
    expect(moves[Act.lunge]!.reach, greaterThan(moves[Act.punch]!.reach));
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 380;
    b.playerAct(Act.lunge);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.p.points, 0.75, reason: 'випад — у пах');
    expect(b.e.act, Act.hit);
  });
}

void fallTests() {
  test('нокдаун: одна анімація (на спину), лежить 0.5 с після падіння', () {
    for (var i = 0; i < 10; i++) {
      final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(i))..p.x = 300..e.x = 350;
      b.p.points = 1.0;
      b.p.start(Act.kick);
      b.p.elapsed = 0.3;
      b.strike(b.p, b.e);
      expect(b.e.act, Act.fall);
      expect(b.e.fallVariant, 0);
      b.e.tick(fallDur - 0.1);
      expect(b.e.act, Act.fall, reason: 'ще лежить');
    }
    expect(fallDur - 0.5, closeTo(0.5, 0.001), reason: 'лежить 0.5 с після падіння');
  });
}

void stopTests() {
  test('нокдаун: «Stop», лежить, не встає до «Fight!», пауза, рух, точки появи', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), readyTime: 0.4)..p.x = 300..e.x = 350;
    b.ready = 0;
    b.events.clear();
    b.p.points = 1.0;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    b.update(0.02, moveDir: 0, block: false);
    expect(b.stopping, isTrue);
    expect(b.events, contains(Ev.stop));
    b.p
      ..act = Act.idle
      ..timer = 0;
    b.playerAct(Act.kick);
    expect(b.p.act, Act.idle, reason: 'під час стопу не б\'ємо');
    // лежить, поки арбітр не скаже Fight (stopLie + піднята рука readyTime)
    var t = 0.0;
    while (!b.events.contains(Ev.fight) && t < 8) {
      b.update(0.02, moveDir: 0, block: false);
      t += 0.02;
      if (!b.events.contains(Ev.fight)) {
        expect(b.e.down, isTrue, reason: 'не встає до команди Fight (t=$t)');
      }
    }
    expect(t, closeTo(stopLie + 0.4, 0.15));
    expect(b.p.x, closeTo(800 * respawnFrac, 0.001));
    expect(b.e.x, closeTo(800 * (1 - respawnFrac), 0.001));
    expect(b.p.points, 1.75, reason: 'очки лишились');
    // пауза після Fight: рух ще заборонено
    final x0 = b.p.x;
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 1, block: false); // 0.4 с
    }
    expect(b.p.x, x0, reason: 'поклін і стійка: рух ще заборонено');
    for (var i = 0; i < 30; i++) {
      b.update(0.02, moveDir: 1, block: false);
    }
    expect(b.p.x, greaterThan(x0), reason: 'після паузи рух дозволено');
  });
  test('1.5 бала поразки вмикають нокдаун навіть від слабкого удару', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.points = 1.0;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.p.points, 1.5);
    expect(b.e.down, isTrue, reason: 'нокдаун на 1.5');
    expect(b.e.stayDown, isTrue);
    // нижче 1.5 — звичайна реакція на удар
    final c = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    c.p.start(Act.punch);
    c.p.elapsed = 0.2;
    c.strike(c.p, c.e);
    expect(c.e.act, Act.hit);
    // обидва види нокдауну випадково
    final seen = <Act>{};
    for (var i = 0; i < 60; i++) {
      final d = Bout(style: Style.defensive, rnd: Random(i))..p.x = 300..e.x = 350;
      d.p.points = 1.0;
      d.p.start(Act.punch);
      d.p.elapsed = 0.2;
      d.strike(d.p, d.e);
      seen.add(d.e.act);
    }
    expect(seen, {Act.fall, Act.dazed});
  });
}

void extraTests() {
  test('складність +10%: ШІ швидший', () {
    expect(difficulty, 1.1);
    final b = Bout(dazedChance: 0, style: Style.aggressive, rnd: Random(1))..p.x = 100..e.x = 700;
    b.update(1.0, moveDir: 0, block: false);
    expect(700 - b.e.x, closeTo(120 * difficulty * 1.0, 1.0));
  });
  test('події: фляг, політ, зірки, вставання, кінець матчу', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.playerAct(Act.roll, dir: 1);
    expect(b.events, contains(Ev.roll));
    b.events.clear();
    b.p.act = Act.idle;
    b.p.timer = 0;
    b.playerAct(Act.flykick);
    expect(b.events, contains(Ev.fly));
    b.events.clear();
    b.e.stun(Act.fall, fallDur);
    for (var i = 0; i < 150; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.events, contains(Ev.getup));
  });
  test('таймер: звук тікання в останні 5 с', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1));
    b.roundTime = 5.5;
    for (var i = 0; i < 100; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.events.where((e) => e == Ev.tick).length, greaterThanOrEqualTo(1));
  });
}

void finalKnockdownTests() {
  test('вирішальний нокдаун: лежить, через 0.5 с поклон, потім новий раунд', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.points = Bout.pointsToWin - 0.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.p.points, greaterThanOrEqualTo(Bout.pointsToWin));
    b.update(0.02, moveDir: 0, block: false);
    expect(b.e.act, Act.fall, reason: 'раунд закінчився очками: останній нокдаун');
    expect(b.e.stayDown, isTrue);
    expect(b.e.fallVariant, 1, reason: 'останній раз — лицем донизу');
    expect(b.pause, greaterThan(0));
    expect(b.winner, b.p);
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 0, block: false); // 0.4 с
    }
    for (var i = 0; i < 15; i++) {
      b.update(0.02, moveDir: 0, block: false); // 0.7 с
    }
    expect(b.e.act, Act.fall, reason: 'не встає');
    for (var i = 0; i < 100; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.e.act, Act.idle, reason: 'новий раунд');
    expect(b.e.stayDown, isFalse);
  });
}


void readyTests() {
  test('перед боєм арбітр кличе FIGHT: до цього бійці стоять', () {
    final b = Bout(dazedChance: 0, style: Style.aggressive, rnd: Random(1), readyTime: 1.0)..p.x = 100..e.x = 700;
    expect(b.events, contains(Ev.roundStart));
    b.playerAct(Act.kick);
    expect(b.p.act, Act.idle, reason: 'удар до команди ігнорується');
    for (var i = 0; i < 40; i++) {
      b.update(0.02, moveDir: 1, block: false); // 0.8 с
    }
    expect(b.p.x, 100);
    expect(b.e.x, 700);
    expect(b.events, isNot(contains(Ev.fight)));
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.events, contains(Ev.fight));
    expect(b.fightCall, greaterThan(0));
    for (var i = 0; i < 12; i++) {
      b.update(0.02, moveDir: 0, block: false); // 0.24 с після Fight
    }
    expect(b.e.x, 700, reason: 'пауза після Fight');
    for (var i = 0; i < 30; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.e.x, lessThan(700), reason: 'бій почався');
  });
}

void scoreTests() {
  test('рейтинг: 3 очки на раунд, ½ бала = половина кола', () {
    expect(Bout.pointsToWin, 3.0);
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.points = 2.5;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.pause, 0, reason: '2.5 ще не кінець раунду');
    b.p.points = 3;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.pause, greaterThan(0));
    expect(b.p.rounds, 1);
  });
}

void dazedTests() {
  test('вид нокдауну випадковий і не залежить від удару', () {
    for (final move in [Act.kick, Act.sweep, Act.uppercut]) {
      final seen = <Act>{};
      for (var i = 0; i < 60; i++) {
        final b = Bout(style: Style.defensive, rnd: Random(i))..p.x = 300..e.x = 350;
        b.p.points = 1.25;
        b.p.start(move);
        b.p.elapsed = 0.3;
        b.strike(b.p, b.e);
        seen.add(b.e.act);
      }
      expect(seen, {Act.fall, Act.dazed}, reason: move.name);
    }
  });
  test('dazed: зірки, дзвін, стоп, усі на місця', () {
    final b = Bout(dazedChance: 1, style: Style.defensive, rnd: Random(1), readyTime: 0.4)..p.x = 300..e.x = 350;
    b.ready = 0;
    b.events.clear();
    b.p.points = 1.0;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.e.act, Act.dazed);
    expect(b.events, containsAll([Ev.knockdown, Ev.dizzy]));
    b.update(0.02, moveDir: 0, block: false);
    expect(b.stopping, isTrue);
    var n = 0;
    while (!b.events.contains(Ev.fight) && n < 400) {
      b.update(0.02, moveDir: 0, block: false);
      n++;
    }
    expect(b.e.x, closeTo(800 * (1 - respawnFrac), 0.001));
  });
  test('останній нокдаун у будь-якому вигляді: лицем донизу й не встає', () {
    for (final chance in [0.0, 1.0]) {
      final b = Bout(dazedChance: chance, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
      b.p.points = Bout.pointsToWin - 0.25;
      b.p.start(Act.kick);
      b.p.elapsed = 0.3;
      b.strike(b.p, b.e);
      b.update(0.02, moveDir: 0, block: false);
      expect(b.e.act, Act.fall, reason: 'chance $chance');
      expect(b.e.fallVariant, 1);
      expect(b.e.stayDown, isTrue);
    }
  });
}

void walkTests() {
  test('ходьба: moving і фаза кроку ростуть лише коли йдуть', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 700;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.p.moving, isFalse);
    expect(b.e.moving, isTrue, reason: 'суперник іде до гравця');
    final ph = b.p.walkPhase;
    b.update(0.1, moveDir: 1, block: false);
    expect(b.p.moving, isTrue);
    expect(b.p.walkDir, 1, reason: 'до противника');
    expect(b.p.walkPhase, greaterThan(ph));
    b.update(0.1, moveDir: -1, block: false);
    expect(b.p.walkDir, -1, reason: 'від противника');
    b.update(0.02, moveDir: 0, block: false);
    expect(b.p.moving, isFalse);
  });
}

void collisionTests() {
  test('колізія: гра зупиняється на 2 с', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), collisionPause: 2)..p.x = 300..e.x = 350;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.hitFreeze, 2);
    final t = b.roundTime;
    for (var i = 0; i < 50; i++) {
      b.update(0.02, moveDir: 0, block: false); // 1 с
    }
    expect(b.roundTime, t, reason: 'час стоїть');
    expect(b.hitFreeze, closeTo(1.0, 0.05));
    for (var i = 0; i < 60; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.hitFreeze, lessThanOrEqualTo(0));
    b.update(0.02, moveDir: 0, block: false);
    expect(b.roundTime, lessThan(t), reason: 'після паузи гра триває');
    // блок теж колізія
    final c = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), collisionPause: 2)..p.x = 300..e.x = 350;
    c.e.act = Act.block;
    c.p.start(Act.punch);
    c.p.elapsed = 0.2;
    c.strike(c.p, c.e);
    expect(c.hitFreeze, 2);
    // без налагодження пауз немає
    final d = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    d.p.start(Act.punch);
    d.p.elapsed = 0.2;
    d.strike(d.p, d.e);
    expect(d.hitFreeze, 0);
  });
}

void bowTests() {
  test('Fight: обидва кланяються 0.5 с, стійка ще 0.3 с, потім рух дозволено', () {
    final b = Bout(style: Style.defensive, rnd: Random(1), readyTime: 0.4)..p.x = 100..e.x = 700;
    var n = 0;
    while (!b.events.contains(Ev.fight) && n < 100) {
      b.update(0.02, moveDir: 1, block: false);
      n++;
    }
    expect(b.p.act, Act.bow);
    expect(b.e.act, Act.bow);
    expect(b.p.x, 100);
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 1, block: false); // 0.4 с
    }
    expect(b.p.act, Act.bow, reason: 'ще кланяються (0.5 с)');
    for (var i = 0; i < 8; i++) {
      b.update(0.02, moveDir: 1, block: false); // 0.56 с
    }
    expect(b.p.act, isNot(Act.bow), reason: 'повернулись у стійку');
    expect(b.p.x, 100, reason: 'ще 0.3 с рух заборонено');
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 1, block: false);
    }
    expect(b.p.x, greaterThan(100), reason: 'рух дозволено');
  });
}

void auditTests() {
  test('restartMatch скидає паузу колізії; удар під час паузи не приймається', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), collisionPause: 2)..p.x = 300..e.x = 350;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.hitFreeze, 2);
    b.p
      ..act = Act.idle
      ..timer = 0;
    b.playerAct(Act.kick);
    expect(b.p.act, Act.idle, reason: 'під час паузи колізії дія не приймається');
    b.restartMatch();
    expect(b.hitFreeze, 0);
  });
  test('колізія: точка перед тілом і на висоті удару', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.start(Act.sweep);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.collisionX, closeTo(350 - 14, 0.001), reason: 'перед тілом того, кого б\'ють');
    expect(b.collisionH, moves[Act.sweep]!.hitHeight);
    final c = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 400..e.x = 350;
    c.p.facing = -1;
    c.p.start(Act.punch);
    c.p.elapsed = 0.2;
    c.strike(c.p, c.e);
    expect(c.collisionX, closeTo(350 + 14, 0.001));
    expect(c.collisionH, moves[Act.punch]!.hitHeight);
  });
}

void reactionTests() {
  test('колізія показується до кадру реакції: ефект удару застосовується після паузи', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), collisionPause: 2)..p.x = 300..e.x = 350;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.hitFreeze, 2);
    expect(b.e.act, isNot(Act.hit), reason: 'у момент колізії реакції ще немає');
    expect(b.p.points, 0, reason: 'очки ще не нараховані');
    for (var i = 0; i < 50; i++) {
      b.update(0.02, moveDir: 0, block: false); // 1 с
    }
    expect(b.e.act, isNot(Act.hit));
    expect(b.p.points, 0);
    for (var i = 0; i < 55; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.e.act, Act.hit, reason: 'після паузи показано кадр реакції');
    expect(b.p.points, 0.5);
  });
  test('на дистанції, де зупиняється суперник (~85), дістають усі удари, крім апперкота', () {
    for (final e in moves.entries) {
      if (e.key == Act.uppercut || e.key == Act.jump) continue; // прижок — не удар
      expect(e.value.reach, greaterThanOrEqualTo(85), reason: e.key.name);
    }
  });
}

void zoneTests() {
  test('бали за зони: голова і пах 0.75, груди й живіт 0.5, рука і нога 0.25', () {
    expect(zonePoints, {Zone.head: 0.75, Zone.groin: 0.75, Zone.torso: 0.5, Zone.arm: 0.25, Zone.leg: 0.25});
  });
  test('зона за висотою і глибиною влучання', () {
    expect(zoneAt(120, 30), Zone.head);
    expect(zoneAt(95, 30), Zone.torso);
    expect(zoneAt(60, 30), Zone.groin);
    expect(zoneAt(30, 30), Zone.leg);
    expect(zoneAt(95, 3), Zone.arm, reason: 'зачепив лише передню руку');
    expect(zoneAt(120, 3), Zone.arm);
    expect(zoneAt(30, 3), Zone.leg, reason: 'нога лишається ногою');
    expect(zoneAt(60, 3), Zone.groin);
  });
  test('удари в зони: нога в голову, випад у пах, підсічка по ногах, рука в груди', () {
    double gain(Act a, double dist) {
      final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))
        ..p.x = 300
        ..e.x = 300 + dist;
      b.p.start(a);
      b.p.elapsed = 0.3;
      b.strike(b.p, b.e);
      return b.p.points;
    }
    expect(gain(Act.kick, 50), 0.75);
    expect(gain(Act.uppercut, 40), 0.75);
    expect(gain(Act.lunge, 60), 0.75);
    expect(gain(Act.punch, 50), 0.5);
    expect(gain(Act.sweep, 50), 0.25);
    expect(gain(Act.low, 50), 0.25);
    expect(gain(Act.punch, 87), 0.25, reason: 'на краю дальності — по руці');
    expect(gain(Act.kick, 80), 0.75, reason: 'на звичайній дистанції нога б\'є в голову');
  });
  test('політ ногою: висота стрибка підіймає удар у голову', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 360;
    b.playerAct(Act.flykick);
    b.p.elapsed = 0.15;
    b.strike(b.p, b.e);
    expect(b.lastZone, Zone.head);
    expect(b.p.points, 0.75);
  });
}

void levelTests() {
  test('рівні: сходинка 1.30 → 1.65 → 1.85/1.68; матч — до 5 раундів, перемога 3 раунди', () {
    expect(KarateGame.levels.length, 3);
    expect(KarateGame.levels[0].length, 1);
    expect(KarateGame.levels[0][0].diff, 1.30);
    expect(KarateGame.levels[0][0].skin, 'r');
    expect(KarateGame.levels[1].length, 1);
    expect(KarateGame.levels[1][0].diff, 1.65);
    expect(KarateGame.levels[1][0].skin, 'b');
    expect(KarateGame.levels[2].length, 2);
    expect(KarateGame.levels[2].map((e) => e.diff), [1.85, 1.68]);
    // складність зростає з рівнем
    final d = [for (final l in KarateGame.levels) l.first.diff];
    expect(d[0], lessThan(d[1]));
    expect(d[1], lessThan(d[2]));
    expect(KarateGame.levels[2][0].diff, greaterThan(KarateGame.levels[2][1].diff), reason: 'головний сильніший за фланкера');
    expect(KarateGame.levels[2].map((e) => e.skin).toSet(), {'r', 'b'});
    final b = Bout(enemySpecs: KarateGame.levels[2], rnd: Random(1));
    expect(b.roundsPerMatch, 3, reason: 'у матчі рівно 3 раунди');
    expect(Bout.pointsToWin, 3);
  });
  test('складність: швидкість ходьби суперника залежить від його множника', () {
    double moved(double diff) {
      final b = Bout(enemySpecs: [EnemySpec(Style.defensive, 'b', diff: diff)], rnd: Random(1))..p.x = 100..e.x = 700;
      b.update(1.0, moveDir: 0, block: false);
      return 700 - b.e.x;
    }
    expect(moved(1.2), closeTo(120 * 1.2, 1));
    expect(moved(1.5), closeTo(120 * 1.5, 1));
  });
  test('двоє суперників: обидва з\'являються праворуч і йдуть до гравця', () {
    final b = Bout(width: 900, enemySpecs: KarateGame.levels[2], rnd: Random(1));
    expect(b.enemies.length, 2);
    expect(b.enemies[0].x, closeTo(900 * (1 - respawnFrac), 0.001));
    expect(b.enemies[1].x, greaterThan(b.enemies[0].x), reason: 'другий ще правіше');
    expect(b.enemies[1].x, lessThanOrEqualTo(900 - edgeMargin));
    expect(b.enemies.every((e) => e.x > b.p.x), isTrue, reason: 'обидва праворуч від гравця');
    final d0 = (b.enemies[0].x - b.p.x).abs(), d1 = (b.enemies[1].x - b.p.x).abs();
    for (var i = 0; i < 20; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect((b.enemies[0].x - b.p.x).abs(), lessThan(d0));
    expect((b.enemies[1].x - b.p.x).abs(), lessThan(d1));
    expect(b.enemies.every((e) => e.facing == -1), isTrue);
    expect(b.enemies[1].laneDy, greaterThan(0), reason: 'другий малюється нижче, щоб не зливався з першим');
  });
  test('двоє суперників: їхні очки складаються; раунд на 3; гравець б\'є найближчого', () {
    final b = Bout(width: 900, enemySpecs: KarateGame.levels[2], dazedChance: 0, rnd: Random(1));
    b.p.x = 400;
    b.enemies[0].x = 470;
    b.enemies[1].x = 330;
    b.enemies[0].points = 1.25;
    b.enemies[1].points = 1.0;
    expect(b.ePoints, 2.25);
    b.enemies[0].points = 1.75;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.ePoints, 2.75);
    expect(b.pause, 0, reason: 'сума < 3: раунд триває');
    b.enemies[1].points = 1.25;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.pause, greaterThan(0), reason: 'сума ≥ 3: раунд закінчено');
    expect(b.p.act, Act.fall, reason: 'гравець падає: його б\'ють двоє');
    expect(b.e.rounds, 1);
    // гравець б'є найближчого
    final c = Bout(width: 900, enemySpecs: KarateGame.levels[2], dazedChance: 0, rnd: Random(1));
    c.p.x = 400;
    c.enemies[0].x = 800;
    c.enemies[1].x = 340;
    c.p.start(Act.kick);
    c.p.elapsed = 0.3;
    c.strike(c.p, c.nearest);
    expect(c.nearest, c.enemies[1]);
    expect(c.p.points, 0.75);
    expect(c.enemies[1].act, Act.hit);
    expect(c.enemies[0].act, isNot(Act.hit));
  });
  test('нокдаун на 1.5: сума очок обох суперників', () {
    final b = Bout(width: 900, enemySpecs: KarateGame.levels[2], dazedChance: 0, rnd: Random(1));
    b.p.x = 400;
    b.enemies[0].x = 450;
    b.enemies[1].x = 700;
    b.enemies[1].points = 1.0;
    b.enemies[0].start(Act.punch);
    b.enemies[0].elapsed = 0.2;
    b.strike(b.enemies[0], b.p);
    expect(b.ePoints, 1.5);
    expect(b.p.act, Act.fall, reason: 'сума очок суперників перетнула 1.5');
  });
  test('матч: нічия за раундами не дає перемоги (рівень повторюється)', () {
    final b = Bout(rnd: Random(1));
    b.p.points = 3;
    b.update(0.02, moveDir: 0, block: false); // гравець виграв раунд
    b.resetRound();
    b.pause = 0;
    b.e.points = 3;
    b.update(0.02, moveDir: 0, block: false); // комп'ютер виграв раунд
    b.resetRound();
    b.pause = 0;
    // третій раунд — нічия за таймером: матч закривається на 3-му раунді
    b.roundTime = 0.01;
    b.update(0.02, moveDir: 0, block: false);
    expect(b.matchOver, isTrue);
    expect(b.roundsPlayed, 3, reason: 'матч триває рівно 3 раунди');
    expect(b.p.rounds, 1);
    expect(b.e.rounds, 1);
    expect(b.playerWonMatch, isFalse);
    expect(b.msg, contains('НІЧИЯ'));
  });

  test('підсумок: бали вирішального раунду — 3:0, 3:1, 3:2', () {
    // 3:0 — нокаут без відповіді
    final a = Bout(rnd: Random(1));
    for (var r = 0; r < 3; r++) {
      a.p.points = 3;
      a.update(0.02, moveDir: 0, block: false);
      if (r < 2) {
        a.resetRound();
        a.pause = 0;
      }
    }
    expect(a.matchOver, isTrue);
    expect(a.roundsPlayed, 3);
    expect(a.p.rounds, 3);
    expect(a.e.rounds, 0);
    expect(a.decidingRound, (3.0, 0.0));

    // 3:1 — у суперника був 1 бал
    final b = Bout(rnd: Random(1));
    for (var r = 0; r < 3; r++) {
      b.p.points = 3;
      b.e.points = 1;
      b.update(0.02, moveDir: 0, block: false);
      if (r < 2) {
        b.resetRound();
        b.pause = 0;
      }
    }
    expect(b.matchOver, isTrue);
    expect(b.p.rounds, 3);
    expect(b.decidingRound, (3.0, 1.0));

    // 3:2 — у суперника було 2 бали
    final c = Bout(rnd: Random(1));
    for (var r = 0; r < 3; r++) {
      c.p.points = 3;
      c.e.points = 2;
      c.update(0.02, moveDir: 0, block: false);
      if (r < 2) {
        c.resetRound();
        c.pause = 0;
      }
    }
    expect(c.matchOver, isTrue);
    expect(c.p.rounds, 3);
    expect(c.decidingRound, (3.0, 2.0));
  });
}

void multiTests() {
  Bout two() => Bout(width: 900, enemySpecs: KarateGame.levels[2], dazedChance: 0, rnd: Random(1), readyTime: 0.4)
    ..p.x = 300
    ..enemies[0].x = 360
    ..enemies[1].x = 380
    ..ready = 0;

  test('двоє: збитий вибуває до кінця раунду, бій триває без зупинки з останнім', () {
    final b = two();
    b.p.points = 1.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.nearest);
    final down = b.enemies[0];
    expect(down.out, isTrue);
    expect(down.down, isTrue);
    b.update(0.02, moveDir: 0, block: false);
    expect(b.stopping, isFalse, reason: 'арбітр не зупиняє бій');
    expect(b.pause, 0, reason: 'раунд триває');
    for (var i = 0; i < 400; i++) {
      b.update(0.02, moveDir: 0, block: false); // 8 с
      expect(down.down, isTrue, reason: 'сидить до кінця раунду (t=${i * 0.02})');
    }
    expect(b.nearest, b.enemies[1], reason: 'гравець б\'є останнього');
    expect(b.enemies[1].out, isFalse);
  });

  test('двоє: раунд закінчується очками, збитий не встає, останній падає лицем донизу', () {
    final b = two();
    b.p.points = 1.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.nearest); // e0 вибуває
    b.p
      ..act = Act.idle
      ..timer = 0;
    b.p.points = 2.5;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.nearest); // удар по останньому
    b.update(0.02, moveDir: 0, block: false);
    expect(b.pause, greaterThan(0), reason: 'раунд закінчено: 3 очки');
    expect(b.p.rounds, 1);
    expect(b.enemies[1].act, Act.fall);
    expect(b.enemies[1].fallVariant, 1);
    expect(b.enemies[0].down, isTrue);
    for (var i = 0; i < 200; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.enemies[0].out, isFalse, reason: 'новий раунд: усі в строю');
    expect(b.enemies[0].down, isFalse);
  });

  test('двоє: якщо збито гравця, арбітр зупиняє бій, а вибулий суперник лишається збитим', () {
    final b = two();
    b.p.points = 1.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.nearest); // e0 вибув
    b.p
      ..act = Act.idle
      ..timer = 0;
    b.enemies[1].points = 1.0;
    b.enemies[1].start(Act.kick);
    b.enemies[1].elapsed = 0.3;
    b.enemies[1].x = 340;
    b.strike(b.enemies[1], b.p);
    expect(b.p.down, isTrue);
    b.update(0.02, moveDir: 0, block: false);
    expect(b.stopping, isTrue);
    var n = 0;
    while (!b.events.contains(Ev.fight) && n < 600) {
      b.update(0.02, moveDir: 0, block: false);
      n++;
    }
    for (var i = 0; i < 100; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.enemies[0].down, isTrue, reason: 'вибулий не встав після «Fight!»');
    expect(b.p.down, isFalse, reason: 'гравець піднявся');
  });

  test('один суперник: нокдаун, як і раніше, зупиняє бій', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.points = 1.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    expect(b.e.out, isFalse);
    b.update(0.02, moveDir: 0, block: false);
    expect(b.stopping, isTrue);
  });
}

void aiTests() {
  test('ШІ: удари лише ті, що дістають на цій відстані', () {
    for (final style in Style.values) {
      final ai = Ai(style, rnd: Random(5), diff: 1.5);
      final f = Fighter(600, -1);
      final seen = <Act>{};
      for (var i = 0; i < 600; i++) {
        final a = ai.decide(1.0, 90, f);
        if (a != null) seen.add(a);
      }
      expect(seen.contains(Act.uppercut), isFalse, reason: 'апперкот (65) не дістає на 90: ${style.name}');
      expect(seen.where((a) => moves[a] != null).every((a) => moves[a]!.reach >= 86), isTrue);
    }
    // зовсім далеко: нікого не дістати — немає дій, затримка не витрачається
    final ai = Ai(Style.aggressive, rnd: Random(5));
    final f = Fighter(600, -1);
    ai.cd = 0;
    expect(ai.decide(0.0, 400, f), isNull);
    expect(ai.cd, lessThanOrEqualTo(0));
  });

  test('ШІ: реакція на удар гравця росте зі складністю', () {
    double reacted(double diff) {
      var n = 0;
      const trials = 800;
      for (var s = 0; s < trials; s++) {
        final ai = Ai(Style.defensive, rnd: Random(s), diff: diff)..cd = 10;
        final p = Fighter(300, 1)..start(Act.kick);
        final me = Fighter(360, -1);
        final a = ai.decide(0.0, 60, me, player: p);
        if (a == Act.block || a == Act.roll || ai.retreat > 0) n++;
      }
      return n / trials;
    }
    final low = reacted(1.0), mid = reacted(1.5), high = reacted(2.0);
    expect(low, closeTo(0.25, 0.07));
    expect(mid, closeTo(0.425, 0.07));
    expect(high, closeTo(0.60, 0.07));
    expect(high, greaterThan(low));
  });

  test('ШІ: не реагує, якщо гравець не б\'є або вже влучив', () {
    final ai = Ai(Style.defensive, rnd: Random(1), diff: 2.0)..cd = 10;
    final me = Fighter(360, -1);
    final idle = Fighter(300, 1);
    for (var i = 0; i < 100; i++) {
      expect(ai.decide(0.0, 60, me, player: idle), isNull);
      ai.reactCd = 0;
    }
    final hit = Fighter(300, 1)..start(Act.kick);
    hit.dealt = true;
    for (var i = 0; i < 100; i++) {
      expect(ai.decide(0.0, 60, me, player: hit), isNull);
      ai.reactCd = 0;
    }
  });

  test('ШІ: від підсічки не блокує (блок її не зупиняє)', () {
    for (var s = 0; s < 300; s++) {
      final ai = Ai(Style.defensive, rnd: Random(s), diff: 2.0)..cd = 10;
      final p = Fighter(300, 1)..start(Act.sweep);
      final a = ai.decide(0.0, 60, Fighter(360, -1), player: p);
      expect(a, isNot(Act.block));
    }
  });

  test('ШІ: відступ і перекат реально рухають суперника від гравця', () {
    final b = Bout(width: 900, style: Style.trickster, dazedChance: 0, rnd: Random(1))..p.x = 300..e.x = 372;
    b.ai.retreat = 0.3;
    final x0 = b.e.x;
    for (var i = 0; i < 5; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.e.x, greaterThan(x0), reason: 'відходить праворуч, від гравця');
    expect(b.e.moving, isTrue);
    // перекат: невразливий і від гравця
    final c = Bout(width: 900, style: Style.trickster, dazedChance: 0, rnd: Random(1))..p.x = 300..e.x = 372;
    c.e.rollDir = 1;
    c.e.start(Act.roll);
    final cx0 = c.e.x;
    for (var i = 0; i < 10; i++) {
      c.update(0.02, moveDir: 0, block: false);
    }
    expect(c.e.x, greaterThan(cx0 + 20));
    c.p.start(Act.kick);
    c.p.elapsed = 0.3;
    c.e.act = Act.roll;
    c.strike(c.p, c.e);
    expect(c.p.points, 0, reason: 'у перекаті неушкоджуваний');
  });

  test('ШІ: на вищому рівні складності гравцю влучати складніше', () {
    // гравець б'є рукою з відстані; частка влучань падає, коли суперник реагує
    double hitRate(double diff) {
      var hits = 0;
      const trials = 300;
      for (var s = 0; s < trials; s++) {
        final b = Bout(width: 900, enemySpecs: [EnemySpec(Style.defensive, 'b', diff: diff)], dazedChance: 0, rnd: Random(s))
          ..p.x = 300
          ..e.x = 372
          ..ai.cd = 100;
        b.playerAct(Act.punch);
        for (var i = 0; i < 20 && b.p.points == 0; i++) {
          b.update(0.02, moveDir: 0, block: false);
        }
        if (b.p.points > 0) hits++;
      }
      return hits / trials;
    }
    final easy = hitRate(1.0), hard = hitRate(2.0);
    expect(hard, lessThan(easy), reason: 'легко $easy, важко $hard');
  });
  test('сидіти: удар у голову проходить над прихиленим, низький — дістає', () {
    final stand = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    stand.e.start(Act.uppercut);
    stand.e.elapsed = 0.25;
    stand.strike(stand.e, stand.p);
    expect(stand.e.points, 0.75, reason: 'стоячи: апперкот у голову');

    final duck = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    duck.p.crouching = true;
    duck.e.start(Act.uppercut);
    duck.e.elapsed = 0.25;
    duck.strike(duck.e, duck.p);
    expect(duck.e.points, 0, reason: 'прихилений ухиляється від удару в голову');

    duck.e.act = Act.idle;
    duck.e.elapsed = 0;
    duck.e.start(Act.sweep);
    duck.e.elapsed = 0.25;
    duck.strike(duck.e, duck.p);
    expect(duck.e.points, greaterThan(0), reason: 'низький удар прихилого не оминає');
  });

  test('прижок: підйом у повітря; удар під час стрибка — у повітря', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1));
    b.playerAct(Act.jump);
    expect(b.p.act, Act.jump);
    b.p.elapsed = 0.22;
    expect(b.p.lift, greaterThan(40), reason: 'стрибок піднімає бійця');
    b.playerAct(Act.kick);
    expect(b.p.act, Act.kick, reason: 'удар під час стрибка замінює стрибок');
    expect(b.p.air, isTrue);
    b.p.elapsed = 0.1;
    expect(b.p.lift, greaterThan(15), reason: 'удар у стрибку б’є з повітря');
  });

  test('прижок: повторне натискання не перезапускає стрибок', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1));
    b.playerAct(Act.jump);
    expect(b.p.act, Act.jump);
    b.p.elapsed = 0.1;
    b.playerAct(Act.jump);
    expect(b.p.elapsed, closeTo(0.1, 0.001), reason: 'стрибок не перезапускається');
    expect(b.p.act, Act.jump);
  });

  test('удар з розбігом: бійця летить уперед під час удару', () {
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1));
    b.playerAct(Act.kick, dash: true);
    expect(b.p.dashSpeed, greaterThan(0));
    final x0 = b.p.x;
    for (var i = 0; i < 10; i++) {
      b.update(0.02, moveDir: 0, block: false);
    }
    expect(b.p.x, greaterThan(x0 + 20), reason: 'розбіг зміщує бійця вперед');
  });

  test('фланкер: тримає дистанцію й частіше карає та підсікає', () {
    final press = Ai(Style.trickster, rnd: Random(1), diff: 1.6);
    final flank = Ai(Style.trickster, rnd: Random(1), diff: 1.6)..flank = true;
    expect(flank.spacing.$1, Ai.flankRange, reason: 'фланкер тримає ~100 px');
    expect(flank.spacing.$2, isTrue);
    expect(flank.punishChance, greaterThan(press.punishChance));
    expect(flank.antiBlockChance, greaterThan(press.antiBlockChance));
  });

  test('3-й рівень: тактика пари міняється щонорд', () {
    final b = Bout(width: 900, enemySpecs: KarateGame.levels[2], rnd: Random(1));
    expect(b.ais[0].flank, isFalse, reason: 'раунд 1: A тисне, B фланкує');
    expect(b.ais[1].flank, isTrue);
    b.roundsPlayed++; // кінець 1-го раунду
    b.resetRound();
    expect(b.ais[0].flank, isTrue, reason: 'раунд 2: ролі міняються');
    expect(b.ais[1].flank, isFalse);
    b.roundsPlayed++; // кінець 2-го раунду
    b.resetRound();
    expect(b.ais[0].flank, isFalse);
    expect(b.ais[1].flank, isFalse, reason: 'раунд 3: обидва тиснуть');
    b.roundsPlayed++; // кінець 3-го раунду
    b.resetRound();
    expect(b.ais[0].flank, isFalse);
    expect(b.ais[1].flank, isTrue, reason: 'раунд 4: цикл починається знову');
  });
}
