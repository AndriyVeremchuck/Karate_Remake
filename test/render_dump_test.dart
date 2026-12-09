import 'dart:io';
import 'dart:ui' as ui;

import 'package:flame/extensions.dart' show Vector2;
import 'package:ford_karate_remake/combat.dart';
import 'package:ford_karate_remake/main.dart';
import 'package:flutter_test/flutter_test.dart';

/// Дамп кадрів гри в PNG — для візуальної перевірки рендера поза екраном.
/// Кадри пишуться в /tmp/kar (каталог можна змінити через KARATE_DUMP_DIR).
Future<void> dumpFrame(KarateGame g, String name) async {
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
  testWidgets('кадр з арбітром і щитом (DCE)', (tester) async {
    final game = KarateGame()..disableAudio = true;
    // runAsync: декодування зображень і toImage — справжній async, поза fake-async зоною тестів
    await tester.runAsync(() async {
      await game.onLoad();
      game.onGameResize(Vector2(1280, 720));
      for (var i = 0; i < 30; i++) {
        game.update(0.016);
      }
      await dumpFrame(game, 'frame_normal');

      // ідеальний блок: суперник б'є гравця, який блокує
      final b = game.bout;
      b.p.x = 300;
      b.e.x = 360;
      b.p.act = Act.block;
      b.e.start(Act.punch);
      b.e.elapsed = 0.2;
      b.strike(b.e, b.p);
      game.update(0.016); // подія обробляється в update → з'являється щит
      await dumpFrame(game, 'frame_sign');

      // потужний прийом озброєний: золоте сяйво навколо бійця
      b.dceArmed = true;
      game.update(0.016);
      await dumpFrame(game, 'frame_aura');

      // щит ще показується, але вже згасає
      for (var i = 0; i < 120; i++) {
        game.update(0.016);
      }
      await dumpFrame(game, 'frame_after');
    });
  });
}
