import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/confignodescreen.dart';
import 'package:rnc/panel_calibration.dart';

const defaults = <String, dynamic>{
  'panel_brightness': 75,
  'panel_gamma_tenths': 10,
  'panel_red_gain': 100,
  'panel_green_gain': 100,
  'panel_blue_gain': 100,
};

class _Panel extends ConfigApi {
  _Panel() : super(Uri.parse, modern: true);
  final previews = <Settings>[], writes = <Settings>[];
  Settings active = {}, saved = {...defaults};
  bool live = true, fail = false;
  String? pattern;
  final actions = <String>[];

  @override
  Future<void> setPanelPattern(String name) async {
    actions.add(name);
    if (!fail) pattern = name;
  }

  @override
  Future<void> setPanelPrecision(bool enabled) async {
    saved['panel_precision'] = enabled ? 1 : 0;
  }

  Completer<void>? delay;

  @override
  Future<Settings> read(String file) async => file == 'directory'
      ? {'config/dmxnode': 'DMX Node'}
      : {
          ...saved,
          ...active,
          if (pattern != null) 'panel_pattern': pattern,
          if (live) 'panel_preview': active.isNotEmpty,
          'panel_state': 'live',
          'disable_merge_timeout': false,
        };

  @override
  Future<void> previewPanel(Settings calibration) async {
    previews.add(calibration);
    if (delay != null) await delay!.future;
    if (fail) throw Exception('unavailable');
    active = calibration;
  }

  @override
  Future<void> write(String file, Settings values) async {
    expect(file, 'config/dmxnode');
    writes.add(values);
    saved.addAll(values);
    active = {};
  }
}

Future<void> _open(WidgetTester t, _Panel panel) async {
  await t.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ConfigScreen(ipaddress: '192.0.2.1', api: panel, rgbPanel: true),
      ),
    ),
  );
  await t.pumpAndSettle();
}

void adjust(WidgetTester t, String key, double value) {
  t.widget<Slider>(find.byKey(ValueKey(key))).onChanged!(value);
}

const dual = {
  ...defaults,
  'panel_wiring': 8,
  'panel_independent': 0,
  'panel2_brightness': 75,
  'panel2_gamma_tenths': 10,
  'panel2_red_gain': 100,
  'panel2_green_gain': 100,
  'panel2_blue_gain': 100,
};

