import 'dart:math';

import 'package:ford_karate_remake/combat.dart';
import 'package:test/test.dart';

/// Бой без ШІ-випадковості: окремий генератор для DCE, щоб результат був передбачуваним.
Bout make({double dceChance = 0, Random? dceRnd}) =>
    Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), dceChance: dceChance, dceRnd: dceRnd ?? Random(7));

/// Скидає суперника в початковий стан (щоб можна було бити ще раз).
void resetEnemy(Bout b) {
  b.e
    ..act = Act.idle
    ..timer = 0
    ..dealt = false
    ..elapsed = 0;
}

/// Суперник б'є гравця, який блокує: ідеальний блок.
void perfectBlock(Bout b) {
  b.p.x = 300;
  b.e.x = 350;
  b.p.act = Act.block;
  resetEnemy(b);
  b.e.start(Act.punch);
  b.e.elapsed = 0.2;
  b.strike(b.e, b.p);
}

void main() {
  test('ідеальний блок гравця вмикає Ev.bonus', () {
    final b = make();
    perfectBlock(b);
    expect(b.events, contains(Ev.blocked));
    expect(b.events, contains(Ev.bonus));
  });

  test('блок суперника бонусу не дає', () {
    final b = make()..p.x = 300..e.x = 350;
    b.e.act = Act.block;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.events, contains(Ev.blocked));
    expect(b.events, isNot(contains(Ev.bonus)));
  });

  test('базовий шанс 0%: без ідеального блоку DCE не буває', () {
    final b = make();
    b.p.x = 300;
    b.e.x = 350;
    resetEnemy(b);
    b.e.start(Act.punch);
    b.e.elapsed = 0.2;
    b.strike(b.e, b.p); // гравець не блокує — звичайне влучання
    expect(b.events, isNot(contains(Ev.bonus)));
    expect(b.events, isNot(contains(Ev.dce)));
  });

  test('потужний прийом дається за ідеальний блок і лише один за раунд', () {
    final b = make(dceChance: 1.0);
    perfectBlock(b);
    expect(b.dceArmed, isTrue);
    expect(b.events, contains(Ev.dce));

    b.events.clear();
    perfectBlock(b); // другий ідеальний блок у тому ж раунді
    expect(b.events, isNot(contains(Ev.dce)));
    expect(b.events, contains(Ev.bonus));
  });

  test('потужний прийом подвоює очки й проходить крізь блок', () {
    final b = make(dceChance: 1.0);
    perfectBlock(b);
    expect(b.dceArmed, isTrue);

    b.p.x = 300;
    b.e.x = 350;
    b.e.act = Act.block;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.p.points, 1.0, reason: 'удар у груди 0.5, потужний прийом ×2');
    expect(b.dceArmed, isFalse, reason: 'прийом витрачено');
    expect(b.events, contains(Ev.dceHit));
  });

  test('заряд і потужний прийом скидаються на початку раунду', () {
    final b = make(dceChance: 1.0);
    perfectBlock(b);
    expect(b.dceArmed, isTrue);
    b.resetRound();
    expect(b.dceArmed, isFalse);
    expect(b.dceFired, isFalse);
  });

  test('потужний прийом не дістає суперника: базова йоговища не змінюється', () {
    final b = make(dceChance: 1.0);
    perfectBlock(b);
    b.p.x = 300;
    b.e.x = 350;
    b.p.act = Act.idle; // гравець уже не блокує
    resetEnemy(b);
    b.e.start(Act.punch);
    b.e.elapsed = 0.2;
    b.strike(b.e, b.p);
    expect(b.e.points, 0.5, reason: 'звичайний удар суперника — без подвоєння');
  });

  test('вплив травм на поведінку: поранений суперник захищається гірше', () {
    final ai = Ai(Style.aggressive, rnd: Random(1), diff: 1.5);
    final f = Fighter(100, -1);
    final healthy = ai.reactChanceFor(f);
    f.points = 1.0; // поранений
    final hurt = ai.reactChanceFor(f);
    expect(hurt, lessThan(healthy));
    expect(hurt, closeTo(healthy * 0.7, 1e-9));
  });
}
