import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/confignodescreen.dart';
import 'package:rnc/firmware_settings.dart';
import 'package:rnc/section_profile.dart';
import 'package:rnc/setting_options.dart';

class Panel extends ConfigApi {
  Panel() : super(Uri.parse, modern: true);
  final writes = <Settings>[];
  @override
  Future<Settings> read(String file) async => switch (file) {
    'directory' => {
      'config/display': 'Display',
      'config/dmxnode': 'DMX Node',
      'config/e131': 'sACN',
    },
    'config/display' =>
      writes.isNotEmpty
          ? writes.last
          : {
              'title': 1,
              'ip_address': 2,
              'hostname': 3,
              'default_gateway': '',
              'intensity': 0,
            },
    'config/dmxnode' => {
      'panel_brightness': 100,
      'panel_state': 'waiting',
      'panel_peak': 0,
      'failsafe_timeout_ms': 2500,
      'node_name': '',
      'failsafe': 'hold',
      'disable_merge_timeout': false,
    },
    'config/e131' => {'start_universe': 1, 'universe_count': 13},
    'version' => {
      'version': '4.5',
      'board': 'Orange Pi Zero',
      'build': {'date': 'Dec 18 2026', 'time': '20:56:32'},
    },
    _ => throw StateError(file),
  };
  @override
  Future<void> write(String file, Settings values) async {
    writes.add(values);
  }
}

