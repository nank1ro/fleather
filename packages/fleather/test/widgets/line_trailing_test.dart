import 'package:fleather/fleather.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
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
    expect(tester.getTopRight(trailing).dx, widths.value);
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
          'attributes': {'block': 'quote', 'direction': 'rtl'},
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
}
