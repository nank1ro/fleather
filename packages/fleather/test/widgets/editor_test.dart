import 'package:fleather/fleather.dart';
import 'package:fleather/src/services/spell_check_suggestions_toolbar.dart';
import 'package:fleather/src/widgets/checkbox.dart';
import 'package:fleather/src/widgets/keyboard_listener.dart';
import 'package:fleather/src/widgets/system_context_menu.dart';
import 'package:fleather/src/widgets/text_selection.dart';
import 'package:cupertino_ui/cupertino_ui.dart' hide SystemContextMenu;
import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart' hide SystemContextMenu;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../testing.dart';

class _MappedPasteClipboard extends PlainTextClipboardManager {
  _MappedPasteClipboard(this.data, this.deletion);

  final FleatherClipboardData data;
  final Delta deletion;

  @override
  Future<void> readForPaste(
    TextSelection selection,
    ApplyClipboardPaste apply,
  ) async {
    apply(data, selection, deletion: deletion);
  }
}

class _KeepSelectedText extends DeleteRule {
  const _KeepSelectedText();

  @override
  Delta apply(Delta document, int index, int length) => Delta();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('$RawEditor', () {
    testWidgets('sends the supplied composing range with updated text',
        (tester) async {
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(Delta()..insert('2\n')),
        autofocus: true,
      );
      await editor.pump();
      await editor.updateSelection(base: 1, extent: 1);
      final raw = tester.state<RawEditorState>(find.byType(RawEditor));
      raw.updateEditingValueWithDeltas([
        const TextEditingDeltaInsertion(
          oldText: '2\n',
          textInserted: 'ni',
          insertionOffset: 1,
          selection: TextSelection.collapsed(offset: 3),
          composing: TextRange(start: 1, end: 3),
        ),
      ]);

      // Compose directly so the editor has not sent a controller update yet.
      editor.document.compose(Delta()..insert('A\n'), ChangeSource.remote);
      const shifted = TextRange(start: 3, end: 5);
      raw.updateRemoteValueIfNeeded(composing: shifted);
      expect(raw.currentTextEditingValue?.text, 'A\n2ni\n');
      expect(raw.currentTextEditingValue?.composing, shifted);
      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Scrolls to reveal the cursor when keyboard pops up',
        (tester) async {
      final delta = Delta();
      for (int i = 0; i < 20; i++) {
        delta.insert('Test\n');
      }
      final controller =
          FleatherController(document: ParchmentDocument.fromDelta(delta));
      final editor = MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(child: FleatherEditor(controller: controller)),
            ],
          ),
        ),
      );
      await tester.pumpWidget(editor);
      await tester.tapAt(
          tester.getBottomRight(find.byType(RawEditor)) - const Offset(1, 1));
      await tester.pumpAndSettle();
      final renderEditor =
          tester.state<EditorState>(find.byType(RawEditor)).renderEditor;
      final endpoint =
          renderEditor.getEndpointsForSelection(renderEditor.selection);
      expect(
          tester.getRect(find.byType(FleatherEditor)).contains(
              renderEditor.localToGlobal(endpoint[0].point) +
                  renderEditor.paintOffset),
          isTrue);
      tester.view.viewInsets = const FakeViewPadding(bottom: 200);
      await tester.pump();
      expect(
          tester.getRect(find.byType(FleatherEditor)).contains(
              renderEditor.localToGlobal(endpoint[0].point) +
                  renderEditor.paintOffset),
          isTrue);
      tester.view.viewInsets = FakeViewPadding.zero;
    });

    testWidgets('can skip scheduling or running a caret reveal',
        (tester) async {
      final document = ParchmentDocument.fromDelta(
          Delta()..insert(List.filled(30, 'Test\n').join()));
      final controller = FleatherController(document: document);
      final scrollController = ScrollController();
      addTearDown(controller.dispose);
      addTearDown(scrollController.dispose);
      var skipCaretReveal = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 100,
            child: FleatherEditor(
              controller: controller,
              scrollController: scrollController,
              autofocus: true,
              skipCaretReveal: () => skipCaretReveal,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      final end = TextSelection.collapsed(offset: document.length - 1);

      skipCaretReveal = true;
      controller.updateSelection(end);
      skipCaretReveal = false;
      await tester.pumpAndSettle();
      expect(scrollController.offset, 0,
          reason: 'the skipped change should not schedule a reveal');

      controller.updateSelection(end);
      skipCaretReveal = true;
      await tester.pumpAndSettle();
      expect(scrollController.offset, 0,
          reason: 'the queued reveal should check the hook again');

      skipCaretReveal = false;
      controller.updateSelection(end);
      await tester.pumpAndSettle();
      expect(scrollController.offset, greaterThan(0));
    });

    testWidgets('cancels the active caret reveal at its current scroll offset',
        (tester) async {
      final document = ParchmentDocument.fromDelta(
          Delta()..insert(List.filled(30, 'Test\n').join()));
      final controller = FleatherController(document: document);
      final scrollController = ScrollController();
      final key = GlobalKey<EditorState>();
      addTearDown(controller.dispose);
      addTearDown(scrollController.dispose);
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: SizedBox(
            height: 100,
            child: FleatherEditor(
              editorKey: key,
              controller: controller,
              scrollController: scrollController,
              autofocus: true,
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
      controller.updateSelection(
          TextSelection.collapsed(offset: document.length - 1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 16));
      await tester.pump(const Duration(milliseconds: 30));
      final offset = scrollController.offset;
      expect(offset, greaterThan(0));
      expect(offset, lessThan(scrollController.position.maxScrollExtent));

      key.currentState!.cancelCaretReveal();
      await tester.pumpAndSettle();
      expect(scrollController.offset, offset);
    });

    // Sentry NOTES-CALCULATOR-EM: the selection overlay's scroll update asked
    // for the endpoints of a range ending in a line that had no render box
    // yet, right after an edit, and `extentChild!` threw.
    testWidgets('endpoints of a selection ahead of the render tree',
        (tester) async {
      final controller = FleatherController(
          document: ParchmentDocument.fromJson([
        {'insert': 'one\ntwo\n'}
      ]));
      await tester.pumpWidget(MaterialApp(
          home: Scaffold(body: FleatherEditor(controller: controller))));
      final renderEditor =
          tester.state<EditorState>(find.byType(RawEditor)).renderEditor;

      // The document gains a line; the render tree catches up next frame.
      controller.document.insert(7, '\nthree');

      for (final selection in const [
        TextSelection(baseOffset: 1, extentOffset: 10),
        TextSelection(baseOffset: 9, extentOffset: 11),
      ]) {
        expect(renderEditor.getEndpointsForSelection(selection), hasLength(1),
            reason: '$selection');
      }
    });

    group('Cursor offset to text position', () {
      MaterialApp widgetWithPadding(
          FleatherController controller, EdgeInsetsGeometry padding) {
        final editor = MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                FleatherToolbar.basic(controller: controller),
                Divider(height: 1, thickness: 1, color: Colors.grey.shade200),
                Expanded(
                  child: FleatherEditor(
                    controller: controller,
                    padding: padding,
                  ),
                ),
              ],
            ),
          ),
        );
        return editor;
      }

      testWidgets('Cursor offset to text position', (tester) async {
        final delta = Delta()..insert('Super\n');
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        final editor =
            widgetWithPadding(controller, EdgeInsets.only(left: 20, right: 16));
        await tester.pumpWidget(editor);
        final renderEditor =
            tester.state<EditorState>(find.byType(RawEditor)).renderEditor;
        final curserCenter =
            renderEditor.getLocalRectForCaret(TextPosition(offset: 5)).center;
        final position = renderEditor
            .getPositionForOffset(renderEditor.localToGlobal(curserCenter));
        expect(position.offset, 5);
      });

      testWidgets('Directional padding - Cursor offset to text position',
          (tester) async {
        final delta = Delta()..insert('Super\n');
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        MaterialApp editor = widgetWithPadding(
            controller, EdgeInsetsDirectional.only(start: 20, end: 16));
        await tester.pumpWidget(editor);
        final renderEditor =
            tester.state<EditorState>(find.byType(RawEditor)).renderEditor;
        final curserCenter =
            renderEditor.getLocalRectForCaret(TextPosition(offset: 5)).center;
        final position = renderEditor
            .getPositionForOffset(renderEditor.localToGlobal(curserCenter));
        expect(position.offset, 5);
      });
    });

    testWidgets(
        'Scrolls to reveal the bottom end of cursor when keyboard pops up and cursor is bigger than screen',
        (tester) async {
      final delta = Delta()
        ..insert('Test\n')
        ..insert(EmbeddableObject('image', inline: false))
        ..insert('\n');
      final controller =
          FleatherController(document: ParchmentDocument.fromDelta(delta));
      final embedHeight =
          (tester.view.physicalSize / tester.view.devicePixelRatio).height *
              1.5;
      final editor = MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: FleatherEditor(
                  controller: controller,
                  embedBuilder: (context, node) => SizedBox(
                    width: 100,
                    height: embedHeight,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(editor);
      await tester.tapAt(
          tester.getBottomRight(find.byType(RawEditor)) - const Offset(1, 1));
      await tester.pumpAndSettle();

      final renderEditor =
          tester.state<EditorState>(find.byType(RawEditor)).renderEditor;
      var scrollOffset = -renderEditor.paintOffset.dy;
      tester.view.viewInsets = const FakeViewPadding(bottom: 20);
      await tester.pump();
      expect(-renderEditor.paintOffset.dy > scrollOffset, isTrue);
      scrollOffset = -renderEditor.paintOffset.dy;
      tester.view.viewInsets = const FakeViewPadding(bottom: 40);
      await tester.pump();
      expect(-renderEditor.paintOffset.dy > scrollOffset, isTrue);
      tester.view.viewInsets = FakeViewPadding.zero;
    });

    testWidgets('Allows children to capture events when scrolled',
        (tester) async {
      Delta generateDelta({required bool withBoxChecked}) {
        var delta = Delta();
        List.generate(20, (_) => delta.insert('Test\n'));
        return delta
          ..insert('\n')
          ..insert('some check box')
          ..insert('\n', {'block': 'cl', 'checked': withBoxChecked});
      }

      final delta = generateDelta(withBoxChecked: false);
      final controller =
          FleatherController(document: ParchmentDocument.fromDelta(delta));
      final embedHeight =
          (tester.view.physicalSize / tester.view.devicePixelRatio).height *
              1.5;
      final scrollController = ScrollController();
      final editor = MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              Expanded(
                child: FleatherEditor(
                  controller: controller,
                  scrollController: scrollController,
                  embedBuilder: (context, node) => SizedBox(
                    width: 100,
                    height: embedHeight,
                  ),
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(editor);
      final renderEditor =
          tester.state<EditorState>(find.byType(RawEditor)).renderEditor;
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final checkBox = find.byType(FleatherCheckbox);
      expect(checkBox, findsOneWidget);
      await tester.tapAt(tester.getCenter(checkBox) + renderEditor.paintOffset);
      await tester.pumpAndSettle();
      tester.binding.scheduleWarmUpFrame();
      await tester.pumpAndSettle();
      expect(
          controller.document.toDelta(), generateDelta(withBoxChecked: true));
    });

    testWidgets('Keep selectiontoolbar with editor bounds', (tester) async {
      final delta = Delta();
      for (int i = 0; i < 30; i++) {
        delta.insert('Test\n');
      }
      final scrollController = ScrollController();
      final controller =
          FleatherController(document: ParchmentDocument.fromDelta(delta));
      final editor = MaterialApp(
        home: Scaffold(
          body: Column(
            children: [
              const SizedBox(width: 300, height: 150),
              Expanded(
                child: FleatherEditor(
                  controller: controller,
                  scrollController: scrollController,
                ),
              ),
            ],
          ),
        ),
      );
      await tester.pumpWidget(editor);
      // Double tap to show toolbar
      await tester.tapAt(
          tester.getTopLeft(find.byType(RawEditor)) + const Offset(1, 1));
      await tester.tapAt(
          tester.getTopLeft(find.byType(RawEditor)) + const Offset(1, 1));
      await tester.pumpAndSettle();
      expect(find.byType(TextSelectionToolbar), findsOneWidget);
      // Scroll extent is > 500, toolbar position should be around -400 if not
      // capped
      scrollController.jumpTo(scrollController.position.maxScrollExtent);
      await tester.pumpAndSettle();
      final renderToolbarTextButton =
          tester.renderObject(find.byType(TextSelectionToolbarTextButton).first)
              as RenderBox;
      final toolbarTop = renderToolbarTextButton.localToGlobal(Offset.zero);
      expect(toolbarTop.dy, greaterThan(90));
    });

    group('FleatherTheme', () {
      testWidgets('allows merging attribute theme data', (tester) async {
        var delta = Delta()
          ..insert(
            'Website',
            ParchmentAttribute.link.fromString('https://github.com').toJson(),
          )
          ..insert('\n');
        var doc = ParchmentDocument.fromDelta(delta);
        final BuildContext context = tester.element(find.byType(Container));
        var theme = FleatherThemeData.fallback(context)
            .copyWith(link: const TextStyle(color: Colors.red));
        var editor =
            EditorSandBox(tester: tester, document: doc, fleatherTheme: theme);
        await editor.pumpAndTap();
        // await tester.pumpAndSettle();
        final p = tester.widget(find.byType(RichText).first) as RichText;
        final text = p.text as TextSpan;
        expect(text.children!.first.style!.color, Colors.red);
      });

      Future<void> testStrutUsage(WidgetTester tester, Delta delta) async {
        var doc = ParchmentDocument.fromDelta(delta);
        final strutStyle = StrutStyle(
          leading: 0.2,
          height: 1.0,
          forceStrutHeight: true,
        );
        final BuildContext context = tester.element(find.byType(Container));
        var editor = EditorSandBox(
            tester: tester,
            document: doc,
            fleatherTheme: FleatherThemeData.fallback(context).copyWith(
              strutStyle: strutStyle,
            ));
        await editor.pumpAndTap();
        final p = tester.widget(find.byType(RichText).first) as RichText;
        expect(p.strutStyle?.leading, strutStyle.leading);
        expect(p.strutStyle?.height, strutStyle.height);
        expect(p.strutStyle?.forceStrutHeight, strutStyle.forceStrutHeight);
      }

      testWidgets('plain text uses StrutStyle', (tester) async {
        await testStrutUsage(tester, Delta()..insert('Hello world\n'));
      });

      testWidgets('numbers in lists  uses StrutStyle', (tester) async {
        await testStrutUsage(
            tester,
            Delta()
              ..insert('Hello world')
              ..insert('\n', {'block': 'ol'}));
      });

      testWidgets('bullets in lists  uses StrutStyle', (tester) async {
        await testStrutUsage(
            tester,
            Delta()
              ..insert('Hello world')
              ..insert('\n', {'block': 'ul'}));
      });
    });

    testWidgets('changes to controller does not request keyboard',
        (tester) async {
      final editor = EditorSandBox(tester: tester);
      await editor.pump();
      await editor.updateSelection(base: 0, extent: 3);
      await tester.pump();
      expect(editor.focusNode.hasFocus, false);
    });

    testWidgets('collapses selection when unfocused', (tester) async {
      final editor = EditorSandBox(tester: tester, autofocus: true);
      await editor.pumpAndTap();
      await editor.updateSelection(base: 0, extent: 3);
      // expect(editor.findSelectionHandle(), findsNWidgets(2));
      await editor.unfocus();
      // expect(editor.findSelectionHandle(), findsNothing);
      expect(editor.selection, const TextSelection.collapsed(offset: 3));
    }, skip: true);

    testWidgets('toggle enabled state', (tester) async {
      final editor = EditorSandBox(tester: tester);
      await editor.pumpAndTap();
      await editor.updateSelection(base: 0, extent: 3);
      await editor.disable();
      final widget = tester.widget<FleatherField>(find.byType(FleatherField));
      expect(widget.readOnly, true);
    });

    testWidgets(
        'Selection handles are disposed when selection overlay disposed',
        (tester) async {
      final focusNode = FocusNode();
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(Delta()..insert('Text\n')),
        focusNode: focusNode,
      );
      await editor.pump();
      await tester.tapAt(
          tester.getTopLeft(find.byType(RawEditor)) + const Offset(15, 5));
      focusNode.unfocus();
      await tester.pumpAndSettle();
      expect(editor.findSelectionHandles(), findsNothing);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('Selection handle is hidden when editor is read-only',
        (tester) async {
      final editor = EditorSandBox(
          tester: tester,
          document: ParchmentDocument.fromDelta(Delta()..insert('Text\n')));
      await editor.pump();
      await editor.disable();
      await tester.tapAt(
          tester.getTopLeft(find.byType(RawEditor)) + const Offset(15, 5));
      await tester.pumpAndSettle();
      final handle = tester.widget(editor.findSelectionHandles().first)
          as SelectionHandleOverlay;
      expect(handle.visibility?.value, false);
    }, variant: TargetPlatformVariant.only(TargetPlatform.android));

    testWidgets('ability to paste upon long press on an empty document',
        (tester) async {
      // if Clipboard not initialize (status 'unknown'), an shrunken toolbar appears
      prepareClipboard();

      final editor = EditorSandBox(
          tester: tester, document: ParchmentDocument(), autofocus: true);
      await editor.pump();

      expect(find.text('Paste'), findsNothing);
      await tester.longPress(find.byType(FleatherEditor));
      await tester.pump();
      // Given current toolbar implementation in Flutter no other choice
      // than to search for "Paste" text
      final finder = find.text('Paste');
      expect(finder, findsOneWidget);
      await tester.tap(finder);
      // account for throttling of history update
      await tester.pumpAndSettle(throttleDuration);
      expect(editor.document.toPlainText(), '$clipboardText\n');
    });

    testWidgets('Uses system context menu on iOS if supported', (tester) async {
      // if Clipboard not initialize (status 'unknown'), an shrunken toolbar appears
      prepareClipboard();

      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument(),
        autofocus: true,
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(supportsShowingSystemContextMenu: true),
          child: child!,
        ),
      );
      await editor.pump();

      expect(find.text('Paste'), findsNothing);
      await tester.longPress(find.byType(FleatherEditor));
      await tester.pump();

      expect(find.byType(SystemContextMenu), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
        'Does not use system context menu on iOS when editor is read-only',
        (tester) async {
      // if Clipboard not initialize (status 'unknown'), an shrunken toolbar appears
      prepareClipboard();

      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument(),
        autofocus: true,
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(supportsShowingSystemContextMenu: true),
          child: child!,
        ),
      );
      await editor.pump();
      await editor.disable();

      expect(find.text('Paste'), findsNothing);
      await tester.longPress(find.byType(FleatherEditor));
      await tester.pump();

      expect(find.byType(SystemContextMenu), findsNothing);
      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

    testWidgets(
        'Uses adaptive context menu if platform is not iOS or is iOS but system context menu is not supported',
        (tester) async {
      // if Clipboard not initialize (status 'unknown'), an shrunken toolbar appears
      prepareClipboard();

      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument(),
        autofocus: true,
        appBuilder: (context, child) => MediaQuery(
          data: MediaQuery.of(context)
              .copyWith(supportsShowingSystemContextMenu: false),
          child: child!,
        ),
      );
      await editor.pump();

      expect(find.text('Paste'), findsNothing);
      await tester.longPress(find.byType(FleatherEditor));
      await tester.pump();

      expect(find.byType(AdaptiveTextSelectionToolbar), findsOneWidget);
    }, variant: TargetPlatformVariant.all());

    testWidgets('ability to paste upon double-tap on an empty document',
        (tester) async {
      // if Clipboard not initialize (status 'unknown'), an shrunken toolbar appears
      prepareClipboard();
      final editor = EditorSandBox(
          tester: tester, document: ParchmentDocument(), autofocus: true);
      await editor.pump();
      expect(find.text('Paste'), findsNothing);
      await tester.tap(find.byType(FleatherEditor));
      await tester.tap(find.byType(FleatherEditor));
      await tester.pump();
      final finder = find.text('Paste');
      expect(finder, findsOneWidget);
      await tester.tap(finder);
      // account for throttling of history update
      await tester.pumpAndSettle(throttleDuration);
      expect(editor.document.toPlainText(), '$clipboardText\n');
    });

    testWidgets('creating editor without focusNode does not throw _CastError',
        (tester) async {
      final widget =
          MaterialApp(home: FleatherEditor(controller: FleatherController()));
      await tester.pumpWidget(widget);
      // Fails if thrown
    });

    group('TextWidthBasis', () {
      testWidgets('shrink editor to content size in read only', (tester) async {
        final editor = EditorSandBox(
          useField: false,
          tester: tester,
          document: ParchmentDocument.fromJson([
            {'insert': 'something written\n'},
            {'insert': 'some other thing\n'},
            {'insert': 'on last thing\n'},
            {
              'insert': '\n',
              'attributes': {'block': 'ul'}
            }
          ]),
          autofocus: true,
          // Scrollable forces expansion of editor
          scrollable: false,
          readOnly: true,
          // We don't want to enable selection interactions
          // (will cause error if not scrollable)
          enableSelectionInteraction: false,
          // We don't want to show cursor
          // (will cause error if not scrollable)
          showCursor: false,
          textWidthBasis: TextWidthBasis.longestLine,
        );
        await editor.pump();
        final state = tester.state<RawEditorState>(find.byType(RawEditor));
        final longestLine =
            state.renderEditor.childAtPosition(TextPosition(offset: 1));
        expect(state.renderEditor.size.width.toInt(),
            equals(longestLine.size.width.toInt()));
      });

      testWidgets(
          'expands editor in edition mode, regardless of textWidthBasis',
          (tester) async {
        final editor = EditorSandBox(
          useField: false,
          tester: tester,
          document: ParchmentDocument.fromJson([
            {'insert': 'a\n'}
          ]),
          autofocus: true,
          readOnly: false,
          textWidthBasis: TextWidthBasis.longestLine,
        );
        await editor.pump();
        final state = tester.state<RawEditorState>(find.byType(RawEditor));
        expect(state.renderEditor.size.width,
            MediaQuery.of(state.context).size.width);
      });
    });

    testWidgets('Copy intent sends data to clipboard manager', (tester) async {
      prepareClipboard();
      FleatherClipboardData? sentData;
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Test Text\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => throw UnimplementedError(),
          setData: (data) async => sentData = data,
        ),
      );
      await editor.pump();
      final RawEditorState state =
          tester.state<RawEditorState>(find.byType(RawEditor));
      await editor.updateSelection(base: 3, extent: 6);
      state.showToolbar(createIfNull: true);
      await tester.pump();
      final finder = find.text('Copy');
      await tester.tap(finder);
      await tester.pumpAndSettle(throttleDuration);
      expect(sentData?.plainText, 't T');
      expect(sentData?.delta, Delta()..insert('t T'));
    });

    testWidgets(
        'Copy sends correct data to clipboard manager when selection extents are inverted',
        (tester) async {
      prepareClipboard();
      FleatherClipboardData? sentData;
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Test Text\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => throw UnimplementedError(),
          setData: (data) async => sentData = data,
        ),
      );
      await editor.pump();
      final RawEditorState state =
          tester.state<RawEditorState>(find.byType(RawEditor));
      await editor.updateSelection(base: 6, extent: 3);
      state.showToolbar(createIfNull: true);
      await tester.pump();
      final finder = find.text('Copy');
      await tester.tap(finder);
      await tester.pumpAndSettle(throttleDuration);
      expect(sentData?.plainText, 't T');
      expect(sentData?.delta, Delta()..insert('t T'));
    });

    testWidgets('Cut intent sends data to clipboard manager', (tester) async {
      prepareClipboard();
      FleatherClipboardData? sentData;
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Test Text\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => throw UnimplementedError(),
          setData: (data) async => sentData = data,
        ),
      );
      await editor.pump();
      final RawEditorState state =
          tester.state<RawEditorState>(find.byType(RawEditor));
      await editor.updateSelection(base: 3, extent: 6);
      state.showToolbar(createIfNull: true);
      await tester.pump();
      final finder = find.text('Cut');
      await tester.tap(finder);
      await tester.pumpAndSettle(throttleDuration);
      expect(sentData?.plainText, 't T');
      expect(sentData?.delta, Delta()..insert('t T'));
      expect(editor.selection, const TextSelection.collapsed(offset: 3));
    });

    testWidgets('Paste intent gets data from clipboard manager',
        (tester) async {
      prepareClipboard();
      var data = FleatherClipboardData(plainText: 'Test');
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument(),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(data),
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(editor.document.toPlainText(), 'Test\n');

      data = FleatherClipboardData(
        plainText: 'Delta takes precedence to plainText',
        delta: Delta()..insert('Text', {'b': true}),
      );

      await sendPasteIntent(tester);
      expect(
          editor.document.toDelta(),
          Delta()
            ..insert('Test')
            ..insert('Text', {'b': true})
            ..insert('\n'));

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Paste updates selection correctly', (tester) async {
      prepareClipboard();
      var data = FleatherClipboardData(plainText: 'Test');
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Hello World!\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(data),
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();
      await editor.updateSelection(base: 6, extent: 11);

      await sendPasteIntent(tester);
      expect(editor.document.toPlainText(), 'Hello Test!\n');
      expect(editor.selection, const TextSelection.collapsed(offset: 10));

      data = FleatherClipboardData(
        delta: Delta()..insert('Text', {'b': true}),
      );

      await editor.updateSelection(base: 6, extent: 10);
      await sendPasteIntent(tester);

      expect(editor.document.toPlainText(), 'Hello Text!\n');
      expect(editor.selection, const TextSelection.collapsed(offset: 10));

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Paste clamps a stale selection when the document shrinks during the '
        'clipboard await (Sentry NOTES-CALCULATOR-A0 / -CW)', (tester) async {
      prepareClipboard();
      final data = FleatherClipboardData(plainText: 'X');
      late final EditorSandBox editor;
      editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Hello World!\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          // The clipboard round-trip is async; simulate a concurrent compose
          // (the real undo/buffer-sync path goes through the controller) that
          // shrinks the document *during* the await. The controller re-clamps
          // its own selection to the shorter document, but `pasteText` already
          // captured the pre-shrink selection into a local before the await.
          getData: () {
            editor.controller.compose(Delta()..delete(11),
                source: ChangeSource.history); // 'Hello World!\n' -> '!\n'
            return Future.value(data);
          },
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();
      // Select "World" (offsets 6..11) — valid against the original length 13.
      await editor.updateSelection(base: 6, extent: 11);

      // Before the fix, the stale retain(6)/delete(5) composes out of bounds
      // on the now length-2 document and throws (parchment's ContainerNode
      // .insert assertion), tearing the node tree. After the fix the offsets
      // are clamped to the document end so the paste lands safely, and the
      // caret is derived from the paste delta (not the moved controller
      // selection) so it ends up after the pasted 'X'.
      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);
      expect(editor.document.toPlainText(), '!X\n');
      expect(editor.selection, const TextSelection.collapsed(offset: 2));

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Paste over a backward (reversed) selection does not crash',
        (tester) async {
      prepareClipboard();
      final data = FleatherClipboardData(plainText: 'X');
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {'insert': 'Hello World!\n'}
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(data),
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();
      // Backward drag-select "World": base 11 > extent 6. Without normalizing
      // the order, delete(extent - base) is negative and trips Delta.delete's
      // `count >= 0` assertion.
      await editor.updateSelection(base: 11, extent: 6);

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);
      expect(editor.document.toPlainText(), 'Hello X!\n');
      expect(editor.selection, const TextSelection.collapsed(offset: 7));

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Paste of multi-line markdown converts a leading heading marker and '
        'does not leak the block style to the last pasted line (bug 1b)',
        (tester) async {
      prepareClipboard();
      final data = FleatherClipboardData(plainText: '## Title\nbody');
      final editor = EditorSandBox(
        tester: tester,
        // Mirrors the app's default empty first line, which always carries
        // a heading attribute.
        document: ParchmentDocument.fromJson([
          {
            'insert': '\n',
            'attributes': {'heading': 1}
          }
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(data),
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(editor.document.toPlainText(), 'Title\nbody\n');
      // The "## " marker must be converted to a real h2 heading on the
      // FIRST pasted line, not left as literal text and not leaked onto the
      // second line.
      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('Title')
          ..insert('\n', {'heading': 2})
          ..insert('body')
          ..insert('\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Paste of plain multi-line text does not leak the target line\'s '
        'block style to the last pasted line', (tester) async {
      prepareClipboard();
      final data = FleatherClipboardData(plainText: 'line1\nline2');
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson([
          {
            'insert': '\n',
            'attributes': {'heading': 1}
          }
        ]),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(data),
          setData: (_) => throw UnimplementedError(),
        ),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(editor.document.toPlainText(), 'line1\nline2\n');
      // The original line's heading style must stay on the FIRST pasted
      // line; the last pasted line must be a plain paragraph.
      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('line1')
          ..insert('\n', {'heading': 1})
          ..insert('line2')
          ..insert('\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    // Rich (delta) paste: the clipboard delta is a *slice* of a document, so
    // it can never carry the source document's final '\n'. Composing it raw
    // merged the trailing segment into the target line and let it inherit the
    // target's block style. These tests pin the line-by-line replay.
    EditorSandBox richPasteSandbox(
      WidgetTester tester, {
      required List<dynamic> document,
      required Delta clip,
    }) {
      prepareClipboard();
      return EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromJson(document),
        autofocus: true,
        clipboardManager: FleatherCustomClipboardManager(
          getData: () => Future.value(FleatherClipboardData(delta: clip)),
          setData: (_) => throw UnimplementedError(),
        ),
      );
    }

    testWidgets(
        'Rich paste of a slice does not leak the target line style onto the '
        'trailing unterminated segment', (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {
            'insert': '\n',
            'attributes': {'heading': 1}
          }
        ],
        clip: Delta()
          ..insert('Header')
          ..insert('\n', {'heading': 2})
          ..insert('100 + 200'),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('Header')
          ..insert('\n', {'heading': 2})
          ..insert('100 + 200')
          ..insert('\n'),
      );
      expect(editor.selection, const TextSelection.collapsed(offset: 16));

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Rich paste preserves each pasted line\'s heading level',
        (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': '\n'}
        ],
        clip: Delta()
          ..insert('One')
          ..insert('\n', {'heading': 1})
          ..insert('Two')
          ..insert('\n')
          ..insert('Three')
          ..insert('\n', {'heading': 2}),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('One')
          ..insert('\n', {'heading': 1})
          ..insert('Two')
          ..insert('\n')
          ..insert('Three')
          ..insert('\n', {'heading': 2})
          ..insert('\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Rich paste preserves inline attributes', (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': '\n'}
        ],
        clip: Delta()
          ..insert('plain ')
          ..insert('bold', {'b': true})
          ..insert(' ')
          ..insert('italic', {'i': true, 'u': true}),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('plain ')
          ..insert('bold', {'b': true})
          ..insert(' ')
          ..insert('italic', {'i': true, 'u': true})
          ..insert('\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Rich paste mid-line does not hoist the clip line style onto the '
        'target line\'s existing prefix', (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': 'abcdef\n'}
        ],
        clip: Delta()
          ..insert('Title')
          ..insert('\n', {'heading': 2})
          ..insert('x'),
      );
      await editor.pump();
      await editor.updateSelection(base: 3, extent: 3);

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()..insert('abcTitle\nxdef\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Rich paste repairs line style at the mapped insertion',
        (tester) async {
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(
          Delta()
            ..insert('0123456789abc')
            ..insert('\n', {'heading': 1}),
        ),
        autofocus: true,
        clipboardManager: _MappedPasteClipboard(
          FleatherClipboardData(
            delta: Delta()
              ..insert('x')
              ..insert('\n', {'heading': 2}),
          ),
          Delta()..delete(12),
        ),
      );
      await editor.pump();
      await editor.updateSelection(base: 13, extent: 13);

      await sendPasteIntent(tester);
      expect(
        editor.document.collectStyle(0, 0).get(ParchmentAttribute.heading),
        ParchmentAttribute.h1,
      );
      expect(editor.document.toPlainText(), 'cx\n\n');
      expect(editor.controller.selection.extentOffset, 3);

      await tester.pumpAndSettle(throttleDuration);
    });

    for (final rich in [true, false]) {
      testWidgets('Mapped paste keeps the prefix heading (rich: $rich)',
          (tester) async {
        final editor = EditorSandBox(
          tester: tester,
          document: ParchmentDocument.fromDelta(
            Delta()
              ..insert('Title')
              ..insert('\n', {'heading': 1})
              ..insert('body\n'),
          ),
          autofocus: true,
          clipboardManager: _MappedPasteClipboard(
            rich
                ? FleatherClipboardData(delta: Delta()..insert('x\ny'))
                : FleatherClipboardData(plainText: 'x'),
            Delta()
              ..retain(rich ? 2 : 5)
              ..delete(rich ? 6 : 3),
          ),
        );
        await editor.pump();
        final start = rich ? 2 : 5;
        await editor.updateSelection(base: start, extent: start);

        await sendPasteIntent(tester);
        expect(
          editor.document.collectStyle(0, 0).get(ParchmentAttribute.heading),
          ParchmentAttribute.h1,
        );
        expect(editor.document.toPlainText(),
            rich ? 'Tix\nydy\n' : 'Titlexdy\n');
        await tester.pumpAndSettle(throttleDuration);
      });
    }

    testWidgets('Mapped rich paste keeps a plain remainder after a list item',
        (tester) async {
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(
          Delta()
            ..insert('Item')
            ..insert('\n', {'block': 'ul'})
            ..insert('body\n'),
        ),
        autofocus: true,
        clipboardManager: _MappedPasteClipboard(
          FleatherClipboardData(delta: Delta()..insert('x\ny')),
          Delta()
            ..retain(4)
            ..delete(2),
        ),
      );
      await editor.pump();
      await editor.updateSelection(base: 4, extent: 4);

      await sendPasteIntent(tester);
      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('Itemx')
          ..insert('\n', {'block': 'ul'})
          ..insert('yody\n'),
      );
      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Mapped plain paste uses the document delete rules',
        (tester) async {
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(
          Delta()..insert('Memo\n'),
          heuristics: ParchmentHeuristics(
            formatRules: ParchmentHeuristics.fallback.formatRules,
            insertRules: ParchmentHeuristics.fallback.insertRules,
            deleteRules: const [_KeepSelectedText()],
          ),
        ),
        autofocus: true,
        clipboardManager: _MappedPasteClipboard(
          FleatherClipboardData(plainText: 'X'),
          Delta()
            ..retain(1)
            ..delete(2),
        ),
      );
      await editor.pump();
      await editor.updateSelection(base: 1, extent: 1);

      await sendPasteIntent(tester);
      expect(editor.document.toPlainText(), 'MXemo\n');
      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Mapped paste with no deletion keeps pending inline styles',
        (tester) async {
      final editor = EditorSandBox(
        tester: tester,
        document: ParchmentDocument.fromDelta(Delta()..insert('Memo\n')),
        autofocus: true,
        clipboardManager: _MappedPasteClipboard(
          FleatherClipboardData(plainText: 'X'),
          Delta(),
        ),
      );
      await editor.pump();
      await editor.updateSelection(base: 4, extent: 4);
      editor.controller.formatSelection(ParchmentAttribute.bold);

      await sendPasteIntent(tester);
      expect(
        editor.document.collectStyle(4, 1).contains(ParchmentAttribute.bold),
        isTrue,
      );
      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Rich paste at the start of a non-empty line takes over the clip line '
        'style', (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': 'abcdef\n'}
        ],
        clip: Delta()
          ..insert('Title')
          ..insert('\n', {'heading': 2}),
      );
      await editor.pump();
      await editor.updateSelection(base: 0, extent: 0);

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('Title')
          ..insert('\n', {'heading': 2})
          ..insert('abcdef\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Rich paste replaces a non-collapsed selection',
        (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': 'Hello World!\n'}
        ],
        clip: Delta()
          ..insert('a')
          ..insert('\n', {'heading': 3})
          ..insert('b'),
      );
      await editor.pump();
      await editor.updateSelection(base: 6, extent: 11);

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()..insert('Hello a\nb!\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets('Rich paste is byte-faithful and does not run autoformats',
        (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': '\n'}
        ],
        clip: Delta()
          ..insert('rate 5**2**')
          ..insert('\n')
          ..insert('next line here'),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()..insert('rate 5**2**\nnext line here\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    testWidgets(
        'Rich paste of a lone-space op does not trigger markdown '
        'line shortcuts', (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': '\n'}
        ],
        clip: Delta()
          ..insert('-', {'b': true})
          ..insert(' ')
          ..insert('item', {'b': true}),
      );
      await editor.pump();

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('-', {'b': true})
          ..insert(' ')
          ..insert('item', {'b': true})
          ..insert('\n'),
      );

      await tester.pumpAndSettle(throttleDuration);
    });

    // Note: the clip carries the '\n' that terminates the line the block embed
    // was copied from — a block embed cannot share a line with text, and a
    // single `compose` applies no insert rules to force one in. Pasting a
    // bare block embed mid-line therefore still yields an invalid line; that
    // is a pre-existing limitation of the compose path, not something the
    // slice fixups change.
    testWidgets('Rich paste of a block embed preserves document order',
        (tester) async {
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': 'abcdef\n'}
        ],
        clip: Delta()
          ..insert('\n')
          ..insert(BlockEmbed.horizontalRule.toJson())
          ..insert('\n')
          ..insert('after'),
      );
      await editor.pump();
      await editor.updateSelection(base: 3, extent: 3);

      await sendPasteIntent(tester);
      expect(tester.takeException(), isNull);

      expect(
        editor.document.toDelta(),
        Delta()
          ..insert('abc\n')
          ..insert(BlockEmbed.horizontalRule.toJson())
          ..insert('\nafterdef\n'),
      );
      expect(editor.selection, const TextSelection.collapsed(offset: 11));

      await tester.pumpAndSettle(throttleDuration);
    });

    group('Rich paste into a line with an answer override', () {
      final document = [
        {'insert': 'Intro\nTotal'},
        {
          'insert': '\n',
          'attributes': {'nc-answer': 'A'}
        },
        {'insert': 'Tail\n'},
      ];
      final annotatedClip = Delta()
        ..insert('x')
        ..insert('\n', {'nc-answer': 'B'})
        ..insert('y');

      Future<EditorSandBox> paste(WidgetTester tester, int offset,
          {Delta? clip}) async {
        final editor = richPasteSandbox(tester,
            document: document, clip: clip ?? annotatedClip);
        await editor.pump();
        await editor.updateSelection(base: offset, extent: offset);
        await sendPasteIntent(tester);
        expect(tester.takeException(), isNull);
        return editor;
      }

      testWidgets('at the start', (tester) async {
        final editor = await paste(tester, 6);
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'x', 'yTotal [A]', 'Tail']);
        await tester.pumpAndSettle(throttleDuration);
      });

      testWidgets('in the middle', (tester) async {
        final editor = await paste(tester, 9);
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'Totx', 'yal [A]', 'Tail']);
        await tester.pumpAndSettle(throttleDuration);
      });

      testWidgets('at the end', (tester) async {
        final editor = await paste(tester, 11);
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'Totalx [A]', 'y', 'Tail']);
        await tester.pumpAndSettle(throttleDuration);
      });

      testWidgets('at the end, with a clip without overrides', (tester) async {
        final editor =
            await paste(tester, 11, clip: Delta()..insert('x\ny\nz'));
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'Totalx [A]', 'y', 'z', 'Tail']);
        await tester.pumpAndSettle(throttleDuration);
      });

      testWidgets('is undone and redone as one step', (tester) async {
        final editor = await paste(tester, 9);
        await tester.pumpAndSettle(throttleDuration);

        editor.controller.undo();
        await tester.pump();
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'Total [A]', 'Tail']);

        editor.controller.redo();
        await tester.pump();
        expect(answerLines(editor.document.toDelta()),
            ['Intro', 'Totx', 'yal [A]', 'Tail']);
        await tester.pumpAndSettle(throttleDuration);
      });
    });

    testWidgets('Rich paste of a large clip is not quadratic', (tester) async {
      final clip = Delta();
      for (var i = 0; i < 300; i++) {
        clip
          ..insert('line $i ')
          ..insert('bold', {'b': true})
          ..insert(' tail')
          ..insert('\n', i.isEven ? {'heading': 2} : null);
      }
      final editor = richPasteSandbox(
        tester,
        document: [
          {'insert': '\n'}
        ],
        clip: clip,
      );
      await editor.pump();

      final stopwatch = Stopwatch()..start();
      await sendPasteIntent(tester);
      stopwatch.stop();
      expect(tester.takeException(), isNull);

      expect(editor.document.toPlainText().split('\n').length, 302);
      expect(stopwatch.elapsed, lessThan(const Duration(seconds: 2)));

      await tester.pumpAndSettle(throttleDuration);
    });

    group('Text selection', () {
      testWidgets('disabled selection interaction disables associated gestures',
          (tester) async {
        final editor =
            EditorSandBox(tester: tester, enableSelectionInteraction: false);
        await editor.pump();
        expect(find.byType(TextSelectionGestureDetector), findsNothing);
      });

      testWidgets('hides toolbar and selection handles when text changed',
          (tester) async {
        const delta = TextEditingDeltaInsertion(
          oldText: 'Add ',
          textInserted: 'Test',
          insertionOffset: 0,
          selection: TextSelection.collapsed(offset: 0),
          composing: TextRange.empty,
        );
        final editor = EditorSandBox(tester: tester);
        await editor.pump();
        await tester.longPressAt(const Offset(20, 20));
        tester.binding.scheduleWarmUpFrame();
        await tester.pump();
        expect(editor.findSelectionHandles(), findsNWidgets(2));
        expect(find.byType(TextSelectionToolbar), findsOneWidget);
        final state = tester.state(find.byType(RawEditor)) as RawEditorState;
        state.updateEditingValueWithDeltas([delta]);
        await tester.pump(throttleDuration);
        expect(editor.findSelectionHandles(), findsNothing);
        expect(find.byType(TextSelectionToolbar), findsNothing);
      });

      testWidgets(
          'Secondary tap opens toolbar and selects the word on mac/iOS when not focused or tap was different than selection',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pump();
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 4,
                affinity: TextAffinity.upstream));
        expect(find.byType(CupertinoTextSelectionToolbar), findsOneWidget);
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) +
                const Offset(10, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 4,
                affinity: TextAffinity.upstream));
        expect(find.byType(CupertinoTextSelectionToolbar), findsOneWidget);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets(
          'Secondary tap opens toolbar and selection is collapsed on mac/iOS when focused or tap position was the same as selection',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pump();
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 4,
                affinity: TextAffinity.upstream));
        expect(
            find.byType(CupertinoDesktopTextSelectionToolbar), findsOneWidget);
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kPrimaryMouseButton);
        await tester.pump();
        expect(find.byType(CupertinoDesktopTextSelectionToolbar), findsNothing);
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 0, affinity: TextAffinity.downstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets(
          'Secondary tap toggles toolbar on platforms other than mac/iOS',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pump();
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) +
                const Offset(10, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 1, affinity: TextAffinity.upstream));
        expect(find.byType(DesktopTextSelectionToolbar), findsOneWidget);
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) +
                const Offset(10, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(find.byType(DesktopTextSelectionToolbar), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets(
          'Shift tap selects from beginning when unfocused on macOS/iOS',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor = EditorSandBox(
            tester: tester,
            document: document,
            focusNode: FocusNode(canRequestFocus: false));
        await editor.pump();
        await editor.updateSelection(base: 1, extent: 1);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
        await tester.tapAt(tester.getTopRight(find.byType(FleatherEditor)) +
            const Offset(-1, 1));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 4,
                affinity: TextAffinity.upstream));
      },
          variant: const TargetPlatformVariant(
              {TargetPlatform.iOS, TargetPlatform.macOS}));

      testWidgets(
          'Shift tap selects from current selection when focused on macOS/iOS',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await editor.updateSelection(base: 1, extent: 1);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
        await tester.tapAt(tester.getBottomRight(find.byType(FleatherEditor)) -
            const Offset(1, 1));
        await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 1,
                extentOffset: 4,
                affinity: TextAffinity.upstream));
      },
          variant: const TargetPlatformVariant(
              {TargetPlatform.macOS, TargetPlatform.iOS}));

      testWidgets('Mouse drag updates selection', (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pump();
        final gesture = await tester.startGesture(
          tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(10, 1),
          pointer: tester.nextPointer,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 1, affinity: TextAffinity.upstream));
        await gesture.moveBy(const Offset(30, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 1,
                extentOffset: 2,
                affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('Mouse drag with shift extends selection', (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test test\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pumpAndTap();
        await editor.updateSelection(base: 1, extent: 2);
        await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
        final gesture = await tester.startGesture(
          tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(45, 1),
          pointer: tester.nextPointer,
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 1,
                extentOffset: 3,
                affinity: TextAffinity.upstream));
        await gesture.moveBy(const Offset(30, 0));
        await tester.pump();
        await gesture.up();
        await tester.pumpAndSettle();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 1,
                extentOffset: 5,
                affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('Can select last separated character in paragraph on iOS',
          (tester) async {
        const text = 'Test.';
        final document = ParchmentDocument.fromJson([
          {'insert': '$text\n'}
        ]);
        final editor = EditorSandBox(
          tester: tester,
          document: document,
          autofocus: true,
        );
        await editor.pump();
        await tester.tapAt(tester.getBottomRight(find.byType(FleatherEditor)) -
            const Offset(1, 1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: text.length, affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets(
          'Tapping after the beginning of a word moves cursor after word on iOS',
          (tester) async {
        final editor = EditorSandBox(tester: tester, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 4, affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets(
          'Tapping before the beginning of a word moves cursor at the end of previous word on iOS',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'ab cd ef\n'}
        ]);
        final editor = EditorSandBox(
          tester: tester,
          document: document,
          autofocus: true,
        );
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(48, -1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 3, affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets(
          'Tapping moves the cursor right where user tapped on other platforms',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection.collapsed(
                offset: 1, affinity: TextAffinity.upstream));
      });

      testWidgets('selection handles for iOS', (tester) async {
        final document = ParchmentDocument();
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final rawEditor = tester.widget<RawEditor>(find.byType(RawEditor));
        expect(rawEditor.selectionControls,
            const TypeMatcher<CupertinoTextSelectionControls>());
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets('selection handles for macOS', (tester) async {
        final document = ParchmentDocument();
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final rawEditor = tester.widget<RawEditor>(find.byType(RawEditor));
        expect(rawEditor.selectionControls,
            const TypeMatcher<CupertinoDesktopTextSelectionControls>());
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('selection handles for Android', (tester) async {
        final document = ParchmentDocument();
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final rawEditor = tester.widget<RawEditor>(find.byType(RawEditor));
        expect(rawEditor.selectionControls,
            const TypeMatcher<MaterialTextSelectionControls>());
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets(
          'show single selection handle when setting cursor position (Android)',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Some piece of text\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(30, 1));
        tester.binding.scheduleWarmUpFrame();
        await tester.pump();
        final handleOverlays = find.byType(SelectionHandleOverlay);
        expect(handleOverlays, findsOneWidget);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('dragging collapsed selection shows magnifier',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Some piece of text\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final gesture = await tester.startGesture(
            tester.getBottomLeft(find.byType(FleatherEditor)) +
                const Offset(10, -1));
        await gesture.moveBy(
            tester.getBottomLeft(find.byType(FleatherEditor)) +
                const Offset(40, 0),
            timeStamp: const Duration(seconds: 1));
        tester.binding.scheduleWarmUpFrame();
        await tester.pump();
        final magnifier = find.byType(TextMagnifier);
        expect(magnifier, findsOneWidget);
        await gesture.up();
        await tester.pump();
        expect(magnifier, findsNothing);
      });

      testWidgets('dragging selection end handle shows magnifier',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Some piece of text\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.pump();
        final handleOverlays = find.byType(SelectionHandleOverlay);
        expect(handleOverlays, findsNWidgets(2));
        final endHandle = find.descendant(
            of: handleOverlays.last, matching: find.byType(SizedBox));
        expect(endHandle, findsOneWidget);
        final gesture = await tester.startGesture(tester.getCenter(endHandle));
        await gesture.moveBy(const Offset(40, 0));
        await tester.pump();
        final magnifier = find.byType(TextMagnifier);
        expect(magnifier, findsOneWidget);
        await gesture.up();
        await tester.pump();
        expect(magnifier, findsNothing);
      });

      testWidgets('iOS dragging selection start past end handle swaps handles',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Some piece of text\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(10, -1));
        await tester.pump();
        final handleOverlays = find.byType(SelectionHandleOverlay);
        expect(handleOverlays, findsNWidgets(2));
        final startHandle = find.descendant(
            of: handleOverlays.first, matching: find.byType(SizedBox));
        final endHandle = find.descendant(
            of: handleOverlays.last, matching: find.byType(SizedBox));
        expect(endHandle, findsOneWidget);
        final gesture =
            await tester.startGesture(tester.getCenter(startHandle));
        await gesture.moveBy(const Offset(100, 0));
        await tester.pump();
        await gesture.up();
        await tester.pump();
        expect(editor.controller.selection.start, 4);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets('drag selection start handle shows magnifier',
          (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Some piece of text\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(100, -1));
        await tester.tapAt(tester.getBottomLeft(find.byType(FleatherEditor)) +
            const Offset(100, -1));
        await tester.pump();
        final handleOverlays = find.byType(SelectionHandleOverlay);
        expect(handleOverlays, findsNWidgets(2));
        final startHandle = find.descendant(
            of: handleOverlays.first, matching: find.byType(SizedBox));
        expect(startHandle, findsOneWidget);
        final gesture =
            await tester.startGesture(tester.getCenter(startHandle));
        await gesture.moveBy(const Offset(-15, 0));
        await tester.pump();
        final magnifier = find.byType(TextMagnifier);
        expect(magnifier, findsOneWidget);
        await gesture.up();
        await tester.pump();
        expect(magnifier, findsNothing);
      });

      testWidgets('selection handles for Windows', (tester) async {
        final document = ParchmentDocument();
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final rawEditor = tester.widget<RawEditor>(find.byType(RawEditor));
        expect(rawEditor.selectionControls,
            const TypeMatcher<DesktopTextSelectionControls>());
      }, variant: TargetPlatformVariant.only(TargetPlatform.windows));

      testWidgets('selection handles for Linux', (tester) async {
        final document = ParchmentDocument();
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        final rawEditor = tester.widget<RawEditor>(find.byType(RawEditor));
        expect(rawEditor.selectionControls,
            const TypeMatcher<DesktopTextSelectionControls>());
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets('selectAll for macOS', (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\nAnother line\n'}
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kSecondaryMouseButton);
        tester.binding.scheduleWarmUpFrame();
        await tester.pump();
        expect(
            find.byType(CupertinoDesktopTextSelectionToolbar), findsOneWidget);
        await tester.tap(find.text('Select All')); // Select All in macOS
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 17,
                affinity: TextAffinity.upstream));
        expect(find.byType(CupertinoDesktopTextSelectionToolbar), findsNothing);
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('selectAll for Windows/Linux', (tester) async {
        final document = ParchmentDocument.fromJson([
          {'insert': 'Test\nAnother line\n'}
        ]);
        final editor = EditorSandBox(tester: tester, document: document);
        await editor.pump();
        await tester.tapAt(
            tester.getTopLeft(find.byType(FleatherEditor)) + const Offset(1, 1),
            buttons: kSecondaryMouseButton);
        await tester.pump();
        expect(find.byType(DesktopTextSelectionToolbar), findsOneWidget);
        await tester
            .tap(find.text('Select all')); // Select all in other than macOS
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 17,
                affinity: TextAffinity.upstream));
        expect(find.byType(DesktopTextSelectionToolbar), findsNothing);
      },
          variant: const TargetPlatformVariant(
              {TargetPlatform.linux, TargetPlatform.windows}));

      testWidgets('Triple tap selects paragraph on platforms other than Linux',
          (tester) async {
        const text =
            'This is a relatively long paragraph with multiple lines that'
            ' we are going to triple tap on it in order to select it.';
        final document = ParchmentDocument.fromJson([
          {'insert': '$text\n'},
          {'insert': 'Some other text in another paragraph\n'},
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 117,
                affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.macOS));

      testWidgets('Triple tap selects a line on Linux', (tester) async {
        const text =
            'This is a relatively long paragraph with multiple lines that'
            ' we are going to triple tap on it in order to select it.';
        final document = ParchmentDocument.fromJson([
          {'insert': '$text\n'},
          {'insert': 'Some other text in another paragraph\n'},
        ]);
        final editor =
            EditorSandBox(tester: tester, document: document, autofocus: true);
        await editor.pump();
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        expect(
            editor.selection,
            const TextSelection(
                baseOffset: 0,
                extentOffset: 50,
                affinity: TextAffinity.upstream));
      }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

      testWidgets(
          'Arrow keys move cursor to next/previous line at correct position',
          (tester) async {
        const text =
            'This is a relatively long paragraph with multiple lines and an inline embed: ';
        final document = ParchmentDocument.fromJson([
          {'insert': text},
          {
            'insert': {
              '_type': 'icon',
              '_inline': true,
              'codePoint': '0xf0653',
              'fontFamily': 'MaterialIcons',
              'color': '0xFF2196F3'
            }
          },
          {'insert': '\n\n'},
        ]);
        final editor = EditorSandBox(
          tester: tester,
          document: document,
          autofocus: true,
          embedBuilder: (BuildContext context, EmbedNode node) {
            if (node.value.type == 'icon') {
              final data = node.value.data;
              return Icon(
                // ignore: non_const_argument_for_const_parameter
                IconData(int.parse(data['codePoint']),
                    // ignore: non_const_argument_for_const_parameter
                    fontFamily: data['fontFamily']),
                color: Color(int.parse(data['color'])),
                size: 100,
              );
            }
            throw UnimplementedError();
          },
        );
        await editor.pump();
        editor.controller.updateSelection(
            const TextSelection.collapsed(offset: text.length));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        expect(editor.selection, const TextSelection.collapsed(offset: 27));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(editor.selection,
            const TextSelection.collapsed(offset: text.length));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        expect(editor.selection, const TextSelection.collapsed(offset: 50));
      });

      testWidgets(
          'Arrow keys move cursor to next/previous block at correct position',
          (tester) async {
        const text =
            'This is a relatively long paragraph with multiple lines with inline embeds in next paragraph.';
        final document = ParchmentDocument.fromJson([
          {'insert': '$text\n'},
          {
            'insert': {
              '_type': 'something',
              '_inline': true,
            }
          },
          {
            'insert': {
              '_type': 'something',
              '_inline': true,
            }
          },
          {'insert': '\n'},
        ]);
        final editor = EditorSandBox(
          tester: tester,
          document: document,
          autofocus: true,
          embedBuilder: (BuildContext context, EmbedNode node) {
            if (node.value.type == 'something') {
              return const Padding(
                padding: EdgeInsets.only(left: 4, right: 2, top: 2, bottom: 2),
                child: SizedBox(
                  width: 300,
                  height: 300,
                ),
              );
            }
            throw UnimplementedError();
          },
        );
        await editor.pump();
        editor.controller.updateSelection(
            const TextSelection.collapsed(offset: text.length + 2));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowUp);
        expect(editor.selection, const TextSelection.collapsed(offset: 69));
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(editor.selection,
            const TextSelection.collapsed(offset: text.length + 2));
      });

      testWidgets('Arrow down moves cursor to lower line at correct position',
          (tester) async {
        const text =
            'This is a relatively long paragraph with multiple lines and an inline embed: ';
        final document = ParchmentDocument.fromJson([
          {'insert': text},
          {
            'insert': {
              '_type': 'icon',
              '_inline': true,
              'codePoint': '0xf0653',
              'fontFamily': 'MaterialIcons',
              'color': '0xFF2196F3'
            }
          },
          {'insert': '\n'},
        ]);
        final editor = EditorSandBox(
          tester: tester,
          document: document,
          autofocus: true,
          embedBuilder: (BuildContext context, EmbedNode node) {
            if (node.value.type == 'icon') {
              final data = node.value.data;
              return Icon(
                // ignore: non_const_argument_for_const_parameter
                IconData(int.parse(data['codePoint']),
                    // ignore: non_const_argument_for_const_parameter
                    fontFamily: data['fontFamily']),
                color: Color(int.parse(data['color'])),
                size: 100,
              );
            }
            throw UnimplementedError();
          },
        );
        await editor.pump();
        editor.controller
            .updateSelection(const TextSelection.collapsed(offset: 27));
        await tester.pump();
        await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
        expect(editor.selection,
            const TextSelection.collapsed(offset: text.length));
      });
    });

    group('Spell check', () {
      final spellCheckService = FakeSpellCheckService();

      Future<EditorSandBox> prepareTest(
          WidgetTester tester, ParchmentDocument document) async {
        final editor = EditorSandBox(
            tester: tester,
            document: document,
            autofocus: true,
            spellCheckService: spellCheckService);
        await editor.pump();
        return editor;
      }

      testWidgets('suggests correction on initial load (Android)',
          (tester) async {
        spellCheckService.stub = (_, __) async {
          return [
            const SuggestionSpan(
              TextRange(start: 0, end: 4),
              ['Same', 'Some', 'Sales'],
            )
          ];
        };
        await prepareTest(
            tester,
            ParchmentDocument.fromJson([
              {'insert': 'Sole text\n'}
            ]));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        expect(
            find.byType(FleatherSpellCheckSuggestionsToolbar), findsOneWidget);
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('suggests correction on initial load (iOS)', (tester) async {
        spellCheckService.stub = (_, __) async {
          return [
            const SuggestionSpan(
              TextRange(start: 0, end: 4),
              ['Same', 'Some', 'Sales'],
            )
          ];
        };
        await prepareTest(
            tester,
            ParchmentDocument.fromJson([
              {'insert': 'Sole text\n'}
            ]));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        expect(find.byType(FleatherCupertinoSpellCheckSuggestionsToolbar),
            findsOneWidget);
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));

      testWidgets('replaces text with selected suggestion (Android)',
          (tester) async {
        spellCheckService.stub = (_, __) async {
          return [
            const SuggestionSpan(
              TextRange(start: 0, end: 4),
              ['Same', 'Some', 'Sales'],
            )
          ];
        };
        final editor = await prepareTest(
            tester,
            ParchmentDocument.fromJson([
              {'insert': 'Sole text\n'}
            ]));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        await tester.tap(find.text('Some'));
        await tester.pump(throttleDuration);
        expect(editor.controller.document.toPlainText(), 'Some text\n');
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('deletes erroneous text (Android)', (tester) async {
        spellCheckService.stub = (_, __) async {
          return [
            const SuggestionSpan(
              TextRange(start: 0, end: 4),
              ['Same', 'Some', 'Sales'],
            )
          ];
        };
        final editor = await prepareTest(
            tester,
            ParchmentDocument.fromJson([
              {'insert': 'Sole text\n'}
            ]));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump(const Duration(seconds: 1));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        await tester.tap(find.text(const DefaultMaterialLocalizations()
            .deleteButtonTooltip
            .toUpperCase()));
        await tester.pump(throttleDuration);
        expect(editor.controller.document.toPlainText(), 'Sole text\n');
      }, variant: TargetPlatformVariant.only(TargetPlatform.android));

      testWidgets('replaces text with selected suggestion (iOS)',
          (tester) async {
        spellCheckService.stub = (_, __) async {
          return [
            const SuggestionSpan(
              TextRange(start: 0, end: 4),
              ['Same', 'Some', 'Sales'],
            )
          ];
        };
        final editor = await prepareTest(
            tester,
            ParchmentDocument.fromJson([
              {'insert': 'Sole text\n'}
            ]));
        await tester.tapAt(tester.getTopLeft(find.byType(FleatherEditor)) +
            const Offset(1, 1));
        await tester.pump();
        await tester.tap(find.text('Some'));
        await tester.pump(throttleDuration);
        expect(editor.controller.document.toPlainText(), 'Some text\n');
      }, variant: TargetPlatformVariant.only(TargetPlatform.iOS));
    });

    group('didUpdateWidget', () {
      testWidgets(
          'changes focus node when updating widget with internal focus node',
          (tester) async {
        final expFocus = FocusNode();
        final widget =
            MaterialApp(home: TestUpdateWidget(focusNodeAfterChange: expFocus));
        await tester.pumpWidget(widget);
        final initialState =
            tester.state<RawEditorState>(find.byType(RawEditor));
        final defaultFocusNode = initialState.effectiveFocusNode;
        expect(defaultFocusNode, isNot(expFocus));
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        final endState = tester.state<RawEditorState>(find.byType(RawEditor));
        final actFocusNode = endState.effectiveFocusNode;
        expect(actFocusNode, expFocus);
      });
    });

    group('Field', () {
      testWidgets('creating field without focusNode does not throw _CastError',
          (tester) async {
        final widget = MaterialApp(
          home: FleatherField(
            controller: FleatherController(),
          ),
        );
        await tester.pumpWidget(widget);
        // Fails if thrown
      });

      testWidgets('handle insertion embeds with no baseline', (tester) async {
        final controller = FleatherController();
        final widget = MaterialApp(
          home: FleatherField(
            controller: controller,
          ),
        );
        await tester.pumpWidget(widget);
        await tester.tap(find.byType(FleatherField));
        await tester.pump();
        controller.replaceText(0, 0, BlockEmbed.horizontalRule,
            selection: TextSelection.collapsed(offset: 1));
        await tester.pump(throttleDuration);
        controller.replaceText(0, 0, BlockEmbed.horizontalRule,
            selection: TextSelection.collapsed(offset: 1));
        await tester.pump(throttleDuration);
      });

      testWidgets('does not reveal cursor or editor when not focused',
          (tester) async {
        final scrollController = ScrollController();
        final controller = FleatherController();
        final widget = MaterialApp(
          home: SingleChildScrollView(
            controller: scrollController,
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 20; i++) ...[
                    FleatherField(
                      key: Key('Field.Key.$i'),
                      focusNode: FocusNode(),
                      scrollable: false,
                      autofocus: true,
                      showCursor: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      controller: i == 15 ? controller : FleatherController(),
                    )
                  ]
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(widget);
        final initialScrollPosition = scrollController.position.pixels;
        final newInput = 'Line1\nLine2';
        controller.replaceText(0, 0, newInput,
            selection: TextSelection.collapsed(offset: newInput.length));
        await tester.pumpAndSettle(throttleDuration);
        expect(scrollController.position.pixels, initialScrollPosition);
      });

      testWidgets(
          'shows cursor on screen when not scrollable with scroll parent',
          (tester) async {
        final scrollController = ScrollController();
        final controller = FleatherController();
        final widget = MaterialApp(
          home: SingleChildScrollView(
            controller: scrollController,
            child: SizedBox(
              width: double.maxFinite,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < 20; i++) ...[
                    FleatherField(
                      key: Key('Field.Key.$i'),
                      focusNode: FocusNode(),
                      scrollable: false,
                      autofocus: true,
                      showCursor: true,
                      autocorrect: false,
                      enableSuggestions: false,
                      controller: i == 15 ? controller : FleatherController(),
                    )
                  ]
                ],
              ),
            ),
          ),
        );
        await tester.pumpWidget(widget);
        final field = tester.widget<FleatherField>(
            find.byKey(Key('Field.Key.15'), skipOffstage: false));
        field.focusNode!.requestFocus();
        await tester.pumpAndSettle();
        expect(scrollController.position.pixels,
            greaterThan(scrollController.position.minScrollExtent));
        expect(scrollController.position.pixels,
            lessThan(scrollController.position.maxScrollExtent));
        final initialScrollPosition = scrollController.position.pixels;
        final newInput = 'Line1\nLine2';
        controller.replaceText(0, 0, newInput,
            selection: TextSelection.collapsed(offset: newInput.length));
        await tester.pumpAndSettle(throttleDuration);
        expect(scrollController.position.pixels,
            greaterThan(initialScrollPosition));
      });

      testWidgets('shows cursor on screen when scrollable with scroll parent',
          (tester) async {
        final editorScrollController = ScrollController();
        final focusNode = FocusNode();
        final Delta delta = Delta();
        for (int i = 0; i < 20; i++) {
          delta.insert('Hello world!\n');
        }
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        final widget = MaterialApp(
          home: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              height: 150,
              child: SingleChildScrollView(
                child: Column(
                  children: [
                    SizedBox(height: 500),
                    SizedBox(
                      height: 100,
                      child: FleatherEditor(
                        focusNode: focusNode,
                        showCursor: true,
                        autocorrect: false,
                        enableSuggestions: false,
                        controller: controller,
                        scrollController: editorScrollController,
                      ),
                    ),
                    SizedBox(height: 500),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpWidget(widget);

        // expect the caret for a position outside of editor's current viewport is not inside the editor's bounding box
        final renderEditor =
            tester.state<RawEditorState>(find.byType(RawEditor)).renderEditor;
        final editorRect = Rect.fromLTWH(
            0, 0, renderEditor.size.width, renderEditor.size.height);
        var caretRect =
            renderEditor.getLocalRectForCaret(TextPosition(offset: 200));
        expect(editorRect.contains(caretRect.topLeft), isFalse);
        expect(editorRect.contains(caretRect.bottomRight), isFalse);
        expect(editorScrollController.offset, equals(0));

        // move cursor to a position outside of current viewport and focus
        controller.updateSelection(TextSelection.collapsed(offset: 200));
        focusNode.requestFocus();
        await tester.pumpAndSettle(throttleDuration);

        // expect that editor is aligned to the bottom of screen and visible, with caret inside the editor's bounding box
        caretRect =
            renderEditor.getLocalRectForCaret(TextPosition(offset: 200));
        expect(renderEditor.localToGlobal(Offset.zero).dy, equals(50));
        expect(editorRect.contains(caretRect.topLeft), isTrue);
        expect(editorRect.contains(caretRect.bottomRight), isTrue);
        expect(editorScrollController.offset, greaterThan(0));
      });

      testWidgets(
          'scrolls up to reveal the extent of a backward (upward) selection drag',
          (tester) async {
        final editorScrollController = ScrollController();
        final focusNode = FocusNode();
        final delta = Delta();
        for (int i = 0; i < 30; i++) {
          delta.insert('Test\n');
        }
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        final widget = MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 500),
                SizedBox(
                  height: 100,
                  child: FleatherEditor(
                    focusNode: focusNode,
                    controller: controller,
                    scrollController: editorScrollController,
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(widget);
        focusNode.requestFocus();
        await tester.pumpAndSettle();

        editorScrollController
            .jumpTo(editorScrollController.position.maxScrollExtent);
        await tester.pump();
        final scrolledOffset = editorScrollController.offset;
        expect(scrolledOffset, greaterThan(0));

        // Drag started near the bottom (baseOffset) and the live extent is
        // now at the very top, off-screen: selection.extent should be
        // revealed, not selection.end (the bottom anchor, already visible).
        controller.updateSelection(
            const TextSelection(baseOffset: 140, extentOffset: 0));
        await tester.pumpAndSettle(throttleDuration);

        expect(editorScrollController.offset, lessThan(scrolledOffset));
        expect(editorScrollController.offset, 0.0);
      });

      testWidgets(
          'scrolls down to reveal the extent of a forward (downward) selection drag',
          (tester) async {
        final editorScrollController = ScrollController();
        final focusNode = FocusNode();
        final delta = Delta();
        for (int i = 0; i < 30; i++) {
          delta.insert('Test\n');
        }
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        final widget = MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 500),
                SizedBox(
                  height: 100,
                  child: FleatherEditor(
                    focusNode: focusNode,
                    controller: controller,
                    scrollController: editorScrollController,
                  ),
                ),
              ],
            ),
          ),
        );
        await tester.pumpWidget(widget);
        focusNode.requestFocus();
        await tester.pumpAndSettle();
        expect(editorScrollController.offset, 0.0);

        // Drag started near the top (baseOffset) and the live extent is now
        // near the bottom, off-screen: pins existing forward-selection
        // behaviour (extent == end here, same endpoint as before the fix).
        controller.updateSelection(
            const TextSelection(baseOffset: 0, extentOffset: 140));
        await tester.pumpAndSettle(throttleDuration);

        expect(editorScrollController.offset, greaterThan(0));
      });

      testWidgets('mouse drag upward past the top scrolls the editor up',
          (tester) async {
        final editorScrollController = ScrollController();
        final focusNode = FocusNode();
        final delta = Delta();
        for (int i = 0; i < 40; i++) {
          delta.insert('Test line $i\n');
        }
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 100),
                SizedBox(
                  height: 200,
                  child: FleatherEditor(
                    focusNode: focusNode,
                    controller: controller,
                    scrollController: editorScrollController,
                  ),
                ),
              ],
            ),
          ),
        ));
        focusNode.requestFocus();
        await tester.pumpAndSettle();

        editorScrollController
            .jumpTo(editorScrollController.position.maxScrollExtent);
        await tester.pump();
        final scrolledOffset = editorScrollController.offset;
        expect(scrolledOffset, greaterThan(0));

        final editorRect = tester.getRect(find.byType(FleatherEditor));
        final gesture = await tester.startGesture(
          Offset(editorRect.left + 20, editorRect.bottom - 10),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 100));
        // Drag upward past the top of the viewport, holding there so the
        // editor keeps revealing the moving end of the selection.
        for (var i = 0; i < 60; i++) {
          await gesture
              .moveTo(Offset(editorRect.left + 20, editorRect.top - 20));
          await tester.pumpAndSettle(throttleDuration);
        }
        await gesture.up();
        await tester.pumpAndSettle(throttleDuration);

        expect(controller.selection.baseOffset,
            greaterThan(controller.selection.extentOffset));
        expect(editorScrollController.offset, 0.0);
      });

      testWidgets('mouse drag downward past the bottom scrolls the editor down',
          (tester) async {
        final editorScrollController = ScrollController();
        final focusNode = FocusNode();
        final delta = Delta();
        for (int i = 0; i < 40; i++) {
          delta.insert('Test line $i\n');
        }
        final controller =
            FleatherController(document: ParchmentDocument.fromDelta(delta));
        await tester.pumpWidget(MaterialApp(
          home: Scaffold(
            body: Column(
              children: [
                const SizedBox(height: 100),
                SizedBox(
                  height: 200,
                  child: FleatherEditor(
                    focusNode: focusNode,
                    controller: controller,
                    scrollController: editorScrollController,
                  ),
                ),
              ],
            ),
          ),
        ));
        focusNode.requestFocus();
        await tester.pumpAndSettle();
        expect(editorScrollController.offset, 0.0);

        final editorRect = tester.getRect(find.byType(FleatherEditor));
        final gesture = await tester.startGesture(
          Offset(editorRect.left + 20, editorRect.top + 10),
          kind: PointerDeviceKind.mouse,
        );
        await tester.pump(const Duration(milliseconds: 100));
        for (var i = 0; i < 12; i++) {
          await gesture
              .moveTo(Offset(editorRect.left + 20, editorRect.bottom + 20));
          await tester.pumpAndSettle(throttleDuration);
        }
        await gesture.up();
        await tester.pumpAndSettle(throttleDuration);

        expect(controller.selection.extentOffset,
            greaterThan(controller.selection.baseOffset));
        expect(editorScrollController.offset, greaterThan(0));
      });

      testWidgets(
          'changes focus node when updating widget with internal focus node',
          (tester) async {
        final expFocus = FocusNode();
        final widget = MaterialApp(
            home: TestUpdateWidget(
          focusNodeAfterChange: expFocus,
          testField: true,
        ));
        await tester.pumpWidget(widget);
        final initialState =
            tester.state<RawEditorState>(find.byType(RawEditor));
        final defaultFocusNode = initialState.effectiveFocusNode;
        expect(defaultFocusNode, isNot(expFocus));
        await tester.tap(find.byType(TextButton));
        await tester.pumpAndSettle();
        final endState = tester.state<RawEditorState>(find.byType(RawEditor));
        final actFocusNode = endState.effectiveFocusNode;
        expect(actFocusNode, expFocus);
      });
    });
  });
}

const clipboardText = 'copied text';

void prepareClipboard() {
  TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
      .setMockMethodCallHandler(SystemChannels.platform, (message) {
    if (message.method == 'Clipboard.getData') {
      return Future.value(<String, dynamic>{'text': clipboardText});
    }
    if (message.method == 'Clipboard.hasStrings') {
      return Future.value(<String, dynamic>{'value': true});
    }
    return null;
  });
}

Future<void> sendPasteIntent(WidgetTester tester) => (Actions.invoke(
    tester.state(find.byType(FleatherKeyboardListener)).context,
    const PasteTextIntent(SelectionChangedCause.longPress)) as Future);
