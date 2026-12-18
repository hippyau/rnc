import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/confignodescreen.dart';
import 'package:rnc/firmware_settings.dart';

class _Wall extends ConfigApi {
  _Wall() : super(Uri.parse, modern: true);
  final layout = <String, dynamic>{
    'panel_count': 2,
    'panel_wiring': 8,
    'start_universe': 1,
    'active_start_universe': 1,
    'universe_count': 25,
    'reboot_required': false,
  };
  final writes = <Settings>[];
  final patterns = <String>[];
  @override
  Future<Settings> read(String file) async => switch (file) {
    'directory' => {'config/dmxnode': 'DMX Node', 'config/e131': 'sACN'},
    'config/dmxnode' => {
      'panel_brightness': 100,
      'panel_pattern': patterns.isEmpty ? 'off' : patterns.last,
      'panel_refresh_count': 100,
      'panel_frame_count': 5,
      'panel_bottom_peak': 99,
    },
    'config/e131' => Map.of(layout),
    _ => throw StateError(file),
  };
  @override
  Future<void> write(String file, Settings values) async {
    expect(file, 'config/e131');
    writes.add(values);
    layout.addAll(values);
    layout['reboot_required'] = layout['panel_count'] != 2;
  }

  @override
  Future<void> setPanelPattern(String name) async {
    patterns.add(name);
  }
}

void _select(WidgetTester t, String label, int choice) {
  t.widget<DropdownButton<int>>(find.byKey(ValueKey(label))).onChanged!(choice);
}

Future<_Wall> _open(WidgetTester t) async {
  final wall = _Wall();
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConfigScreen(ipaddress: '192.0.2.1', api: wall, rgbPanel: true),
      ),
    ),
  );
  await t.pumpAndSettle();
  await t.tap(find.text('Panel layout'));
  await t.pumpAndSettle();
  return wall;
}

void main() {
  test('H3 diagnostic counters are excluded from settings writes', () {
    final status = {
      'panel_replaced': 1,
      'panel_partial': 2,
      'panel_rx_errors': 3,
      'panel_encode_max_us': 1400,
    };
    final spec = FirmwareSettings('config/dmxnode', status);
    for (final field in status.keys) {
      expect(spec.readOnly(field), isTrue);
    }
  });

  testWidgets(
    'front-view controls encode all 16 order and orientation combinations',
    (t) async {
      final wall = await _open(t);
      for (final portrait in [false, true]) {
        _select(t, 'Layout', portrait ? 2 : 1);
        await t.pumpAndSettle();
        for (int bits = 0; bits < 8; bits++) {
          _select(t, 'First connected', bits & 1);
          await t.pump();
          _select(t, portrait ? 'Left panel' : 'Top panel', (bits >> 1) & 1);
          await t.pump();
          _select(
            t,
            portrait ? 'Right panel' : 'Bottom panel',
            (bits >> 2) & 1,
          );
          await t.pump();
          final state = t.state<ConfigScreenState>(find.byType(ConfigScreen));
          expect(
            state.current!.draft['panel_wiring'],
            bits + (portrait ? 8 : 0),
          );
        }
      }
      expect(wall.writes, isEmpty);
      expect(wall.patterns, isEmpty);
    },
  );

  testWidgets(
    'alignment patterns preserve wiring edits, Save verifies wiring, off restores sACN',
    (t) async {
      await t.binding.setSurfaceSize(const Size(1280, 720));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final wall = await _open(t);
      _select(t, 'First connected', 1);
      await t.pump();
      _select(t, 'Left panel', 1);
      await t.pumpAndSettle();
      for (final name in ['grid', 'ramps']) {
        await t.tap(find.byKey(ValueKey('align-$name')));
        await t.pumpAndSettle();
        expect(wall.patterns.last, name);
        expect(wall.writes, isEmpty);
      }
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(wall.writes.single, {
        'panel_wiring': 11,
        'panel_count': 2,
        'start_universe': 1,
      });
      expect(wall.pendingReboot, isEmpty);
      expect(find.text('Save'), findsNothing);
      await t.tap(find.text('Return to sACN'));
      await t.pumpAndSettle();
      expect(wall.patterns, ['grid', 'ramps', 'off']);
    },
  );

  testWidgets(
    'changing the panel count keeps the running range and requires reboot',
    (t) async {
      await t.binding.setSurfaceSize(const Size(375, 740));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final wall = await _open(t);
      _select(t, 'Layout', 0);
      await t.pumpAndSettle();
      expect(find.textContaining('Reboot after saving'), findsOneWidget);
      await t.tap(find.text('Save'));
      await t.pumpAndSettle();
      expect(wall.pendingReboot, contains('sACN'));
      expect(wall.layout['panel_count'], 1);
      await t.drag(find.byType(ListView), const Offset(0, -360));
      await t.pumpAndSettle();
      expect(
        find.textContaining('Running sACN universes 1–25'),
        findsOneWidget,
      );
    },
  );

  test(
    'two panels need 25 universes and invalid layouts cannot be posted',
    () async {
      final wall = _Wall();
      final data = ConfigFile('config/e131', {
        ...wall.layout,
        'panel_count': 1,
        'universe_count': 13,
        'start_universe': 63987,
      }, wall.write);
      expect(data.firmware.validRange, isTrue);
      data.draft['panel_count'] = 2;
      expect(data.firmware.count, 25);
      expect(data.firmware.range('start_universe'), (1, 63975));
      await expectLater(data.save(), throwsFormatException);
      expect(wall.writes, isEmpty);
      data.draft['start_universe'] = 63975;
      expect(data.firmware.validRange, isTrue);
      await expectLater(
        data.save(verify: (_) async => {'panel_count': 1}),
        throwsFormatException,
      );
      expect(data.dirty, isTrue);
    },
  );

  test('telemetry never enters panel settings', () async {
    final values = await _Wall().read('config/dmxnode');
    expect(FirmwareSettings('config/dmxnode', values).payload(), {
      'panel_brightness': 100,
    });
  });
}
