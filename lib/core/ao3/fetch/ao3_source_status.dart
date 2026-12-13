/// Reads the queue and the saved pages behind an AO3 reader.
library;

import 'ao3_queue_source.dart';
import 'page_source.dart';
import 'request_gate.dart';

/// The queue this reader uses, or null.
RequestGate? gateOf(Ao3PageSource source) =>
    source is Ao3QueueSource ? source.gate : null;

/// Forget the pages saved for a short time, so the next read is fresh.
void clearCachedPages(Ao3PageSource source) {
  if (source is Ao3QueueSource) {
    source.clearCache();
  }
}
