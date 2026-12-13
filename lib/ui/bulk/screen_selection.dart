/// Ticking fics on any screen that lists them, with one bar of actions.
///
/// A screen that uses this mixin gets:
/// - a plain tap that opens the fic, and Ctrl-click, Shift-click, a long press
///   or a mouse drag that ticks it instead;
/// - the ticked fics, read with their authors and tags for the action dialogs;
/// - the "N fics selected" bar, which runs one batch and offers Undo.
library;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../app.dart';
import '../../core/library/bulk_actions.dart';
import '../../core/library/bulk_edit.dart';
import '../../core/library/selection.dart';
import '../../core/models/work.dart';
import 'bulk_bar.dart';
import 'drag_select.dart';
import '../../core/i18n/strings.dart';

mixin BulkListSelection<T extends StatefulWidget> on State<T> {
  final SelectionModel selection = SelectionModel();

  late final DragSelectController drag =
      DragSelectController(onSelect: _dragSelected);

  /// The ticked fics, with their authors and tags.
  List<Work> bulkWorks = const <Work>[];

  /// The last batch, so Undo can be offered again.
  BulkUndo? lastUndo;

  /// Read the list again after a batch. A screen overrides this.
  Future<void> onBulkDone() async {}

  /// Tells the bar which fics are on screen, in the order I see them.
  void bindShown(List<int> ids) => selection.setVisible(ids);

  void _dragSelected(Set<int> ids) {
    bool added = false;
    for (final int id in ids) {
      if (!selection.contains(id)) {
        selection.add(id);
        added = true;
      }
    }
    if (added) {
      loadSelected();
    }
  }

  /// Reads the ticked fics again, so a dialog can show their values.
  Future<void> loadSelected() async {
    if (!mounted) {
      return;
    }
    if (selection.count == 0) {
      setState(() => bulkWorks = const <Work>[]);
      return;
    }
    final List<Work> works =
        await AppScope.of(context).workDao.findByIds(selection.orderedIds());
    if (mounted) {
      setState(() => bulkWorks = works);
    }
  }

  /// Ticks or unticks one fic. Nothing is changed yet.
  void toggleBulk(Work work) {
    final int? id = work.id;
    if (id == null) {
      return;
    }
    selection.toggle(id);
    loadSelected();
  }

  /// True when a tap on this fic should open it.
  ///
  /// Ctrl-click (Cmd-click on a Mac) ticks one fic. Shift-click ticks every fic
  /// from the last one I ticked to this one. A mouse drag ticks as it goes.
  bool tapOpensId(int id) {
    if (drag.justDragged) {
      return false;
    }
    final HardwareKeyboard keys = HardwareKeyboard.instance;
    if (keys.isShiftPressed) {
      selection.selectRangeTo(id);
      loadSelected();
      return false;
    }
    if (keys.isControlPressed || keys.isMetaPressed || selection.isActive) {
      selection.toggle(id);
      loadSelected();
      return false;
    }
    return true;
  }

  bool tapOpens(Work work) {
    final int? id = work.id;
    return id != null && tapOpensId(id);
  }

  Future<void> clearSelection() async {
    selection.clear();
    if (mounted) {
      setState(() => bulkWorks = const <Work>[]);
    }
  }

  /// After a batch: read the list again and offer Undo.
  Future<void> afterBulk(BulkRun run) async {
    final BulkUndo? undo = run.undo;
    selection.clear();
    if (mounted) {
      setState(() {
        lastUndo = undo;
        bulkWorks = const <Work>[];
      });
    }
    await onBulkDone();
    if (!mounted) {
      return;
    }
    final ScaffoldMessengerState messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(run.changed
          ? run.summary
          : tr('screen.bulk.screen.selection.nothing_needed_to_change')),
      action: undo == null
          ? null
          : SnackBarAction(
              label: tr('screen.bulk.bulk.bar.undo'),
              onPressed: () async {
                await undo.apply();
                await onBulkDone();
              },
            ),
    ));
  }

  /// Ticks every fic the current list holds, including the ones not on screen.
  Future<int> selectAllInList(List<int> ids) async {
    selection.selectMatching(ids);
    await loadSelected();
    return ids.length;
  }

  /// The bar, ready to place above the list.
  Widget bulkBar({
    List<String> columns = const <String>[],
    int selectAllCount = 0,
    Future<int> Function()? onSelectAll,
  }) {
    return BulkBar(
      selection: selection,
      works: bulkWorks,
      columnNames: columns,
      selectAllCount: selectAllCount,
      onSelectAll: onSelectAll,
      onRun: (BulkRun run) {
        afterBulk(run);
      },
      onClear: () {
        clearSelection();
      },
    );
  }

  /// Wraps the list, so a mouse drag over it ticks fics.
  Widget dragRegion(Widget child) =>
      DragSelectRegion(controller: drag, child: child);

  /// Names one fic's place on screen, so a drag can find it.
  Widget dragItem(int id, Widget child) =>
      DragSelectItem(controller: drag, id: id, child: child);
}
