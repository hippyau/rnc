import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/config_file.dart';

void main() {
  test('panel patterns use their own action endpoint', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final posts = <Settings>[];
    server.listen((r) async {
      expect(r.uri.path, '/json/action/pattern');
      expect(r.method, 'POST');
      posts.add(jsonDecode(await utf8.decoder.bind(r).join()) as Settings);
      await r.response.close();
    });
    final api = ConfigApi((path) => Uri.http('127.0.0.1:${server.port}', path));
    const choices = [
      'bars',
      'grey',
      'ramps',
      'grid',
      'checker',
      'red',
      'green',
      'blue',
      'sweep',
      'off',
    ];
    for (final name in choices) {
      await api.setPanelPattern(name);
    }
    expect(posts, [
      for (final name in choices) {'panel_pattern': name},
    ]);
    expect(() => api.setPanelPattern('other'), throwsArgumentError);
  });
  test('action endpoint accepts a calibration or empty revert', () async {
    const defaults = {'panel_gamma_tenths': 20, 'panel_red_gain': 0};
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final posts = <Settings>[];
    server.listen((r) async {
      expect(r.uri.path, '/json/action/panel');
      expect(r.method, 'POST');
      posts.add(jsonDecode(await utf8.decoder.bind(r).join()) as Settings);
      await r.response.close();
    });
    final api = ConfigApi((path) => Uri.http('127.0.0.1:${server.port}', path));
    await api.previewPanel(defaults);
    await api.previewPanel({});
    expect(posts, [defaults, {}]);
    expect(() => api.previewPanel({'node_name': 'test'}), throwsArgumentError);
  });

  test(
    'All six colour commands use the firmware indices and RGB display port',
    () async {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.loopbackIPv4,
        10258,
      );
      addTearDown(socket.close);
      const keys = [
        'colour_time',
        'colour_colon',
        'colour_message',
        'colour_fps',
        'colour_info',
        'colour_source',
      ];
      final packets = socket
          .where((event) => event == RawSocketEvent.read)
          .map((_) => ascii.decode(socket.receive()!.data))
          .take(keys.length)
          .toList();
      final api = ConfigApi((path) => Uri.http('127.0.0.1', path));
      await expectLater(
        api.previewColour('colour_time', 'fff'),
        throwsArgumentError,
      );
      await expectLater(
        api.previewColour('colour_unknown', '112233'),
        throwsArgumentError,
      );
      for (final key in keys) {
        await api.previewColour(key, '00aB03');
      }
      expect(
        await packets.timeout(const Duration(seconds: 2)),
        unorderedEquals([for (var i = 0; i < 6; i++) '7seg!rgb#${i}00AB03']),
      );
    },
  );
  test(
    'posts the complete display file and checks firmware acknowledgement',
    () async {
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final writes = <Settings>[];
      server.listen((request) async {
        expect(request.uri.path, '/json');
        expect(request.method, 'POST');
        expect(request.headers.contentType?.mimeType, 'application/json');
        final body = await utf8.decoder.bind(request).join();
        writes.add(jsonDecode(body) as Settings);
        request.response.write(
          writes.length == 1 ? '<body><h1>OK</h1></body>' : 'NOT OK',
        );
        await request.response.close();
      });
      final api = ConfigApi(
        (path) => Uri.http('127.0.0.1:${server.port}', path),
      );
      final file = ConfigFile('ldisplay.txt', {
        'colour_time': 'ffff00',
        'intensity': 15,
      }, api.write);
      file.draft['colour_time'] = '000001';
      await file.save();
      expect(file.dirty, isFalse);
      expect(writes.single, {
        'ldisplay.txt': {'colour_time': '000001', 'intensity': 15},
      });
      file.draft['intensity'] = 3;
      await expectLater(file.save(), throwsA(isA<HttpException>()));
      expect(writes.last, {
        'ldisplay.txt': {'colour_time': '000001', 'intensity': 3},
      });
      expect(file.dirty, isTrue);
    },
  );
}
