import 'package:fleather/fleather.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final platform in [TargetPlatform.android, TargetPlatform.iOS]) {
    testWidgets('a first touch on passive trailing text works on $platform',
        (tester) async {
      debugDefaultTargetPlatformOverride = platform;
      addTearDown(() => debugDefaultTargetPlatformOverride = null);
      final controller = FleatherController(
        document: ParchmentDocument.fromJson([
          {'insert': 'abc def\nnext\n'},
        ]),
      );
      addTearDown(controller.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: FleatherEditor(
            controller: controller,
            lineTrailingBuilder: (_) => const Text('answer'),
          ),
        ),
      ));

      await tester.tap(find.text('answer').first);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(controller.selection.baseOffset, 7);
    });
  }

  testWidgets('a macOS click on passive trailing text places the caret',
      (tester) async {
    debugDefaultTargetPlatformOverride = TargetPlatform.macOS;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': 'abc def\nnext\n'},
      ]),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FleatherEditor(
          controller: controller,
          lineTrailingBuilder: (_) => const Text('answer'),
        ),
      ),
    ));
    controller.updateSelection(const TextSelection.collapsed(offset: 9));
    await tester.pump();

    await tester.tapAt(tester.getCenter(find.text('answer').first),
        kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
    expect(controller.selection.baseOffset, 7);
  });

  for (final (input, attributes) in [
    ('سلام', {'direction': 'rtl'}),
    ('abc', {'alignment': 'right'}),
  ]) {
    testWidgets('trailing children use the free side for $attributes',
        (tester) async {
      final controller = FleatherController(
        document: ParchmentDocument.fromJson([
          {'insert': input},
          {'insert': '\n', 'attributes': attributes},
        ]),
      );
      addTearDown(controller.dispose);

      Future<Rect> glyphs(FleatherLineTrailingBuilder? builder) async {
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: FleatherEditor(
              controller: controller,
              lineTrailingBuilder: builder,
            ),
          ),
        ));
        final paragraph = tester.renderObject<RenderParagraph>(
            find.text(input, findRichText: true));
        return paragraph
            .getBoxesForSelection(TextSelection(
                baseOffset: 0, extentOffset: input.length))
            .single
            .toRect()
            .shift(paragraph.localToGlobal(Offset.zero));
      }

      final before = await glyphs(null);
      final after = await glyphs((_) => const Text('answer'));
      final answer = tester.getRect(find.text('answer'));
      expect(after, before);
      expect(answer.center.dy, closeTo(after.center.dy, 3));
      if (attributes.containsKey('direction')) {
        expect(answer.left, greaterThan(after.right));
      } else {
        expect(answer.right, lessThan(after.left));
      }
    });
  }

  testWidgets('intrinsic height includes a separate trailing row',
      (tester) async {
    const key = ValueKey('trailing');
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': 'abc def ghi\n'},
      ]),
    );
    addTearDown(controller.dispose);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 120,
            child: IntrinsicHeight(
              child: FleatherEditor(
                controller: controller,
                scrollable: false,
                lineTrailingBuilder: (_) =>
                    const SizedBox(key: key, width: 100, height: 30),
              ),
            ),
          ),
        ),
      ),
    ));

    final editor = tester.getRect(find.byType(FleatherEditor));
    final trailing = tester.getRect(find.byKey(key));
    expect(trailing.bottom, lessThanOrEqualTo(editor.bottom));
  });

  testWidgets('a trailing child taller than the text uses a separate row',
      (tester) async {
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': 'abc\nnext\n'},
      ]),
    );
    addTearDown(controller.dispose);
    const key = ValueKey('trailing');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FleatherEditor(
          controller: controller,
          lineTrailingBuilder: (line) => line.isFirst
              ? const SizedBox(
                  key: key,
                  height: 44,
                  child: Align(
                    alignment: Alignment.topCenter,
                    widthFactor: 1,
                    child: Text('answer', style: TextStyle(fontSize: 16)),
                  ),
                )
              : null,
        ),
      ),
    ));

    final text = find.text('abc', findRichText: true);
    expect(tester.getTopLeft(find.byKey(key)).dy, tester.getBottomLeft(text).dy);
    expect(tester.getBottomLeft(find.byKey(key)).dy,
        lessThan(tester.getTopLeft(find.text('next', findRichText: true)).dy));
  });

  testWidgets('a trailing child moves from the last text row to its own row',
      (tester) async {
    const input = 'abc def ghi jkl mno';
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': '$input\nnext\n'}
      ]),
    );
    addTearDown(controller.dispose);
    final widths = ValueNotifier(600.0);
    addTearDown(widths.dispose);
    var taps = 0;
    const key = ValueKey('trailing');

    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: ValueListenableBuilder<double>(
            valueListenable: widths,
            builder: (context, width, _) => SizedBox(
              width: width,
              child: FleatherEditor(
                controller: controller,
                lineTrailingBuilder: (line) => line.isFirst
                    ? GestureDetector(
                        onTap: () => taps++,
                        behavior: HitTestBehavior.opaque,
                        child: const SizedBox(key: key, width: 64, height: 12),
                      )
                    : null,
              ),
            ),
          ),
        ),
      ),
    ));

    final trailing = find.byKey(key);
    final text = find.text(input, findRichText: true);
    final next = find.text('next', findRichText: true);
    final paragraph = tester.renderObject<RenderParagraph>(text);
    Rect lastGlyph() => paragraph
        .getBoxesForSelection(
          const TextSelection(
              baseOffset: input.length - 1, extentOffset: input.length),
        )
        .last
        .toRect()
        .shift(paragraph.localToGlobal(Offset.zero));

    // The text stays on one row, leaving insufficient room after its end.
    widths.value = lastGlyph().right + 30;
    await tester.pump();
    expect(tester.getTopLeft(trailing).dy, greaterThan(lastGlyph().bottom));
    // Its own row starts where the text starts.
    expect(tester.getTopLeft(trailing).dx, tester.getTopLeft(text).dx);
    expect(tester.getBottomLeft(trailing).dy,
        lessThan(tester.getTopLeft(next).dy));
    await tester.tapAt(tester.getCenter(trailing), kind: PointerDeviceKind.mouse);
    expect(taps, 1);
    expect(controller.document.toPlainText(), '$input\nnext\n');

    // The same text now wraps. The trailing child fits on its final row.
    widths.value = 200;
    await tester.pump();
    expect(lastGlyph().top, greaterThan(tester.getTopLeft(text).dy + 12));
    expect(tester.getTopLeft(trailing).dx, greaterThan(lastGlyph().right));
    expect(tester.getCenter(trailing).dy, closeTo(lastGlyph().center.dy, 2));
  });

  testWidgets('RTL trailing children use the logical end in a block',
      (tester) async {
    const input = 'سلام';
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': input},
        {
          'insert': '\n',
          'attributes': {
            'block': 'quote',
            'direction': 'rtl',
            'alignment': 'right',
          },
        },
      ]),
    );
    addTearDown(controller.dispose);
    const key = ValueKey('trailing');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: FleatherEditor(
          controller: controller,
          lineTrailingBuilder: (_) => const Text('answer', key: key),
        ),
      ),
    ));

    final text = find.text(input, findRichText: true);
    final paragraph = tester.renderObject<RenderParagraph>(text);
    final glyphs = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: input.length),
    );
    final glyph =
        glyphs.single.toRect().shift(paragraph.localToGlobal(Offset.zero));
    final answer = tester.getRect(find.byKey(key));
    expect(answer.right, lessThan(glyph.left));
    expect(answer.center.dy, closeTo(glyph.center.dy, 3));
  });

  testWidgets('an RTL trailing child on its own row starts at the right',
      (tester) async {
    const input = 'سلام سلام سلام سلام';
    final controller = FleatherController(
      document: ParchmentDocument.fromJson([
        {'insert': input},
        {
          'insert': '\n',
          'attributes': {'direction': 'rtl', 'alignment': 'right'},
        },
      ]),
    );
    addTearDown(controller.dispose);
    const key = ValueKey('trailing');
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Align(
          alignment: Alignment.topLeft,
          child: SizedBox(
            width: 140,
            child: FleatherEditor(
              controller: controller,
              lineTrailingBuilder: (_) =>
                  const SizedBox(key: key, width: 120, height: 12),
            ),
          ),
        ),
      ),
    ));

    final text = find.text(input, findRichText: true);
    final answer = tester.getRect(find.byKey(key));
    expect(answer.top, greaterThanOrEqualTo(tester.getBottomLeft(text).dy));
    expect(answer.right, tester.getTopRight(text).dx);
  });
}
