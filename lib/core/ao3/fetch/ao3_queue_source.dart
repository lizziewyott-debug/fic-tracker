/// A reader with a queue and a page cache.
///
/// The settings page shows the queue and can ask for a fresh page. A reader
/// without these (a test fake, for example) simply has nothing to show.
library;

import 'page_source.dart';
import 'request_gate.dart';

abstract class Ao3QueueSource implements Ao3PageSource {
  RequestGate get gate;

  /// Forget the pages saved for a short time, so the next read is fresh.
  void clearCache();
}
