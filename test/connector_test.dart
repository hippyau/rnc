import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/connector.dart';
import 'package:rnc/nodes.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('connector follows the advertised device function', () {
    for (final (type, output, expected) in [
      ('LTC', 'DMX', Connector.ltc),
      ('Art-Net', 'DMX', Connector.dmx),
      ('sACN E1.31', 'RDM', Connector.dmx),
      ('sACN E1.31', 'RGB Panel', Connector.hub75),
      ('Art-Net', 'pixel', Connector.pixel),
      ('MIDI', 'TimeCode', Connector.midi),
      ('OSC', '', Connector.network),
    ]) {
      final node = NodeRecord()
        ..type = type
        ..outputType = output;
      expect(Connector.forNode(node), expected, reason: '$type / $output');
    }
  });

  test('every connector has a bundled image', () async {
    for (final connector in Connector.values) {
      expect(
        (await rootBundle.load(connector.asset)).lengthInBytes,
        greaterThan(0),
      );
    }
  });
}
