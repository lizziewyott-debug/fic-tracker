/// Ticks fics by dragging over them with the mouse.
///
/// It only listens to a mouse with the left button held, so a finger tap and
/// the mouse wheel work as before. A drag shorter than a few pixels is a plain
/// click, so a tap still opens the fic it lands on.
library;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';

class DragSelectController {
  DragSelectController({required this.onSelect});

  /// Called when the pointer reaches fics that are not ticked yet.
  final void Function(Set<int> ids) onSelect;

  final Map<int, GlobalKey> _keys = <int, GlobalKey>{};
  Offset? _start;
  bool _dragging = false;
  DateTime? _endedAt;

  bool get dragging => _dragging;

  /// True just after a drag, so a click that ends the drag opens nothing.
  bool get justDragged {
    final DateTime? at = _endedAt;
    return at != null &&
        DateTime.now().difference(at) < const Duration(milliseconds: 400);
  }

  /// The stable key of one fic on screen, so its place can be read.
  GlobalKey keyFor(int id) => _keys.putIfAbsent(id, () => GlobalKey());

  void begin(Offset global) {
    _start = global;
    _dragging = false;
  }

  void move(Offset global) {
    final Offset? start = _start;
    if (start == null) {
      return;
    }
    if (!_dragging) {
      if ((global - start).distance < 8) {
        return;
      }
      // Tick the fic the drag began on, then the one under the pointer.
      _dragging = true;
      final Set<int> from = idsAt(start);
      if (from.isNotEmpty) {
        onSelect(from);
      }
    }
    final Set<int> ids = idsAt(global);
    if (ids.isNotEmpty) {
      onSelect(ids);
    }
  }

  void end() {
    _start = null;
    _dragging = false;
    _endedAt = DateTime.now();
  }

  /// The fics whose place on screen holds this point.
  Set<int> idsAt(Offset global) {
    final Set<int> ids = <int>{};
    for (final MapEntry<int, GlobalKey> entry in _keys.entries) {
      final RenderObject? object =
          entry.value.currentContext?.findRenderObject();
      if (object is! RenderBox || !object.attached || !object.hasSize) {
        continue;
      }
      final Rect rect = object.localToGlobal(Offset.zero) & object.size;
      if (rect.contains(global)) {
        ids.add(entry.key);
      }
    }
    return ids;
  }
}

/// Watches the mouse over [child] and tells the controller about a drag.
class DragSelectRegion extends StatelessWidget {
  const DragSelectRegion({
    super.key,
    required this.controller,
    required this.child,
  });

  final DragSelectController controller;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (PointerDownEvent event) {
        if (event.kind == PointerDeviceKind.mouse &&
            event.buttons == kPrimaryMouseButton) {
          controller.begin(event.position);
        }
      },
      onPointerMove: (PointerMoveEvent event) {
        if (event.kind == PointerDeviceKind.mouse &&
            event.buttons == kPrimaryMouseButton) {
          controller.move(event.position);
        }
      },
      onPointerUp: (PointerUpEvent event) {
        if (event.kind == PointerDeviceKind.mouse) {
          controller.end();
        }
      },
      onPointerCancel: (PointerCancelEvent event) => controller.end(),
      child: child,
    );
  }
}

/// Names one fic's place on screen, so a drag can find it.
class DragSelectItem extends StatelessWidget {
  const DragSelectItem({
    super.key,
    required this.controller,
    required this.id,
    required this.child,
  });

  final DragSelectController controller;
  final int id;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return KeyedSubtree(key: controller.keyFor(id), child: child);
  }
}