void main() {
  test('pulse counts on the right panel at 25% grey', () {
    final profile = {
      ...defaults,
      'panel_brightness': 100,
      'panel_red_gain': 39,
      'panel_green_gain': 33,
      'panel_blue_gain': 33,
    };
    expect(panelPwm(profile, 64, false), [7, 6, 6]);
    expect(panelPwm(profile, 64, true), [16, 14, 14]);
    expect(supportsHalfDuty(profile), isTrue);
    expect(supportsHalfDuty({...profile, 'panel_red_gain': 51}), isFalse);
  });

  testWidgets('half duty is a live action and respects calibration headroom', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1200, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..saved = {...dual, 'panel_precision': 0, 'panel_brightness': 50}
      ..pattern = 'grey50';
    await _open(t, panel);
    final button = find.byKey(const ValueKey('precision-mode'));
    expect(find.textContaining('RGB pulses  21 / 21 / 21'), findsOneWidget);
    await t.tap(button);
    await t.pumpAndSettle();
    expect(panel.saved['panel_precision'], 1);
    expect(find.textContaining('RGB pulses  42 / 42 / 42'), findsOneWidget);
    expect(panel.writes, isEmpty);
    expect(panel.previews, isEmpty);
    await t.tap(button);
    await t.pumpAndSettle();
    adjust(t, 'panel_brightness', 51);
    await t.pumpAndSettle();
    expect(t.widget<TextButton>(button).onPressed, isNull);
    expect(panel.previews.last.containsKey('panel_precision'), isFalse);
  });

  testWidgets('separate corrections follow chain order and preview together', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1200, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..saved = {...dual}
      ..pattern = 'off';
    await _open(t, panel);
    expect(find.byKey(const ValueKey('panel2_gamma_tenths')), findsNothing);
    await t.tap(find.byKey(const ValueKey('panel-pattern')));
    await t.pumpAndSettle();
    await t.tap(find.text('Panel matching · Grey + RGB').last);
    await t.pumpAndSettle();
    expect(panel.actions, ['match']);
    adjust(t, 'panel_red_gain', 81);
    await t.pumpAndSettle();
    await t.tap(find.text('Adjust separately'));
    await t.pumpAndSettle();
    expect(find.text('Panel 1 · Left'), findsOneWidget);
    expect(find.text('Panel 2 · Right'), findsOneWidget);
    expect(panel.active['panel2_red_gain'], 81);
    await t.tap(find.byKey(const ValueKey('edit-panel2_gamma_tenths')));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '2.1');
    await t.tap(find.text('Set'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_gamma_tenths'], 21);
    expect(panel.active['panel_gamma_tenths'], 10);
    await t.tap(find.text('Copy panel 1'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_gamma_tenths'], 10);
    adjust(t, 'panel2_brightness', 60);
    await t.pumpAndSettle();
    final expected = {
      ...dual,
      'panel_independent': 1,
      'panel_red_gain': 81,
      'panel2_red_gain': 81,
      'panel2_brightness': 60,
    }..remove('panel_wiring');
    expect(panel.active, expected);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(panel.writes.single, expected);
    expect(find.text('Save'), findsNothing);
    await t.tap(find.text('Adjust separately'));
    await t.pumpAndSettle();
    expect(panel.active, {
      ...defaults,
      'panel_red_gain': 81,
      'panel_independent': 0,
    });
    await t.tap(find.text('Revert'));
    await t.pumpAndSettle();
    expect(panel.active, isEmpty);
    expect(find.text('Panel 2 · Right'), findsOneWidget);
    expect(panel.pattern, 'match');
  });

  test(
    'relink omits inactive corrections and accepts mirrored readback',
    () async {
      final panel = _Panel()
        ..saved = {...dual, 'panel_independent': 1, 'panel2_gamma_tenths': 24};
      final file = ConfigFile(
        'config/dmxnode',
        await panel.read('config/dmxnode'),
        panel.write,
      );
      file.updateCalibration({'panel2_gamma_tenths': 27});
      file.updateCalibration({'panel_independent': 0});
      await file.save(verify: (_) async => {...dual, 'panel_preview': false});
      expect(panel.writes.single, {...defaults, 'panel_independent': 0});
      expect(file.dirty, isFalse);
      expect(file.draft['panel2_gamma_tenths'], 10);
    },
  );

  test('an ignored panel 2 correction stays pending', () async {
    final panel = _Panel()..saved = {...dual, 'panel_independent': 1};
    final initial = await panel.read('config/dmxnode');
    final file = ConfigFile('config/dmxnode', initial, panel.write);
    file.updateCalibration({'panel2_gamma_tenths': 27});
    await expectLater(
      file.save(verify: (_) async => initial),
      throwsFormatException,
    );
    expect(file.calibrationDirty, isTrue);
  });

  testWidgets('patterns are live actions independent of calibration and Save', (
    t,
  ) async {
    final panel = _Panel()..pattern = 'off';
    await _open(t, panel);
    expect(panel.actions, isEmpty);
    await t.tap(find.byKey(const ValueKey('panel-pattern')));
    await t.pumpAndSettle();
    await t.tap(find.text('Colour bars').last);
    await t.pumpAndSettle();
    expect(panel.actions, ['bars']);
    expect(find.text('Save'), findsNothing);
    adjust(t, 'panel_gamma_tenths', 21);
    await t.pumpAndSettle();
    await t.tap(find.text('Return to sACN'));
    await t.pumpAndSettle();
    expect(panel.actions, ['bars', 'off']);
    expect(panel.active['panel_gamma_tenths'], 21);
    expect(panel.writes, isEmpty);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(panel.writes.single, {...defaults, 'panel_gamma_tenths': 21});
    expect(find.text('Save'), findsNothing);
  });

  testWidgets('unconfirmed pattern keeps a way back to sACN', (t) async {
    await t.binding.setSurfaceSize(const Size(375, 690));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..pattern = 'off'
      ..fail = true;
    await _open(t, panel);
    await t.tap(find.byKey(const ValueKey('panel-pattern')));
    await t.pumpAndSettle();
    await t.tap(find.text('Greyscale ramp').last);
    await t.pumpAndSettle();
    expect(find.textContaining('Output unconfirmed'), findsOneWidget);
    expect(find.text('Return to sACN'), findsOneWidget);
    await t.tap(find.byTooltip('Refresh pattern'));
    await t.pumpAndSettle();
    expect(panel.actions, ['grey']);
    expect(find.textContaining('Output unconfirmed'), findsNothing);
    expect(panel.writes, isEmpty);
  });

  testWidgets('Revert does not stop a running pattern', (t) async {
    final panel = _Panel()
      ..pattern = 'sweep'
      ..active = {'panel_brightness': 50};
    await _open(t, panel);
    await t.tap(find.text('Revert'));
    await t.pumpAndSettle();
    expect(panel.previews.single, isEmpty);
    expect(panel.actions, isEmpty);
    expect(find.text('Moving line'), findsOneWidget);
    expect(find.text('Save'), findsNothing);
  });

  test('grey ramp scales gamma before channel gain and brightness', () {
    expect(
      panelSample({
        'panel_brightness': 50,
        'panel_gamma_tenths': 20,
        'panel_red_gain': 50,
        'panel_green_gain': 0,
      }, 128).toARGB32(),
      0xff100020,
    );
  });

  testWidgets('drag coalesces and Save waits for the active preview', (
    t,
  ) async {
    final panel = _Panel()..delay = Completer<void>();
    await _open(t, panel);
    expect(find.byType(Slider), findsNWidgets(5));
    adjust(t, 'panel_gamma_tenths', 16);
    adjust(t, 'panel_gamma_tenths', 22);
    await t.pump(const Duration(milliseconds: 60));
    expect(panel.previews.single, {...defaults, 'panel_gamma_tenths': 22});
    adjust(t, 'panel_green_gain', 80);
    await t.pump(const Duration(milliseconds: 90));
    expect(panel.previews, hasLength(1));
    await t.tap(find.text('Save'));
    await t.pump();
    expect(panel.writes, isEmpty);
    panel.delay!.complete();
    await t.pumpAndSettle();
    expect(panel.writes.single, {
      ...defaults,
      'panel_gamma_tenths': 22,
      'panel_green_gain': 80,
    });
    expect(panel.previews, hasLength(1));
    expect(find.text('Save'), findsNothing);
    expect(panel.pendingReboot, isEmpty);
  });

  testWidgets('Revert restores inherited preview and keeps unrelated edits', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1100, 800));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()..active = {'panel_red_gain': 0};
    await _open(t, panel);
    expect(find.text('Save'), findsOneWidget);
    expect(find.text('Initial'), findsOneWidget);
    await t.ensureVisible(find.byType(Switch));
    await t.tap(find.byType(Switch));
    await t.pumpAndSettle();
    await t.ensureVisible(find.text('Revert'));
    await t.tap(find.text('Revert'));
    await t.pumpAndSettle();
    expect(panel.previews.single, isEmpty);
    expect(find.text('Save'), findsOneWidget);
    expect(t.widget<Switch>(find.byType(Switch)).value, isTrue);
    expect(panel.writes, isEmpty);
  });

  testWidgets('gamma entry validates tenths and reverts after failed preview', (
    t,
  ) async {
    final panel = _Panel()..fail = true;
    await _open(t, panel);
    await t.tap(find.text('1.0'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '2.15');
    await t.tap(find.text('Set'));
    await t.pumpAndSettle();
    expect(panel.previews, isEmpty);
    await t.enterText(find.byType(TextFormField), '2.1');
    await t.tap(find.text('Set'));
    await t.pumpAndSettle();
    expect(panel.previews.single['panel_gamma_tenths'], 21);
    expect(find.text('Retry preview'), findsOneWidget);
    panel.fail = false;
    await t.tap(find.text('Retry preview'));
    await t.pumpAndSettle();
    expect(panel.active['panel_gamma_tenths'], 21);
    await t.tap(find.text('Discard'));
    await t.pumpAndSettle();
    expect(panel.active, isEmpty);
    expect(panel.writes, isEmpty);
  });

  testWidgets(
    'older panels stage changes locally and preserve brightness on neutral',
    (t) async {
      await t.binding.setSurfaceSize(const Size(375, 690));
      addTearDown(() => t.binding.setSurfaceSize(null));
      final panel = _Panel()..live = false;
      await _open(t, panel);
      adjust(t, 'panel_blue_gain', 0);
      await t.pumpAndSettle();
      expect(panel.previews, isEmpty);
      await t.ensureVisible(find.text('Neutral colour'));
      await t.pumpAndSettle();
      await t.tap(find.text('Neutral colour'));
      await t.pumpAndSettle();
      expect(find.text('75%'), findsOneWidget);
      expect(find.text('Save'), findsNothing);
    },
  );
}
