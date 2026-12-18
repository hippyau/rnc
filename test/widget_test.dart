import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/discovery.dart';
import 'package:rnc/main.dart';
import 'package:rnc/nodes.dart';
import 'package:rnc/stringclean.dart';

class _TestNodes extends NodeRecords {
  @override
  Future<void> findDevices({List<DiscoverySource>? sources}) async {
    foundDevices['192.0.2.1'] = NodeRecord()
      ..name = 'Stage'
      ..type = 'LTC';
  }
}

class _PanelApi extends ConfigApi {
  _PanelApi() : super(Uri.parse, modern: true);
  final writes = <Settings>[];

  @override
  Future<Settings> read(String file) async => switch (file) {
    'directory' => {
      'config/network': 'Network',
      'config/rgbpanel': 'RGB Panel',
    },
    'config/rgbpanel' => {'cols': 64, 'rows': 32, 'type': 'HUB75'},
    'config/network' => {'use_static_ip': false, 'hostname': 'matrix'},
    _ => throw StateError('Unexpected section $file'),
  };

  @override
  Future<void> write(String file, Settings values) async {
    expect(file, 'config/network');
    writes.add(values);
  }
}

class _PanelNodes extends NodeRecords {
  final api = _PanelApi();
  bool available = false;
  @override
  Future<void> findDevices({List<DiscoverySource>? sources}) async {
    foundDevices['192.0.2.2'] = NodeRecord()
      ..name = 'Matrix'
      ..type = 'sACN E1.31'
      ..udpOnly = !available
      ..api = available ? api : null;
  }
}

void main() {
  test('preserves firmware colour channels including leading zeros', () {
    expect(HexColor.fromHex('000aff').toHex(), '#ff000aff');
    expect(
      HexColor.fromHex('#FF12AB34').toHex(leadingHashSign: false),
      'ff12ab34',
    );
  });
  testWidgets('displays a discovered node and its actions', (tester) async {
    final previous = nodes;
    addTearDown(() => nodes = previous);
    nodes = _TestNodes();
    await tester.pumpWidget(MyApp());
    await tester.pumpAndSettle();
    expect(find.text('Stage'), findsOneWidget);
    expect(find.text('192.0.2.1'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(find.text('Control'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    expect(find.text('Add node by IPv4 address'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(Icons.refresh));
    await tester.pumpAndSettle();
    expect(find.text('Stage'), findsOneWidget);
  });

  testWidgets('UDP-only panel exposes its advertised settings after refresh', (
    tester,
  ) async {
    final previous = nodes;
    addTearDown(() => nodes = previous);
    final panel = _PanelNodes();
    nodes = panel;
    await tester.pumpWidget(const MyApp());
    await tester.pumpAndSettle();
    expect(find.text('UDP discovery only'), findsOneWidget);
    expect(find.byTooltip('Device actions'), findsNothing);
    expect(find.text('Save'), findsNothing);
    panel.available = true;
    await tester.tap(find.text('Scan again'));
    await tester.pumpAndSettle();
    expect(find.text('HUB75'), findsOneWidget);
    expect(find.byTooltip('Device actions'), findsOneWidget);
    await tester.tap(find.text('Network'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    expect(panel.api.writes, isEmpty);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(panel.api.writes.single, {
      'use_static_ip': true,
      'hostname': 'matrix',
    });
  });
}
