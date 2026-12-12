/// The selection model: taps, ranges, select all, and 10,000 ticks.
library;

import 'package:fic_tracker/core/library/selection.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  SelectionModel visible(List<int> ids) {
    final SelectionModel selection = SelectionModel();
    selection.setVisible(ids);
    return selection;
  }

  test('a tap ticks, and a second tap unticks', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.toggle(2);
    expect(selection.contains(2), isTrue);
    expect(selection.count, 1);
    expect(selection.anchor, 2);

    selection.toggle(2);
    expect(selection.contains(2), isFalse);
    expect(selection.count, 0);
  });

  test('selectOnly keeps one and moves the anchor', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.toggle(1);
    selection.selectOnly(3);
    expect(selection.ids, <int>{3});
    expect(selection.anchor, 3);
  });

  test('add and remove change the count by one', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.add(1);
    selection.add(1);
    expect(selection.count, 1);
    selection.remove(1);
    selection.remove(1);
    expect(selection.count, 0);
  });

  test('a range forwards ticks every fic between', () {
    final SelectionModel selection = visible(<int>[1, 2, 3, 4, 5]);
    selection.toggle(2);
    selection.selectRangeTo(4);
    expect(selection.ids, <int>{2, 3, 4});
  });

  test('a range backwards works the same way', () {
    final SelectionModel selection = visible(<int>[1, 2, 3, 4, 5]);
    selection.toggle(4);
    selection.selectRangeTo(2);
    expect(selection.ids, <int>{2, 3, 4});
  });

  test('a range with no anchor ticks only the fic I tapped', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.selectRangeTo(3);
    expect(selection.ids, <int>{3});
    expect(selection.anchor, 3);
  });

  test('a range to a fic that is not on screen still ticks it', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.toggle(1);
    selection.selectRangeTo(99);
    expect(selection.ids, <int>{1, 99});
  });

  test('select all on screen ticks only what is shown', () {
    final SelectionModel selection = visible(<int>[7, 8, 9]);
    selection.toggle(1);
    selection.selectAllVisible();
    expect(selection.ids, <int>{1, 7, 8, 9});
    expect(selection.anchor, 9);
  });

  test('select matching ticks fics that are not on screen', () {
    final SelectionModel selection = visible(<int>[1, 2]);
    final List<int> ids = List<int>.generate(1200, (int index) => index + 1);
    selection.selectMatching(ids);
    expect(selection.count, 1200);
    expect(selection.contains(1200), isTrue);
    expect(selection.anchor, 1200);
  });

  test('ordered ids follow the screen, then the rest', () {
    final SelectionModel selection = visible(<int>[3, 1, 2]);
    selection.toggle(1);
    selection.toggle(9);
    selection.toggle(3);
    expect(selection.orderedIds(), <int>[3, 1, 9]);
  });

  test('clear removes every tick and the anchor', () {
    final SelectionModel selection = visible(<int>[1, 2]);
    selection.toggle(1);
    selection.toggle(2);
    selection.clear();
    expect(selection.count, 0);
    expect(selection.anchor, isNull);
    expect(selection.isActive, isFalse);
  });

  test('keepOnly drops the fics that left the list', () {
    final SelectionModel selection = visible(<int>[1, 2, 3]);
    selection.selectMatching(<int>[1, 2, 3, 4]);
    selection.keepOnly(<int>{2, 4});
    expect(selection.ids, <int>{2, 4});
  });

  test('a listener hears every change', () {
    final SelectionModel selection = visible(<int>[1]);
    int heard = 0;
    selection.addListener(() => heard++);
    selection.toggle(1);
    selection.toggle(1);
    selection.clear();
    expect(heard, 2, reason: 'clear on an empty selection says nothing');
  });

  test('10,000 ticks and the order stay fast', () {
    final SelectionModel selection = SelectionModel();
    final List<int> ids = List<int>.generate(10000, (int index) => index + 1);
    selection.setVisible(ids);

    final Stopwatch watch = Stopwatch()..start();
    for (final int id in ids) {
      selection.toggle(id);
    }
    final List<int> ordered = selection.orderedIds();
    watch.stop();

    // ignore: avoid_print
    print('10,000 ticks and order: ${watch.elapsedMilliseconds} ms');
    expect(ordered.length, 10000);
    expect(watch.elapsed, lessThan(const Duration(seconds: 2)));
  });
}
