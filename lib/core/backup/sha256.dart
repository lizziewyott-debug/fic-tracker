/// SHA-256 of a byte list, as lower case hex.
library;

import 'dart:typed_data';

import 'package:crypto/crypto.dart';

String sha256Hex(List<int> bytes) {
  return sha256.convert(Uint8List.fromList(bytes)).toString();
}
