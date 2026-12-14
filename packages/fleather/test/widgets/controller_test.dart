import 'package:fake_async/fake_async.dart';
import 'package:fleather/fleather.dart';
import 'package:fleather/util.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';

import '../testing.dart';

void main() {
  group('$FleatherController', () {
    late FleatherController controller;

    setUp(() {
      final doc = ParchmentDocument();
      controller = FleatherController(document: doc);
    });

    test('dispose', () {
      controller.dispose();
      expect(controller.document.isClosed, isTrue);
    });

    test('selection', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      controller.updateSelection(const TextSelection.collapsed(offset: 0));
      expect(notified, isTrue);
      expect(controller.selection, const TextSelection.collapsed(offset: 0));
      // expect(controller.lastChangeSource, ChangeSource.remote);
    });

    test('new selection reset toggled styles', () {
      controller = FleatherController(
          document: ParchmentDocument.fromJson([
        {'insert': 'Some text\n'}
      ]));
      controller.formatText(2, 0, ParchmentAttribute.bold);
      expect(controller.toggledStyles, ParchmentStyle.fromJson({'b': true}));
      controller.updateSelection(const TextSelection.collapsed(offset: 0));
      expect(controller.toggledStyles, ParchmentStyle());
    });

    test('compose', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      const selection = TextSelection.collapsed(offset: 5);
      final change = Delta()..insert('Words');
      controller.compose(change, selection: selection);
      expect(notified, isTrue);
      expect(controller.selection, selection);
      expect(controller.document.toDelta(), Delta()..insert('Words\n'));
      // expect(controller.lastChangeSource, ChangeSource.remote);
    });

    test('compose and transform position', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      const selection = TextSelection.collapsed(offset: 5);
      final change = Delta()..insert('Words');
      controller.compose(change, selection: selection);
      final change2 = Delta()..insert('More ');
      controller.compose(change2);
      expect(notified, isTrue);
      const expectedSelection = TextSelection.collapsed(offset: 10);
      expect(controller.selection, expectedSelection);
      expect(controller.document.toDelta(), Delta()..insert('More Words\n'));
      // expect(controller.lastChangeSource, ChangeSource.remote);
    });

    test('replaceText', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      const selection = TextSelection.collapsed(offset: 5);
      controller.replaceText(0, 0, 'Words', selection: selection);
      expect(notified, isTrue);
      expect(controller.selection, selection);
      expect(controller.document.toDelta(), Delta()..insert('Words\n'));
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    test('formatText', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      controller.replaceText(0, 0, 'Words');
      controller.formatText(0, 5, ParchmentAttribute.bold);
      expect(notified, isTrue);
      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('Words', ParchmentAttribute.bold.toJson())
          ..insert('\n'),
      );
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    test('formatText with toggled style enabled', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      controller.replaceText(0, 0, 'Words');
      controller.formatText(2, 0, ParchmentAttribute.bold);
      // Test that doing nothing does reset the toggledStyle.
      controller.replaceText(2, 0, '');
      controller.replaceText(2, 0, 'n');
      controller.formatText(3, 0, ParchmentAttribute.bold);
      controller.replaceText(3, 0, 'B');
      expect(notified, isTrue);

      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('Won')
          ..insert('B', ParchmentAttribute.bold.toJson())
          ..insert('rds')
          ..insert('\n'),
      );
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    test('Toggleable styles', () {
      controller.formatText(0, 0, ParchmentAttribute.bold);
      controller.formatText(0, 0, ParchmentAttribute.italic);
      controller.formatText(0, 0, ParchmentAttribute.underline);
      controller.formatText(0, 0, ParchmentAttribute.strikethrough);
      controller.formatText(0, 0, ParchmentAttribute.inlineCode);
      controller.formatText(
          0,
          0,
          ParchmentAttribute.backgroundColor
              .withColor(Colors.black.value32Bits));
      controller.formatText(
          0,
          0,
          ParchmentAttribute.foregroundColor
              .withColor(Colors.black.value32Bits));
      expect(
          controller.toggledStyles,
          ParchmentStyle.fromJson({
            ...ParchmentAttribute.bold.toJson(),
            ...ParchmentAttribute.italic.toJson(),
            ...ParchmentAttribute.underline.toJson(),
            ...ParchmentAttribute.strikethrough.toJson(),
            ...ParchmentAttribute.inlineCode.toJson(),
            ...ParchmentAttribute.backgroundColor
                .withColor(Colors.black.value32Bits)
                .toJson(),
            ...ParchmentAttribute.foregroundColor
                .withColor(Colors.black.value32Bits)
                .toJson(),
          }));
    });

    test('replaceText only applies toggled styles to non new line parts', () {
      controller.replaceText(0, 0, 'Words');
      controller.formatText(2, 0, ParchmentAttribute.bold);
      controller.replaceText(2, 0, '\nTest\n');

      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('Wo\n')
          ..insert('Test', ParchmentAttribute.bold.toJson())
          ..insert('\n')
          ..insert('rds')
          ..insert('\n'),
      );
    });

    test('insert text with toggled style unset', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      controller.replaceText(0, 0, 'Words');
      controller.formatText(1, 0, ParchmentAttribute.bold);
      controller.replaceText(1, 0, 'B');
      controller.formatText(2, 0, ParchmentAttribute.bold.unset);
      controller.replaceText(2, 0, 'u');

      expect(notified, isTrue);
      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('W')
          ..insert('B', ParchmentAttribute.bold.toJson())
          ..insert('uords')
          ..insert('\n'),
      );
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    test('formatSelection', () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      const selection = TextSelection(baseOffset: 0, extentOffset: 5);
      controller.replaceText(0, 0, 'Words', selection: selection);
      controller.formatSelection(ParchmentAttribute.bold);
      expect(notified, isTrue);
      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('Words', ParchmentAttribute.bold.toJson())
          ..insert('\n'),
      );
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    test('getSelectionStyle', () {
      const selection = TextSelection.collapsed(offset: 3);
      controller.replaceText(0, 0, 'Words', selection: selection);
      controller.formatText(0, 5, ParchmentAttribute.bold);
      final result = controller.getSelectionStyle();
      expect(result.values, [ParchmentAttribute.bold]);
    });

    test('getSelectionStyle at end of formatted word', () {
      const selection = TextSelection.collapsed(offset: 5);
      controller.replaceText(0, 0, 'Words in bold', selection: selection);
      controller.formatText(0, 5, ParchmentAttribute.bold);
      final result = controller.getSelectionStyle();
      expect(result.values, [ParchmentAttribute.bold]);
    });

    test('getSelectionStyle at start of formatted line', () {
      const selection = TextSelection.collapsed(offset: 8);
      controller.replaceText(0, 0, 'Heading', selection: selection);
      controller.formatText(7, 0, ParchmentAttribute.heading.level1);
      controller.replaceText(7, 0, '\n');
      controller.formatText(8, 0, ParchmentAttribute.heading.unset);
      controller.replaceText(8, 0, 'normal');
      controller.updateSelection(selection);
      final result = controller.getSelectionStyle();
      expect(result.values, []);
    });

    test('getSelectionStyle with toggled style', () {
      const selection = TextSelection.collapsed(offset: 3);
      controller.replaceText(0, 0, 'Words', selection: selection);
      controller.formatText(3, 0, ParchmentAttribute.bold);

      final result = controller.getSelectionStyle();
      expect(result.values, [ParchmentAttribute.bold]);
    });

    test('getSelectionStyle at start of a new line', () {
      controller.replaceText(0, 0, 'Heading');
      controller.formatText(0, 7, ParchmentAttribute.bold);
      controller.replaceText(7, 0, '\n');
      controller.updateSelection(const TextSelection.collapsed(offset: 8));
      final result = controller.getSelectionStyle();
      expect(result.values, []);
    });

    test('preserve inline format when replacing text from the first character',
        () {
      var notified = false;
      controller.addListener(() {
        notified = true;
      });
      controller.formatText(0, 0, ParchmentAttribute.bold);
      controller.replaceText(0, 0, 'Word');
      expect(notified, isTrue);
      expect(
        controller.document.toDelta(),
        Delta()
          ..insert('Word', ParchmentAttribute.bold.toJson())
          ..insert('\n'),
      );
      // expect(controller.lastChangeSource, ChangeSource.local);
    });

    group('clear', () {
      test('closes the document by default', () {
        fakeAsync((async) {
          final doc = controller.document;
          controller.compose(Delta()..insert('word'),
              selection: const TextSelection.collapsed(offset: 4));
          async.flushTimers();
          var notified = false;
          controller.addListener(() => notified = true);
          controller.clear();
          expect(identical(controller.document, doc), isFalse);
          expect(controller.document.toDelta(), Delta()..insert('\n'));
          expect(doc.isClosed, isTrue);
          expect(
              controller.selection, const TextSelection.collapsed(offset: 0));
          expect(controller.canUndo, isFalse);
          expect(controller.canRedo, isFalse);
          expect(controller.toggledStyles, ParchmentStyle());
          expect(notified, isTrue);
        });
      });

      test('closeDocument is false', () {
        fakeAsync((async) {
          final doc = controller.document;
          controller.compose(Delta()..insert('word'),
              selection: const TextSelection.collapsed(offset: 4));
          async.flushTimers();
          var notified = false;
          controller.addListener(() => notified = true);
          controller.clear(closeDocument: false);
          expect(identical(controller.document, doc), isFalse);
          expect(controller.document.toDelta(), Delta()..insert('\n'));
          expect(doc.isClosed, isFalse);
          expect(
              controller.selection, const TextSelection.collapsed(offset: 0));
          expect(controller.canUndo, isFalse);
          expect(controller.canRedo, isFalse);
          expect(controller.toggledStyles, ParchmentStyle());
          expect(notified, isTrue);
        });
      });
    });

    group('history', () {
      group('empty stack', () {
        test('undo returns null', () {
          expect(controller.canUndo, false);
          final expDelta = controller.document.toDelta();
          controller.undo();
          expect(controller.document.toDelta(), expDelta);
        });

        test('redo returns null', () {
          expect(controller.canRedo, false);
          final expDelta = controller.document.toDelta();
          controller.redo();
          expect(controller.document.toDelta(), expDelta);
        });
      });

      test('undoes twice', () {
        fakeAsync((async) {
          controller.compose(Delta()..insert('Hello'));
          async.flushTimers();
          controller.compose(Delta()
            ..retain(5)
            ..insert(' world'));
          async.flushTimers();
          controller.compose(Delta()
            ..retain(11)
            ..insert(' ok'));
          async.flushTimers();
          expect(controller.canUndo, true);
          expect(controller.document.toDelta(),
              Delta()..insert('Hello world ok\n'));
          controller.undo();
          expect(
              controller.document.toDelta(), Delta()..insert('Hello world\n'));
          expect(controller.canUndo, true);
          controller.undo();
          expect(controller.document.toDelta(), Delta()..insert('Hello\n'));
        });
      });

      test('undoes too many times', () {
        fakeAsync((async) {
          controller.compose(Delta()..insert('Hello world'));
          async.flushTimers();
          controller.undo();
          expect(controller.document.toDelta(), Delta()..insert('\n'));
          expect(controller.canUndo, false);
          controller.undo();
          expect(controller.document.toDelta(), Delta()..insert('\n'));
        });
      });

      test('resetHistory keeps selection and pending inline styles', () {
        fakeAsync((async) {
          const caret = TextSelection.collapsed(offset: 4);
          controller.compose(Delta()..insert('Memo'), selection: caret);
          async.flushTimers();
          expect(controller.canUndo, isTrue);
          controller.formatSelection(ParchmentAttribute.bold);

          controller.resetHistory();
          async.flushTimers();

          expect(controller.canUndo, isFalse);
          expect(controller.selection, caret);
          expect(controller.toggledStyles.contains(ParchmentAttribute.bold),
              isTrue);
          controller.replaceText(4, 0, 'X',
              selection: const TextSelection.collapsed(offset: 5));
          async.flushTimers();
          expect(
              controller.document
                  .collectStyle(4, 1)
                  .contains(ParchmentAttribute.bold),
              isTrue);
          controller.undo();
          expect(controller.document.toPlainText(), 'Memo\n');
        });
      });

      test('flushes a pending throttled snapshot before undoing', () {
        fakeAsync((async) {
          // Build "2x2\n3x3\n" and record it to history.
          controller.compose(Delta()..insert('2x2\n3x3'));
          async.flushTimers();
          // Delete the last line and record it: -> "2x2\n".
          controller.compose(Delta()
            ..retain(3)
            ..delete(4));
          async.flushTimers();
          expect(controller.document.toDelta(), Delta()..insert('2x2\n'));
          // Shrink again WITHIN the throttle window, so this snapshot is
          // still pending (no flushTimers): -> "2\n".
          controller.compose(Delta()
            ..retain(1)
            ..delete(2));
          expect(controller.document.toDelta(), Delta()..insert('2\n'));
          // Undo must flush the pending snapshot first, so it reverts the most
          // recent (un-recorded) edit and lands within bounds. Without the
          // flush the stack still tracks the larger "2x2\n" and the undo delta
          // is oversized for the live "2\n" document — re-inserting past the
          // end of the document (tripping the insert assertion, and with a
          // diff-based controller, Delta.diff's "non-document" error).
          controller.undo();
          expect(controller.document.toDelta(), Delta()..insert('2x2\n'));
          expect(controller.canUndo, true);
        });
      });

      group('historyState', () {
        late int historyNotifications;
        late int controllerNotifications;

        void listen(FleatherController c) {
          historyNotifications = 0;
          controllerNotifications = 0;
          c.historyState.addListener(() => historyNotifications++);
          c.addListener(() => controllerNotifications++);
        }

        test('updates when the throttled snapshot of replaceText lands', () {
          fakeAsync((async) {
            listen(controller);
            controller.replaceText(0, 0, 'Hello',
                selection: const TextSelection.collapsed(offset: 5));
            expect(historyNotifications, 0);
            async.elapse(throttleDuration);
            expect(
                controller.historyState.value, (canUndo: true, canRedo: false));
            expect(historyNotifications, 1);
            expect(controllerNotifications, 1);
          });
        });

        for (final notify in [true, false]) {
          test('updates after formatText with notify: $notify', () {
            fakeAsync((async) {
              final c = FleatherController(
                  document:
                      ParchmentDocument.fromDelta(Delta()..insert('Hello\n')));
              listen(c);
              c.formatText(0, 5, ParchmentAttribute.bold, notify: notify);
              async.elapse(throttleDuration);
              expect(c.historyState.value, (canUndo: true, canRedo: false));
              expect(historyNotifications, 1);
              expect(controllerNotifications, notify ? 1 : 0);
            });
          });
        }

        test('does not notify when availability is unchanged', () {
          fakeAsync((async) {
            controller.replaceText(0, 0, 'Hello',
                selection: const TextSelection.collapsed(offset: 5));
            async.elapse(throttleDuration);
            listen(controller);
            controller.replaceText(5, 0, ' world',
                selection: const TextSelection.collapsed(offset: 11));
            async.elapse(throttleDuration);
            expect(historyNotifications, 0);
          });
        });

        test('updates on undo, redo and a new edit that clears redo', () {
          fakeAsync((async) {
            controller.replaceText(0, 0, 'Hello',
                selection: const TextSelection.collapsed(offset: 5));
            async.elapse(throttleDuration);
            listen(controller);
            controller.undo();
            async.elapse(throttleDuration);
            expect(
                controller.historyState.value, (canUndo: false, canRedo: true));
            expect(historyNotifications, 1);
            controller.redo();
            async.elapse(throttleDuration);
            expect(
                controller.historyState.value, (canUndo: true, canRedo: false));
            expect(historyNotifications, 2);
            controller.undo();
            controller.replaceText(0, 0, 'Bye',
                selection: const TextSelection.collapsed(offset: 3));
            expect(
                controller.historyState.value, (canUndo: false, canRedo: true));
            async.elapse(throttleDuration);
            expect(
                controller.historyState.value, (canUndo: true, canRedo: false));
            expect(historyNotifications, 4);
          });
        });

        test('resets on clear', () {
          fakeAsync((async) {
            controller.replaceText(0, 0, 'Hello',
                selection: const TextSelection.collapsed(offset: 5));
            async.elapse(throttleDuration);
            listen(controller);
            controller.clear();
            expect(controller.historyState.value,
                (canUndo: false, canRedo: false));
            expect(historyNotifications, 1);
          });
        });

        test('is disposed with the controller', () {
          fakeAsync((async) {
            listen(controller);
            controller.replaceText(0, 0, 'Hello',
                selection: const TextSelection.collapsed(offset: 5));
            controller.dispose();
            async.elapse(throttleDuration);
            expect(historyNotifications, 0);
            expect(
                () => controller.historyState.addListener(() {}),
                throwsA(isA<StateError>().having((e) => e.message, 'message',
                    contains('was used after being disposed'))));
          });
        });
      });

      group('line breaks at the end of the document', () {
        // Types each [edit] (index, text) with the cursor after it, then
        // undoes and redoes everything twice, checking each recorded state.
        // When [throttled] is true all edits are merged into one history step.
        void expectUndoRedo(Delta document, List<(int, String)> edits,
            {bool throttled = false}) {
          fakeAsync((async) {
            controller = FleatherController(
                document: ParchmentDocument.fromDelta(document));
            controller.updateSelection(TextSelection.collapsed(
                offset: controller.document.length - 1));
            final states = [
              (controller.document.toDelta(), controller.selection)
            ];
            for (final (index, data) in edits) {
              controller.replaceText(index, 0, data,
                  selection:
                      TextSelection.collapsed(offset: index + data.length));
              if (!throttled) {
                async.flushTimers();
                states
                    .add((controller.document.toDelta(), controller.selection));
              }
            }
            if (throttled) {
              async.flushTimers();
              states.add((controller.document.toDelta(), controller.selection));
            }
            for (var round = 0; round < 2; round++) {
              for (var i = states.length - 2; i >= 0; i--) {
                controller.undo();
                expect(controller.document.toDelta(), states[i].$1);
                expect(controller.selection, states[i].$2);
              }
              for (var i = 1; i < states.length; i++) {
                controller.redo();
                expect(controller.document.toDelta(), states[i].$1);
                expect(controller.selection, states[i].$2);
              }
            }
          });
        }

        test('Enter at the end', () {
          expectUndoRedo(Delta()..insert('abc\n'), [(3, '\n')]);
        });

        test('Enter in an empty document', () {
          expectUndoRedo(Delta()..insert('\n'), [(0, '\n')]);
        });

        test('Enter on an empty last line', () {
          expectUndoRedo(Delta()..insert('abc\n\n'), [(4, '\n')]);
        });

        test('typing then Enter at the end', () {
          expectUndoRedo(Delta()..insert('abc\n'), [(3, 'd'), (4, '\n')]);
        });

        test('Enter then typing at the end', () {
          expectUndoRedo(Delta()..insert('abc\n'), [(3, '\n'), (4, 'x')]);
        });

        test('multiple Enters at the end', () {
          expectUndoRedo(
              Delta()..insert('abc\n'), [(3, '\n'), (4, '\n'), (5, '\n')]);
        });

        test('Enter at the end of a heading', () {
          fakeAsync((async) {
            final heading = Delta()
              ..insert('abc')
              ..insert('\n', {'heading': 1});
            controller = FleatherController(
                document: ParchmentDocument.fromDelta(heading));
            controller.replaceText(3, 0, '\n',
                selection: const TextSelection.collapsed(offset: 4));
            async.flushTimers();
            final twoLines = heading.concat(Delta()..insert('\n'));
            expect(controller.document.toDelta(), twoLines);
            for (var round = 0; round < 2; round++) {
              controller.undo();
              expect(controller.document.toDelta(), heading);
              expect(controller.selection,
                  const TextSelection.collapsed(offset: 3));
              // The redo also removes the heading from the last line break,
              // so its selection covers that line break.
              controller.redo();
              expect(controller.document.toDelta(), twoLines);
            }
          });
        });

        test('multiple Enters merged by the throttle', () {
          expectUndoRedo(
              Delta()..insert('abc\n'), [(3, '\n'), (4, '\n'), (5, '\n')],
              throttled: true);
        });
      });
    });

    group('autoformats', () {
      test('Link detection', () {
        const text = 'Some link https://fleather-editor.github.io';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, text);
        controller.replaceText(text.length, 0, ' ', selection: selection);
        final attributes = controller.document.toDelta().toList()[1].attributes;
        expect(attributes!.containsKey(ParchmentAttribute.link.key), isTrue);
        expect(controller.selection, selection);
      });

      test('History undo of link detection', () {
        fakeAsync((async) {
          const text = 'Some link https://fleather-editor.github.io';
          const selection = TextSelection.collapsed(offset: text.length);
          controller.replaceText(0, 0, text,
              selection:
                  const TextSelection.collapsed(offset: text.length - 1));
          async.flushTimers();
          controller.replaceText(text.length, 0, ' ', selection: selection);
          async.flushTimers();
          controller.undo();
          expect(controller.document.toDelta().length, 1);
          expect(controller.document.toDelta()[0].data,
              'Some link https://fleather-editor.github.io\n');
          expect(controller.document.toDelta()[0].attributes, isNull);
        });
      });

      test('Undo link detection', () {
        const text = 'Some link https://fleather-editor.github.io';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, text);
        controller.replaceText(text.length, 0, ' ', selection: selection);
        controller.replaceText(text.length, 1, '',
            selection: const TextSelection.collapsed(offset: text.length));
        final documentDelta = controller.document.toDelta();
        expect(documentDelta.length, 1);
        expect(documentDelta.first.attributes, isNull);
      });

      test('De-activate suggestion', () {
        const text = 'Some link https://fleather-editor.github.io';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, text);
        controller.replaceText(text.length, 0, ' ', selection: selection);
        controller.replaceText(text.length + 1, 0, ' ', selection: selection);
        controller.replaceText(text.length + 1, 1, '',
            selection: const TextSelection.collapsed(offset: text.length + 1));
        controller.replaceText(text.length, 1, '',
            selection: const TextSelection.collapsed(offset: text.length));
        final attributes = controller.document.toDelta().toList()[1].attributes;
        expect(attributes!.containsKey(ParchmentAttribute.link.key), isTrue);
        expect(controller.selection, selection);
      });

      test('No de-activation when receiving non text update', () {
        const text = 'Some link https://fleather-editor.github.io';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, text);
        controller.replaceText(text.length, 0, ' ', selection: selection);
        controller.replaceText(0, 0, '', selection: selection);
        controller.replaceText(text.length, 1, '',
            selection: const TextSelection.collapsed(offset: text.length));
        final expDelta = Delta()..insert('$text \n');
        expect(controller.document.toDelta(), expDelta);
        expect(controller.selection, selection);
      });

      test('Markdown shortcuts', () {
        const text = 'Some line\n*';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, '$text\n');
        controller.replaceText(text.length, 0, ' ', selection: selection);
        final attributes = controller.document.toDelta().toList()[1].attributes;
        expect(attributes!.containsKey(ParchmentAttribute.block.key), isTrue);
        expect(attributes[ParchmentAttribute.block.key],
            ParchmentAttribute.block.bulletList.value);
        expect(controller.selection,
            const TextSelection.collapsed(offset: text.length - 1));
      });

      test('Undo markdown shortcuts', () {
        const text = 'Some line\n*';
        const selection = TextSelection.collapsed(offset: text.length);
        controller.replaceText(0, 0, '$text\n');
        controller.replaceText(text.length, 0, ' ', selection: selection);
        controller.replaceText('Some line\n'.length - 1, 1, '',
            selection: const TextSelection.collapsed(offset: text.length));
        final documentDelta = controller.document.toDelta();
        expect(documentDelta.length, 1);
        expect(documentDelta.first.attributes, isNull);
        expect(
            controller.selection,
            const TextSelection.collapsed(
                offset: text.length + 1 /* added space*/));
      });
      test('Emoji shortcuts', () {
        controller.replaceText(0, 0, ':');
        controller.replaceText(1, 0, ')',
            selection: TextSelection.collapsed(offset: 1));
        expect(controller.document.toDelta(), Delta()..insert('😊\n'));
        expect(controller.selection,
            const TextSelection.collapsed(offset: '😊'.length));
      });

      test('Consecutive emoji shortcuts', () {
        controller.replaceText(0, 0, ':');
        controller.replaceText(1, 0, ')',
            selection: TextSelection.collapsed(offset: 1));
        controller.replaceText(2, 0, ':');
        controller.replaceText(3, 0, ')',
            selection: TextSelection.collapsed(offset: 3));
        expect(controller.document.toDelta(), Delta()..insert('😊😊\n'));
        expect(controller.selection,
            const TextSelection.collapsed(offset: '😊😊'.length));
      });

      test('Undo emoji shortcuts', () {
        controller.replaceText(0, 0, ':');
        controller.replaceText(1, 0, ')',
            selection: TextSelection.collapsed(offset: 1));
        controller.replaceText(0, '😊'.length, '',
            selection: const TextSelection.collapsed(offset: 0));
        expect(controller.document.toDelta(), Delta()..insert(':)\n'));
        expect(controller.selection, const TextSelection.collapsed(offset: 2));
      });
    });
  });

  group('Answer override placement', () {
    FleatherController controllerFor(Delta delta) =>
        FleatherController(document: ParchmentDocument.fromDelta(delta));

    List<String> lines(FleatherController controller) =>
        answerLines(controller.document.toDelta());

    test('Enter at the end of a line, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('Total')
          ..insert('\n', {'nc-answer': 'A'})
          ..insert('Tail\n'));
        controller.replaceText(5, 0, '\n',
            selection: const TextSelection.collapsed(offset: 6));
        async.flushTimers();
        expect(lines(controller), ['Total [A]', '', 'Tail']);
        controller.undo();
        expect(lines(controller), ['Total [A]', 'Tail']);
        controller.redo();
        expect(lines(controller), ['Total [A]', '', 'Tail']);
      });
    });

    test('divider from the toolbar on an annotated line, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('Total')
          ..insert('\n', {'nc-answer': 'A'})
          ..insert('Tail\n'));
        controller.replaceText(5, 0, BlockEmbed.horizontalRule,
            selection: const TextSelection.collapsed(offset: 7));
        async.flushTimers();
        expect(lines(controller), ['Total [A]', '<hr>', 'Tail']);
        controller.undo();
        expect(lines(controller), ['Total [A]', 'Tail']);
        controller.redo();
        expect(lines(controller), ['Total [A]', '<hr>', 'Tail']);
      });
    });

    test('divider on an empty annotated line, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('Intro\n')
          ..insert('\n', {'nc-answer': 'A'})
          ..insert('Tail\n'));
        controller.replaceText(6, 0, BlockEmbed.horizontalRule,
            selection: const TextSelection.collapsed(offset: 7));
        async.flushTimers();
        expect(lines(controller), ['Intro', '<hr>', 'Tail']);
        controller.undo();
        expect(lines(controller), ['Intro', ' [A]', 'Tail']);
        controller.redo();
        expect(lines(controller), ['Intro', '<hr>', 'Tail']);
      });
    });

    test('deleting a line break between two empty lines, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('Intro\n')
          ..insert('\n', {'nc-answer': 'A'})
          ..insert('\n', {'nc-answer': 'B'})
          ..insert('Tail\n'));
        controller.replaceText(6, 1, '',
            selection: const TextSelection.collapsed(offset: 6));
        async.flushTimers();
        expect(lines(controller), ['Intro', ' [A]', 'Tail']);
        controller.undo();
        expect(lines(controller), ['Intro', ' [A]', ' [B]', 'Tail']);
        controller.redo();
        expect(lines(controller), ['Intro', ' [A]', 'Tail']);
      });
    });

    test('Backspace at the start of an annotated line, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('abc\nTotal')
          ..insert('\n', {'nc-answer': 'A'}));
        controller.replaceText(3, 1, '',
            selection: const TextSelection.collapsed(offset: 3));
        async.flushTimers();
        expect(lines(controller), ['abcTotal [A]']);
        controller.undo();
        expect(lines(controller), ['abc', 'Total [A]']);
        controller.redo();
        expect(lines(controller), ['abcTotal [A]']);
      });
    });

    // A cut that starts mid-line keeps the lower line break, so the lower
    // override survives, like every other line attribute.
    test('cut across two annotated lines, undo and redo', () {
      fakeAsync((async) {
        final controller = controllerFor(Delta()
          ..insert('Top')
          ..insert('\n', {'nc-answer': 'A'})
          ..insert('Bottom')
          ..insert('\n', {'nc-answer': 'C'}));
        controller.replaceText(2, 5, '',
            selection: const TextSelection.collapsed(offset: 2));
        async.flushTimers();
        expect(lines(controller), ['Totom [C]']);
        controller.undo();
        expect(lines(controller), ['Top [A]', 'Bottom [C]']);
        controller.redo();
        expect(lines(controller), ['Totom [C]']);
      });
    });
  });
}
