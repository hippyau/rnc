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
  bool live = true, fail = false, offline = false;
  String? pattern;
  final actions = <String>[];

  @override
  Future<void> setPanelPattern(String name) async {
    actions.add(name);
    if (offline) throw TimeoutException("offline");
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
  testWidgets('lost connection hides stale matching controls until retry', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1100, 960));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..saved = {...dual, 'panel_independent': 1}
      ..pattern = 'off'
      ..offline = true;
    await _open(t, panel);
    await t.tap(find.text('Match panels'));
    await t.pumpAndSettle();
    expect(panel.actions, ['grey25']);
    expect(find.textContaining('Request to 192.0.2.1 failed'), findsOneWidget);
    expect(find.textContaining('Matching paused'), findsOneWidget);
    expect(find.byType(Slider), findsNothing);
    panel.offline = false;
    await t.tap(find.text('25% grey'));
    await t.pumpAndSettle();
    expect(find.textContaining('Matching paused'), findsNothing);
    expect(find.byKey(const ValueKey('panel2_brightness')), findsOneWidget);
    expect(panel.writes, isEmpty);
  });

  testWidgets('match either panel by PWM step and return to previous pattern', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1200, 1000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..saved = {
        ...dual,
        'panel_wiring': 9,
        'panel_precision': 0,
        for (final prefix in ['panel', 'panel2']) ...{
          '${prefix}_brightness_tenths': 750,
          '${prefix}_gamma_hundredths': 100,
          for (final c in ['red', 'green', 'blue'])
            '${prefix}_${c}_gain_tenths': 1000,
        },
      }
      ..pattern = 'ramps';
    await _open(t, panel);
    Future<void> tap(String text) async {
      await t.tap(find.text(text).last);
      await t.pumpAndSettle();
    }

    await tap('Match panels');
    expect(panel.active['panel_independent'], 1);
    expect(panel.pattern, 'grey25');
    await tap('75% grey');
    expect(panel.pattern, 'grey75');
    expect(find.text('Reference · Panel 1 · Right'), findsOneWidget);
    expect(find.byKey(const ValueKey('panel_brightness_tenths')), findsNothing);
    await t.tap(find.byKey(const ValueKey('pulse--1')));
    await t.pumpAndSettle();
    final b = panel.active['panel2_brightness_tenths'] as int;
    int pulses(int n) =>
        panelPwm({'panel_brightness_tenths': n}, 191, false).first;
    expect(pulses(b), lessThan(pulses(750)));
    expect(pulses(b + 1), pulses(750));
    expect(panel.active['panel_brightness_tenths'], 750);
    await tap('Panel 1 · Right');
    await tap('Red');
    expect(panel.pattern, 'red');
    adjust(t, 'panel_red_gain_tenths', 927);
    await tap('50% grey');
    expect(panel.active['panel_red_gain_tenths'], 927);
    expect(panel.active['panel2_red_gain_tenths'], 1000);
    adjust(t, 'panel_gamma_hundredths', 111);
    await tap('Check bands');
    expect(panel.active['panel_gamma_hundredths'], 111);
    expect(panel.active['panel2_brightness_tenths'], b);
    await tap('Finish matching');
    expect(panel.pattern, 'ramps');
    expect(panel.writes, isEmpty);
    expect(find.text('Save'), findsOneWidget);
  });

  testWidgets('fractional calibration previews and saves only fine keys', (
    t,
  ) async {
    await t.binding.setSurfaceSize(const Size(1200, 1200));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()
      ..saved = {
        ...dual,
        'panel_independent': 1,
        'panel_precision': 0,
        for (final prefix in ['panel', 'panel2']) ...{
          '${prefix}_brightness_tenths': 750,
          '${prefix}_gamma_hundredths': 100,
          for (final c in ['red', 'green', 'blue'])
            '${prefix}_${c}_gain_tenths': 1000,
        },
      }
      ..pattern = 'grey50';
    await _open(t, panel);
    Finder control(String key) => find.byKey(ValueKey(key));
    expect(control('panel_brightness'), findsNothing);
    await t.tap(control('decrease-panel2_green_gain_tenths'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_green_gain_tenths'], 999);
    expect(panel.active['panel_green_gain_tenths'], 1000);
    expect(find.text('99.9%'), findsOneWidget);
    await t.tap(control('edit-panel2_gamma_hundredths'));
    await t.pumpAndSettle();
    await t.enterText(find.byType(TextFormField), '1.13');
    await t.tap(find.text('Set'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_gamma_hundredths'], 113);
    await t.tap(control('increase-panel_brightness_tenths'));
    await t.pumpAndSettle();
    expect(panel.active['panel_brightness_tenths'], 751);
    await t.tap(find.text('Save'));
    await t.pumpAndSettle();
    expect(panel.writes.single['panel2_green_gain_tenths'], 999);
    expect(panel.writes.single.containsKey('panel2_green_gain'), isFalse);
    expect(panel.writes.single.length, 11);
    expect(find.text('Save'), findsNothing);
    await t.tap(find.text('Copy panel 1'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_gamma_hundredths'], 100);
    expect(panel.active['panel2_brightness_tenths'], 751);
  });

  testWidgets('fine controls change one panel in firmware steps', (t) async {
    await t.binding.setSurfaceSize(const Size(1200, 1100));
    addTearDown(() => t.binding.setSurfaceSize(null));
    final panel = _Panel()..saved = {...dual, 'panel_independent': 1};
    await _open(t, panel);
    Finder control(String name) => find.byKey(ValueKey(name));
    expect(
      t.widget<IconButton>(control('increase-panel2_red_gain')).onPressed,
      isNull,
    );
    expect(
      t.widget<IconButton>(control('decrease-panel2_gamma_tenths')).onPressed,
      isNull,
    );
    await t.tap(control('panel2_red_gain'));
    await t.pumpAndSettle();
    expect(panel.previews, isEmpty);
    await t.tap(control('decrease-panel2_red_gain'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_red_gain'], 99);
    expect(panel.active['panel_red_gain'], 100);
    await t.tap(control('increase-panel2_gamma_tenths'));
    await t.pumpAndSettle();
    expect(panel.active['panel2_gamma_tenths'], 11);
    expect(find.text('1.1'), findsOneWidget);
    final drag = await t.startGesture(
      t.getCenter(control('edit-panel2_brightness')),
    );
    await drag.moveBy(const Offset(-20, 0));
    await t.pump(const Duration(milliseconds: 80));
    expect(panel.active['panel2_brightness'], 74);
    await drag.moveBy(const Offset(-12, 0));
    await drag.up();
    await t.pumpAndSettle();
    expect(panel.active['panel2_brightness'], 73);
    expect(panel.active['panel_brightness'], 75);
    expect(panel.writes, isEmpty);
  });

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
