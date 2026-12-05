import 'package:flutter/services.dart';
import 'package:parchment/parchment.dart';

/// Encapsulates clipboard data
///
/// One of the properties should be non-null or null should be returned
/// from [FleatherCustomClipboardGetData].
/// When pasting data in editor, [delta] has precedence over [plainText].
class FleatherClipboardData {
  final String? plainText;
  final Delta? delta;

  FleatherClipboardData({this.plainText, this.delta})
      : assert(plainText != null || delta != null);

  bool get hasDelta => delta != null;

  bool get hasPlainText => plainText != null;

  bool get isEmpty => !hasPlainText && !hasDelta;
}

/// Applies a clipboard read to a selection. An optional `deletion` replaces
/// the usual contiguous selection deletion. It is a delta of retains and
/// deletes over the current document. Insertion uses the mapped selection start.
typedef ApplyClipboardPaste = void Function(
  FleatherClipboardData data,
  TextSelection selection, {
  Delta? deletion,
});

/// Deletes the selected ranges in [selection] using Parchment's delete rules.
Delta deletePasteSelection(ParchmentDocument document, Delta selection) {
  final ranges = <TextRange>[];
  var offset = 0;
  for (final op in selection.toList()) {
    final end = offset + op.length;
    if (op.isDelete) ranges.add(TextRange(start: offset, end: end));
    offset = end;
  }

  // Later deletions leave the offsets of the earlier ranges intact.
  var change = Delta();
  for (final range in ranges.reversed) {
    change = change.compose(document.delete(range.start, range.end - range.start));
  }
  return change;
}

/// An abstract class for getting and setting data to clipboard
abstract class ClipboardManager {
  const ClipboardManager();

  Future<void> setData(FleatherClipboardData data);

  Future<FleatherClipboardData?> getData();

  /// Reads the clipboard and applies its contents synchronously once ready.
  /// Override to track the selection while the read is pending.
  Future<void> readForPaste(
    TextSelection selection,
    ApplyClipboardPaste apply,
  ) async {
    final data = await getData();
    if (data != null && !data.isEmpty) apply(data, selection);
  }
}

/// A [ClipboardManager] which only handles reading and setting
/// of [FleatherClipboardData.plainText] and used by default in editor.
class PlainTextClipboardManager extends ClipboardManager {
  const PlainTextClipboardManager();

  @override
  Future<void> setData(FleatherClipboardData data) async {
    if (data.hasPlainText) {
      await Clipboard.setData(ClipboardData(text: data.plainText!));
    }
  }

  @override
  Future<FleatherClipboardData?> getData() =>
      Clipboard.getData(Clipboard.kTextPlain).then((data) => data?.text != null
          ? FleatherClipboardData(plainText: data!.text!)
          : null);
}

/// Used by [FleatherCustomClipboardManager] to get clipboard data.
///
/// Null should be returned in case clipboard has no data
/// or data is invalid and both [FleatherClipboardData.plainText]
/// and [FleatherClipboardData.delta] are null.
typedef FleatherCustomClipboardGetData = Future<FleatherClipboardData?>
    Function();

/// Used by [FleatherCustomClipboardManager] to set clipboard data.
typedef FleatherCustomClipboardSetData = Future<void> Function(
    FleatherClipboardData data);

/// A [ClipboardManager] which delegates getting and setting data to user and
/// can be used to have rich clipboard.
final class FleatherCustomClipboardManager extends ClipboardManager {
  final FleatherCustomClipboardGetData _getData;
  final FleatherCustomClipboardSetData _setData;

  const FleatherCustomClipboardManager({
    required FleatherCustomClipboardGetData getData,
    required FleatherCustomClipboardSetData setData,
  })  : _getData = getData,
        _setData = setData;

  @override
  Future<void> setData(FleatherClipboardData data) => _setData(data);

  @override
  Future<FleatherClipboardData?> getData() => _getData();
}
