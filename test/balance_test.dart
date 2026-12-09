import 'dart:math';

import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart' show KarateGame;
import 'package:flutter/foundation.dart' show debugPrint;
import 'package:test/test.dart';

/// Бот-гравець: підходить, б'є раз на 0,45 с, іноді блокує.
Bout playBot(int level, int seed, {bool passive = false}) {
  final b = Bout(width: 900, enemySpecs: KarateGame.levels[level], rnd: Random(seed + level * 100), dceRnd: Random(seed));
  var t = 0.0;
  var i = 0;
  while (!b.matchOver && t < 600) {
    final dt = 0.02;
    t += dt;
    i++;
    final target = b.nearest;
    final dir = target.x > b.p.x ? 1.0 : -1.0;
    final dist = (target.x - b.p.x).abs();
    final block = !passive && (b.p.act == Act.hit || i % 11 == 0);
    b.update(dt, moveDir: (passive || block) ? 0 : dir, block: block);
    if (!passive && !b.p.busy && dist < 85 && i % 22 == 0) {
      b.playerAct([Act.punch, Act.kick, Act.lunge][i % 3]);
    }
    if (b.pause > 0) b.pause = 0.01;
  }
  return b;
}

/// Скільки матчів виграв бот-гравець на рівні (детерміновано: фіксовані зерна).
int botWins(int level, {int trials = 60}) {
  var wins = 0;
  for (var s = 0; s < trials; s++) {
    final b = playBot(level, s);
    if (b.p.rounds > b.e.rounds) wins++;
  }
  return wins;
}

void main() {
  test('баланс: кожен рівень важчий за попередній (шанси бота-гравця падають)', () {
    final w1 = botWins(0), w2 = botWins(1), w3 = botWins(2);
    debugPrint('шанси бота: рівень 1 — $w1/60, рівень 2 — $w2/60, рівень 3 — $w3/60');
    expect(w1, greaterThan(w2 + 3), reason: 'рівень 2 має бути важчим за 1-й');
    expect(w2, greaterThan(w3 + 3), reason: 'рівень 3 має бути важчим за 2-й');
  });
}