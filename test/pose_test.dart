import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flame/game.dart';
import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart';
import 'package:test/test.dart';

KarateGame loadGame() {
  final g = KarateGame();
  final j = jsonDecode(File('assets/sprites/atlas.json').readAsStringSync()) as Map<String, dynamic>;
  for (final f in j['frames'] as List) {
    g.meta[f['i'] as int] = f as Map<String, dynamic>;
  }
  for (final e in (j['animations'] as Map<String, dynamic>).entries) {
    g.anims[e.key] = List<int>.from(e.value as List);
  }
  return g;
}

void main() {
  test('після нокдауну кадр суперника змінюється', () {
    final g = loadGame();
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    final before = g.frameFor(b.e);
    b.p.points = 1.0;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    final seen = <String>[];
    for (var i = 0; i < 90; i++) {
      b.update(0.02, moveDir: 0, block: false);
      seen.add('${b.e.act.name}:${g.frameFor(b.e)}');
    }
    final uniq = seen.toSet().toList();
    // ignore: avoid_print
    print('до: idle:$before, далі: ${uniq.join(' ')}');
    expect(uniq.any((s) => s.startsWith('fall')), isTrue);
    expect(uniq.where((s) => s.startsWith('fall')).map((s) => s.split(':')[1]).toSet().length, greaterThan(1));
  });

  test('останній нокдаун: кадри змінюються під час паузи', () {
    final g = loadGame();
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    b.p.points = Bout.pointsToWin - 0.25;
    b.p.start(Act.kick);
    b.p.elapsed = 0.3;
    b.strike(b.p, b.e);
    final seen = <String>[];
    for (var i = 0; i < 100; i++) {
      b.update(0.02, moveDir: 0, block: false);
      seen.add('${b.e.act.name}:${g.frameFor(b.e)}');
    }
    // ignore: avoid_print
    print('останній: ${seen.toSet().join(' ')}');
    expect(seen.toSet().length, greaterThan(2));
  });

  test('влучання: поза суперника помітно змінюється (кадр удару, не стійка)', () {
    final g = loadGame();
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1))..p.x = 300..e.x = 350;
    final stand = g.frameFor(b.e);
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    expect(b.e.act, Act.hit);
    final hit = g.frameFor(b.e);
    expect(hit, 40);
    expect(hit, isNot(stand));
  });

  test('ходьба: цикл кадрів 0–3, стійка нерухома (кадр 0)', () {
    final g = loadGame();
    expect(g.anims['walk'], [0, 1, 2, 3]);
    expect(g.anims['idle'], [0]);
    final f = Fighter(300, 1)..moving = true;
    final seen = <int>{};
    for (var i = 0; i < 8; i++) {
      f.walkPhase = i.toDouble();
      seen.add(g.frameFor(f));
    }
    expect(seen, {0, 1, 2, 3});
    f.moving = false;
    expect(g.frameFor(f), 0);
  });

  test('колізія: точка на кінчику кінцівки того, хто вдарив', () {
    final g = loadGame();
    g.onGameResize(Vector2(900, 500));
    final b = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), width: 900, collisionPause: 2)..p.x = 300..e.x = 380;
    g.bout = b;
    b.p.start(Act.punch);
    b.p.elapsed = 0.2;
    b.strike(b.p, b.e);
    final pt = g.collisionPoint()!;
    expect(pt.dx, greaterThan(b.p.x + 40), reason: 'кулак попереду бійця');
    expect(pt.dx, lessThan(b.p.x + 120));
    expect(pt.dy, lessThan(g.floorY));
    expect(pt.dy, greaterThan(g.floorY - 140), reason: 'у межах зросту');
    final c = Bout(dazedChance: 0, style: Style.defensive, rnd: Random(1), width: 900, collisionPause: 2)..p.x = 500..e.x = 420;
    c.p.facing = -1;
    g.bout = c;
    c.p.start(Act.punch);
    c.p.elapsed = 0.2;
    c.strike(c.p, c.e);
    expect(g.collisionPoint()!.dx, lessThan(c.p.x - 40), reason: 'дзеркально, коли дивиться ліворуч');
  });
}
