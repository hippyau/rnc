import 'package:flutter_colorpicker/flutter_colorpicker.dart' show ColorPicker;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/confignodescreen.dart';

class _Device extends ConfigApi {
  _Device() : super(Uri.parse);
  final writes = <Settings>[];
  final previews = <(String, String)>[];
  @override
  Future<void> previewColour(String key, String hex) async =>
      previews.add((key, hex));
  @override
  Future<Settings> read(String file) async => file == 'directory'
      ? {'ldisplay.txt': 'Display', 'network.txt': 'Network'}
      : {
          'colour_time': '06ff00',
          'colour_colon': '002fff',
          'enable_foo': 0,
          'intensity': 30,
        };

  @override
  Future<void> write(String file, Settings values) async {
    expect(file, 'ldisplay.txt');
    writes.add(values);
  }
}

Widget app(Widget child) => MaterialApp(
  // The colour picker uses the SDK Material library.
  // ignore: deprecated_member_use
  builder: (_, child) => MaterialUiCompatibilityBridge(child: child!),
  home: Scaffold(body: child),
);

void main() {
  test('failed save retains all pending settings', () async {
    final file = ConfigFile('ldisplay.txt', {
      'colour_time': '000102',
      'intensity': 2,
    }, (_, _) async => throw Exception('No reply'));
    file.draft['intensity'] = 3;
    file.draft['colour_time'] = '123456';
    await expectLater(file.save(), throwsException);
    expect(file.confirmed['colour_time'], '000102');
    expect(file.draft['colour_time'], '123456');
    expect(file.dirty, isTrue);
  });

  Future<void> choosePreset(WidgetTester tester) async {
    await tester.tap(find.text('#06FF00'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('#00FF00'));
    await tester.tap(find.byTooltip('#00FF00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'Colon previews coalesce and cancel, undo and discard restore the correct value',
    (tester) async {
      final device = _Device();
      await tester.pumpWidget(
        app(ConfigScreen(ipaddress: '192.0.2.1', api: device)),
      );
      await tester.pumpAndSettle();
      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Future<void> pick() async {
        await tap(find.text('#002FFF'));
        final picker = tester.widget<ColorPicker>(find.byType(ColorPicker));
        picker.onColorChanged(const Color(0xff012345));
        picker.onColorChanged(const Color(0xff00ff00));
        await tester.pump(const Duration(milliseconds: 100));
      }

      await pick();
      expect(device.previews, [('colour_colon', '00ff00')]);
      await tap(find.text('Cancel'));
      expect(device.previews.last, ('colour_colon', '002fff'));
      expect(find.text('Save'), findsNothing);
      await pick();
      await tap(find.text('Done'));
      await tap(find.text('#00FF00'));
      await tap(find.byTooltip('#FF9100'));
      expect(device.previews.last, ('colour_colon', 'ff9100'));
      await tap(find.text('Cancel'));
      expect(device.previews.last, ('colour_colon', '00ff00'));
      await tap(find.byTooltip('Undo Colon to #002FFF'));
      expect(device.previews.last, ('colour_colon', '002fff'));
      await pick();
      await tap(find.text('Done'));
      await tap(find.text('Discard'));
      expect(device.previews.last, ('colour_colon', '002fff'));
      await pick();
      await tap(find.text('Done'));
      await tap(find.text('Network'));
      await tap(find.text('Discard').last);
      expect(device.previews.last, ('colour_colon', '002fff'));
      expect(device.writes, isEmpty);
    },
  );

  testWidgets('Time and Colon restore and save independently', (tester) async {
    final device = _Device();
    await tester.pumpWidget(
      app(ConfigScreen(ipaddress: '192.0.2.1', api: device)),
    );
    await tester.pumpAndSettle();
    Future<void> changeBoth() async {
      await choosePreset(tester);
      await tester.tap(find.text('#002FFF'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byTooltip('#FF9100'));
      await tester.tap(find.byTooltip('#FF9100'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
    }

    await changeBoth();
    expect(device.previews, [
      ('colour_time', '00ff00'),
      ('colour_colon', 'ff9100'),
    ]);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(device.previews.skip(2), [
      ('colour_time', '06ff00'),
      ('colour_colon', '002fff'),
    ]);
    await changeBoth();
    expect(device.writes, isEmpty);
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(device.writes.single['colour_time'], '00ff00');
    expect(device.writes.single['colour_colon'], 'ff9100');
    expect(device.pendingReboot, isEmpty);
    expect(device.previews.skip(6), [
      ('colour_time', '00ff00'),
      ('colour_colon', 'ff9100'),
    ]);
  });

  testWidgets('Colon saves through the display file only on Save', (
    tester,
  ) async {
    final device = _Device();
    await tester.pumpWidget(
      app(ConfigScreen(ipaddress: '192.0.2.1', api: device)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#002FFF'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byTooltip('#00FF00'));
    await tester.tap(find.byTooltip('#00FF00'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(device.writes, isEmpty);
    expect(device.previews.last, ('colour_colon', '00ff00'));
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(device.writes.single['colour_colon'], '00ff00');
    expect(device.pendingReboot, isEmpty);
    expect(find.text('Save'), findsNothing);
  });

  testWidgets(
    'Time previews live and Save persists the full section with other edits',
    (tester) async {
      final device = _Device();
      await tester.pumpWidget(
        app(ConfigScreen(ipaddress: '192.0.2.1', api: device)),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byType(Switch));
      await tester.pumpAndSettle();
      await choosePreset(tester);
      expect(device.writes, isEmpty);
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle();
      expect(device.previews, [
        ('colour_time', '00ff00'),
        ('colour_time', '00ff00'),
      ]);
      expect(device.writes.single, {
        'colour_time': '00ff00',
        'colour_colon': '002fff',
        'enable_foo': 1,
        'intensity': 30,
      });
      expect(device.pendingReboot, contains('Display'));
      expect(find.text('Save'), findsNothing);
    },
  );

  testWidgets('picker, individual undo and discard never persist changes', (
    tester,
  ) async {
    final device = _Device();
    await tester.pumpWidget(
      app(ConfigScreen(ipaddress: '192.0.2.1', api: device)),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('#06FF00'));
    await tester.pumpAndSettle();
    tester
        .widget<ColorPicker>(find.byType(ColorPicker))
        .onColorChanged(const Color(0xff000001));
    await tester.pump(const Duration(seconds: 1));
    await tester.ensureVisible(find.text('Undo'));
    await tester.tap(find.text('Undo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);
    await choosePreset(tester);
    await tester.tap(find.byTooltip('Undo Time to #06FF00'));
    await tester.pumpAndSettle();
    expect(find.text('Save'), findsNothing);
    await choosePreset(tester);
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.text('#06FF00'), findsOneWidget);
    expect(device.writes, isEmpty);
  });
}
