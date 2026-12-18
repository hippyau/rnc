import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/timecode.dart';

void main() {
  final packet = Uint8List.fromList([
    ...'Art-Net\x00'.codeUnits,
    0,
    0x97,
    0,
    14,
    0,
    0,
    23,
    3,
    2,
    1,
    0,
  ]);
  test('decodes ArtTimeCode frames in display order', () {
    expect(parseTimecode(packet), '01:02:03:23');
  });
  test('rejects truncated, unrelated and out-of-range packets', () {
    expect(parseTimecode(packet.sublist(0, 18)), isNull);
    expect(parseTimecode(Uint8List.fromList(packet)..[9] = 0x50), isNull);
    expect(parseTimecode(Uint8List.fromList(packet)..[14] = 24), isNull);
    expect(parseTimecode(Uint8List.fromList(packet)..[18] = 4), isNull);
  });
}
