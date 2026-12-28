// Render the actual mobile widget with a deterministic playback clock.
import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:aunim/core/widgets/companion_avatar.dart';
import 'package:aunim/services/avatar_speech.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('export listening and speaking frames', (tester) async {
    final folder = Directory(Platform.environment['AVATAR_FRAMES']!);
    folder.createSync(recursive: true);
    final cues = AvatarCueTrack.parse(
      jsonDecode(
        File('../../tools/companion_avatar/example/hello.json')
            .readAsStringSync(),
      ),
    )!;
    final mouth = ValueNotifier(restingMouth);
    final state = ValueNotifier(AvatarState.listening);
    final key = GlobalKey();
    await tester.pumpWidget(
      MaterialApp(
        home: Center(
          child: RepaintBoundary(
            key: key,
            child: ColoredBox(
              color: const Color(0xfff4f2e9),
              child: ValueListenableBuilder(
                valueListenable: state,
                builder: (_, value, _) =>
                    CompanionAvatar(size: 400, state: value, mouth: mouth),
              ),
            ),
          ),
        ),
      ),
    );
    final face = find.descendant(
      of: find.byType(CompanionAvatar),
      matching: find.byType(CustomPaint),
    );
    for (var tries = 0; tries < 100 && face.evaluate().isEmpty; tries++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    expect(tester.takeException(), isNull);
    expect(face, findsOneWidget);
    for (int i = 0; i < 150; i++) {
      final ms = i * 40 - 1800;
      state.value = ms < 0 || ms >= 1880
          ? AvatarState.listening
          : AvatarState.speaking;
      mouth.value = cues.at(Duration(milliseconds: ms));
      await tester.pump(const Duration(milliseconds: 40));
      final boundary =
          key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      await tester.runAsync(() async {
        final frame = await boundary.toImage();
        final png = await frame.toByteData(format: ui.ImageByteFormat.png);
        await File('${folder.path}/${i.toString().padLeft(3, "0")}.png')
            .writeAsBytes(png!.buffer.asUint8List());
        frame.dispose();
      });
    }
    await tester.pumpWidget(const SizedBox.shrink());
    mouth.dispose();
    state.dispose();
  });
}