void main() {
  testWidgets('Version shows the build date and time separately', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfigScreen(ipaddress: '192.0.2.1', api: Panel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Version'));
    await tester.pumpAndSettle();
    for (final field in [
      '4.5',
      'Orange Pi Zero',
      'Build Date',
      '18 Dec 2026',
      'Build Time',
      '20:56:32',
    ]) {
      expect(find.text(field), findsOneWidget);
    }
    expect(find.text('Save'), findsNothing);
    await tester.tap(find.byTooltip('Filter settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'time');
    await tester.pumpAndSettle();
    expect(find.text('20:56:32'), findsOneWidget);
    expect(find.text('18 Dec 2026'), findsNothing);
  });

  test('field groups keep ports together and include unknown sections', () {
    expect(familyOf('config/dmxl6470/7'), Family.motors);
    expect(familyOf('motor3.txt'), Family.motors);
    expect(familyOf('config/future'), Family.other);
    expect(
      groupFields('config/dmxnode', [
        'direction_port_a',
        'label_port_b',
        'output_style_a',
        'future',
      ]),
      {
        'Port A': ['direction_port_a', 'output_style_a'],
        'Port B': ['label_port_b'],
        'Node & merging': ['future'],
      },
    );
    expect(
      fieldGroup('ltc.txt', 'start_hour'),
      fieldGroup('config/ltc', 'start_frame'),
    );
    expect(fieldGroup('ltc.txt', 'stop_hour'), 'Stop time');
  });

  test('static firmware controls respect the advertised section', () {
    expect(optionsFor('config/dmxmonitor', 'format')?.keys, [
      'hex',
      'pct',
      'dec',
    ]);
    expect(optionsFor('config/future', 'format'), isNull);
    expect(
      FirmwareSettings('config/dmxsend', {}).validate('slots_count', '511'),
      isNotNull,
    );
    expect(
      FirmwareSettings('config/showfile', {'loop': 0}).toggle('loop'),
      isTrue,
    );
    expect(
      FirmwareSettings('config/ltc', {
        'skip_seconds': 1,
      }).toggle('skip_seconds'),
      isFalse,
    );
    expect(
      FirmwareSettings('config/dmxpca9685', {}).range('led_pwm_frequency'),
      (24, 1526),
    );
  });

  testWidgets('panel opens on output and filtering leaves edits intact', (
    tester,
  ) async {
    final device = Panel();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfigScreen(
            ipaddress: '192.0.2.1',
            api: device,
            rgbPanel: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Output & signal loss'), findsOneWidget);
    expect(find.text('2.5 s'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Filter settings'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'brightness');
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.byType(Switch), findsNothing);
    expect(find.text('Save'), findsOneWidget);
    await tester.tap(find.byTooltip('Clear filter'));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(device.writes, isEmpty);
  });

  testWidgets('compact chooser switches sections on a phone-sized screen', (
    tester,
  ) async {
    await tester.binding.setSurfaceSize(const Size(375, 690));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfigScreen(ipaddress: '192.0.2.1', api: Panel()),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Browse sections'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('DMX Node'));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsOneWidget);
    expect(find.text('Output & signal loss'), findsOneWidget);
  });

  test(
    'read back retains only ignored changes and refreshes panel state',
    () async {
      final device = Panel();
      final data = ConfigFile(
        'config/dmxnode',
        await device.read('config/dmxnode'),
        device.write,
      );
      data.draft['panel_brightness'] = 45;
      data.draft['failsafe'] = 'off';
      await data.save(
        verify: (file) async => {
          ...await device.read(file),
          'panel_brightness': 45,
          'panel_state': 'active',
        },
      );
      expect(data.changed, ['failsafe']);
      expect(data.draft['panel_state'], 'active');
      expect(data.draft['failsafe'], 'off');
      expect(data.confirmed['failsafe'], 'hold');
      expect(device.writes, hasLength(1));
    },
  );

  test('section and field determine how changes apply', () {
    expect(
      FirmwareSettings('ldisplay.txt', {}).mode('intensity'),
      ApplyMode.reboot,
    );
    final display = FirmwareSettings('config/ltcdisplays', {});
    expect(display.mode('oled_intensity'), ApplyMode.live);
    expect(display.mode('rotary_fullstep'), ApplyMode.reboot);
    expect(display.mode('future'), ApplyMode.unknown);
    final net = FirmwareSettings('config/network', {
      'ip_address': '192.168.0.1',
      'secondary_ip': '2.3.4.5',
    });
    expect(net.labels, isEmpty);
    expect(net.validate('ip_address', '192.168.1.256'), isNotNull);
    expect(net.payload(), {'ip_address': '192.168.0.1'});
    final legacy = FirmwareSettings('display.txt', {
      'ip_address': 1,
      'hostname': 2,
    });
    expect(legacy.labelAt(1), 'ip_address');
    expect(legacy.mode('ip_address'), ApplyMode.reboot);
  });
  test('panel telemetry and universe count are never posted', () async {
    final panel = Panel();
    final dmx = FirmwareSettings(
      'config/dmxnode',
      await panel.read('config/dmxnode'),
    );
    expect(dmx.payload(), {
      'panel_brightness': 100,
      'node_name': '',
      'failsafe': 'hold',
      'disable_merge_timeout': false,
    });
    expect(dmx.validate('panel_brightness', '0'), isNotNull);
    expect(dmx.validate('panel_brightness', '100'), isNull);
    final sacn = FirmwareSettings(
      'config/e131',
      await panel.read('config/e131'),
    );
    expect(sacn.validate('start_universe', '63988'), isNotNull);
    expect(sacn.validate('start_universe', '63987'), isNull);
    expect(sacn.payload(), {'start_universe': 1});
  });
  testWidgets('row labels swap locally and unused rows are encoded as zero', (
    tester,
  ) async {
    final panel = Panel();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ConfigScreen(ipaddress: '192.0.2.1', api: panel),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Row 6'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('display-row-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('IP Address').last);
    await tester.pumpAndSettle();
    expect(panel.writes, isEmpty);
    expect(find.textContaining('No reboot'), findsOneWidget);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(panel.writes.single, {
      'title': 2,
      'ip_address': 1,
      'hostname': 3,
      'default_gateway': 0,
      'intensity': 0,
    });
    expect(panel.pendingReboot, isEmpty);
    expect(find.text('Save'), findsNothing);
  });
  testWidgets(
    'panel has restricted failsafe options and validated universe range',
    (tester) async {
      final panel = Panel();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ConfigScreen(ipaddress: '192.0.2.1', api: panel),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('DMX Node'));
      await tester.pumpAndSettle();
      expect(find.byTooltip('Read only'), findsNWidgets(3));
      await tester.tap(find.text('Hold last frame'));
      await tester.pumpAndSettle();
      expect(find.text('Playback'), findsNothing);
      await tester.tap(find.text('Blackout').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('sACN'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextFormField), '63988');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();
      expect(find.textContaining('whole number'), findsOneWidget);
      await tester.enterText(find.byType(TextFormField), '63987');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();
      expect(find.textContaining('63987–63999'), findsOneWidget);
      expect(panel.writes, isEmpty);
    },
  );
}
