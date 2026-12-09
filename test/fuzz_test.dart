import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart' show KarateGame;

/// Випадкове керування різними рівнями: перевіряє інваріанти й відсутність «зависань».
void main() {
  const attacks = [Act.punch, Act.lunge, Act.uppercut, Act.kick, Act.low, Act.sweep, Act.flykick, Act.roll];

  for (var level = 0; level < 3; level++) {
    for (var seed = 0; seed < 6; seed++) {
      test('fuzz: рівень ${level + 1}, seed $seed', () {
        final rnd = Random(seed * 31 + level);
        const width = 900.0;
        var b = Bout(width: width, enemySpecs: KarateGame.levels[level], rnd: Random(seed + 7), readyTime: 0.4);
        var moveDir = 0.0;
        var block = false;
        var nextInput = 0.0, nextAct = 0.0, t = 0.0;
        var stuckState = '';
        var stuckSince = 0.0;
        var matches = 0, rounds = 0;
        var lastRounds = 0;

        while (t < 2400 && matches < 4) {
          final dt = 0.005 + rnd.nextDouble() * 0.045; // від 5 до 50 мс, як нестабільний кадр
          t += dt;
          if (t >= nextInput) {
            moveDir = [-1.0, 0.0, 1.0][rnd.nextInt(3)];
            block = rnd.nextInt(5) == 0;
            nextInput = t + 0.1 + rnd.nextDouble() * 0.5;
          }
          if (t >= nextAct) {
            final a = attacks[rnd.nextInt(attacks.length)];
            b.playerAct(a, dir: rnd.nextBool() ? 1 : -1);
            nextAct = t + 0.05 + rnd.nextDouble() * 0.4;
          }
          b.update(dt, moveDir: moveDir, block: block);
          expect(b.events.length, lessThan(30), reason: 'події за кадр');
          b.events.clear();

          // ---- інваріанти ----
          for (final f in b.all) {
            expect(f.x.isFinite, isTrue, reason: 'x скінченний');
            expect(f.x, inInclusiveRange(edgeMargin - 1e-6, width - edgeMargin + 1e-6), reason: 'у межах арени (${f.skin} ${f.act.name})');
            expect(f.points, greaterThanOrEqualTo(0));
            expect(f.timer.isFinite && f.elapsed.isFinite, isTrue);
          }
          // двоє суперників можуть влучити в один кадр, тож очки на мить перевищують 3,
          // але щойно очок ≥ 3, раунд має бути завершений у цьому ж кадрі
          if (b.p.points >= Bout.pointsToWin || b.ePoints >= Bout.pointsToWin) {
            expect(b.pause > 0 || b.matchOver, isTrue, reason: 'очок ≥ 3, а раунд не завершено');
          }
          // потужний прийом DCE (×2) додає до 1,5 бала за один удар — звідси межа 3 + 1,6
          expect(b.p.points, lessThan(Bout.pointsToWin + 1.6), reason: 'очки гравця не безмежні');
          expect(b.ePoints, lessThan(Bout.pointsToWin + 1.6), reason: 'очки суперників не безмежні (до двох влучань за кадр)');
          expect(b.roundTime, lessThanOrEqualTo(Bout.roundLength));
          expect(b.roundsPlayed, lessThanOrEqualTo(b.roundsPerMatch));
          if (b.roundsPlayed != lastRounds) {
            // новий раунд завершено: після скидання не повинно лишатись збитих
            lastRounds = b.roundsPlayed;
            rounds++;
          }
          if (b.pause <= 0 && b.roundsPlayed < b.roundsPerMatch && !b.stopping && b.ready <= 0 && b.freeze <= 0 && b.hitFreeze <= 0) {
            // під час бою ніхто не може бути «вибулим» без причини, а вибулий має бути збитим
            for (final f in b.enemies) {
              if (f.out) expect(f.down, isTrue, reason: 'вибулий суперник лежить/сидить');
            }
          }

          // ---- пошук «зависань»: один і той самий стан занадто довго ----
          final state = 'pause:${b.pause > 0} stop:${b.stopping} ready:${b.ready > 0} freeze:${b.freeze > 0}';
          if (state != stuckState) {
            stuckState = state;
            stuckSince = t;
          }
          final isFight = !b.stopping && b.pause <= 0 && b.ready <= 0 && b.freeze <= 0;
          if (!isFight) {
            expect(t - stuckSince, lessThan(6), reason: 'стан «$state» триває надто довго');
          }

          if (b.matchOver && b.pause <= 0) {
            matches++;
            expect(b.roundsPlayed, b.roundsPerMatch, reason: 'матч триває рівно 3 раунди');
            expect(b.roundResults.length, b.roundsPlayed, reason: 'балів раундів стільки ж, скільки зіграно раундів');
            b = Bout(width: width, enemySpecs: KarateGame.levels[level], rnd: Random(seed + 7 + matches), readyTime: 0.4);
            lastRounds = 0;
          }
        }
        expect(matches, greaterThanOrEqualTo(2), reason: 'за 25 хв гри має завершитися кілька матчів (було $matches, раундів $rounds)');
      });
    }
  }
}
