import 'dart:io';
import 'dart:ui' as ui;

import 'package:flame/extensions.dart' show Vector2;
import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart';
import 'package:flutter_test/flutter_test.dart';

/// Дамп HUD-кадрів у PNG: кружки раундів, баннер «РАУНД N», підсумок матчу 2:1,
/// зірки над бійцем і позиція рефері на 1-му рівні.
Future<void> dump(KarateGame g, String name) async {
  const w = 1280, h = 720;
  final rec = ui.PictureRecorder();
  final canvas = ui.Canvas(rec);
  g.render(canvas);
  final pic = rec.endRecording();
  final img = await pic.toImage(w, h);
  final bytes = await img.toByteData(format: ui.ImageByteFormat.png);
  final dir = Platform.environment['KARATE_DUMP_DIR'] ?? '/tmp/kar';
  final f = File('$dir/$name.png');
  await f.parent.create(recursive: true);
  await f.writeAsBytes(bytes!.buffer.asUint8List());
  img.dispose();
  pic.dispose();
}

void main() {
  testWidgets('HUD: раунди, баннер, підсумок, зірки, рефері', (tester) async {
    final game = KarateGame()..disableAudio = true;
    await tester.runAsync(() async {
      await game.onLoad();
      game.onGameResize(Vector2(1280, 720));
      for (var i = 0; i < 30; i++) {
        game.update(0.016);
      }

      // 1) баннер «РАУНД 1» на початку
      game.roundBanner = 'РАУНД 1';
      game.roundBannerTimer = 1.0;
      game.update(0.016);
      await dump(game, 'hud_round1');

      // 2) рахунок раундів 2:1 — кружки ліворуч/праворуч від таймера (по 3 з кожного боку)
      game.roundBannerTimer = 0;
      game.bout.p.rounds = 2;
      game.bout.e.rounds = 1;
      game.update(0.016);
      await dump(game, 'hud_rounds_21');

      // 3) підсумок матчу: велике «3 : 2» (бали вирішального раунду) і «РАУНДИ 2 : 1»
      game.bout.matchOver = true;
      game.bout.msg = 'ПЕРЕМОГА В МАТЧІ!';
      game.bout.roundResults
        ..clear()
        ..add((3.0, 0.0))
        ..add((1.0, 3.0))
        ..add((3.0, 2.0));
      game.matchResultTimer = 2.8;
      game.update(0.016);
      await dump(game, 'hud_result_32');

      // 4) зірки над приголомшеним суперником (рівень 1: рефері на 10% вище)
      game.matchResultTimer = 0;
      game.bout.matchOver = false;
      game.bout.e.act = Act.dazed;
      game.bout.e.elapsed = 0.4;
      game.update(0.016);
      await dump(game, 'hud_stars');

      // 5) 2-й рівень: рефері стоїть на землі (піднімання лише на 1-му)
      game.level = 1;
      game.startFight();
      for (var i = 0; i < 30; i++) {
        game.update(0.016);
      }
      await dump(game, 'hud_level2_ref');

      // 6) «сидіти» та «прижок»: пози бійця
      game.level = 0;
      game.bout.p.crouching = true;
      game.update(0.016);
      await dump(game, 'hud_crouch');
      game.bout.p.crouching = false;
      game.bout.p
        ..start(Act.jump)
        ..elapsed = 0.2;
      game.update(0.016);
      await dump(game, 'hud_jump');
    });
  });
}
