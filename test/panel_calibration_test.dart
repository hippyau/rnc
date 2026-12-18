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

void main() {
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
