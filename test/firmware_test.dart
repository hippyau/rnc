import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/config_file.dart';
import 'package:rnc/discovery.dart';
import 'package:rnc/nodes.dart';

void main() {
  const ip = '127.0.0.1';
  late HttpServer server;
  late NodeRecords nodes;
  final routes = <String, Settings>{};
  final posts = <(String, Settings)>[];
  final gets = <String>[];
  var failPost = false;

  setUp(() async {
    routes.clear();
    posts.clear();
    gets.clear();
    failPost = false;
    nodes = NodeRecords();
    server = await HttpServer.bind(ip, 0);
    server.listen((request) async {
      final path = request.uri.path;
      final response = request.response;
      if (request.method == 'GET') {
        gets.add(path);
        if (routes.containsKey(path)) {
          response.write(jsonEncode(routes[path]));
        } else {
          response.statusCode = 404;
        }
      } else {
        expect(request.method, 'POST');
        final values =
            jsonDecode(await utf8.decoder.bind(request).join()) as Settings;
        posts.add((path, values));
        if (failPost) {
          response.statusCode = 400;
        } else if (path == '/json' ||
            !routes.containsKey('/json/config/directory')) {
          response.write('<body><h1>OK</h1></body>');
        }
      }
      await response.close();
    });
  });
  tearDown(() => server.close(force: true));

  Future<void> announce(Candidate found) async {
    final udp = parseListReply(ip, '$ip,sACN E1.31,RGB Panel,13\n'.codeUnits);
    found(ip, server.port, udp: udp);
  }

  test('mixed directory uses the wire format of each section', () async {
    routes['/json/config/directory'] = {
      'files': {
        'ldisplay.txt': 'Colours',
        'config/display': 'Display',
        '../bad.txt': 'Bad',
      },
    };
    routes['/json/ldisplay.txt'] = {
      'ldisplay.txt': {'intensity': 30},
    };
    routes['/json/config/display'] = {'intensity': 0};
    final api = ConfigApi(
      (path) => Uri.http('$ip:${server.port}', path),
      modern: true,
    );
    final files = await api.read('directory');
    expect(files.keys, ['ldisplay.txt', 'config/display']);
    for (final file in files.keys) {
      await api.write(file, await api.read(file));
    }
    expect(posts.first.$1, '/json');
    expect(posts.first.$2, {
      'ldisplay.txt': {'intensity': 30},
    });
    expect(posts.last.$1, '/json/config/display');
    expect(posts.last.$2, {'intensity': 0});
  });

  test('UDP-only node gains HTTP configuration on the next scan', () async {
    await nodes.findDevices(sources: [announce]);
    expect(nodes[ip].udpOnly, isTrue);
    expect(nodes[ip].output, contains('13 outputs'));
    expect(() => nodes.apiFor(ip), throwsStateError);
    routes['/json/list'] = {
      'list': {
        'name': 'Matrix',
        'node': {
          'type': 'sACN E1.31',
          'output': {'type': 'RGB Panel', 'count': 13},
        },
      },
    };
    routes['/json/config/directory'] = {
      'files': {'config/rgbpanel': 'RGB Panel', 'config/dmxl6470/0': 'Motor 0'},
    };
    routes['/json/config/rgbpanel'] = {
      'cols': 64,
      'rows': 32,
      'chain': 1,
      'type': 'HUB75',
    };
    await nodes.findDevices(sources: [announce]);
    expect(nodes[ip].udpOnly, isFalse);
    expect(nodes[ip].name, 'Matrix');
    expect(nodes[ip].output, contains('RGB Panel'));
    final api = nodes.apiFor(ip);
    expect(await api.read('directory'), contains('config/dmxl6470/0'));
    expect(gets, isNot(contains('/json/directory')));
    expect((await api.read('config/rgbpanel'))['cols'], 64);
    expect(posts, isEmpty);
    await nodes.findDevices(sources: [(_) async {}]);
    expect(nodes.foundDevices, isEmpty);
  });

  test('legacy API unwraps files and posts numeric actions', () async {
    routes['/json/list'] = {
      'list': {
        'name': 'BigTC',
        'node': {
          'type': 'LTC',
          'port': {'type': 'TimeCode', 'count': 7},
        },
      },
    };
    routes['/json/directory'] = {
      'files': {'ldisplay.txt': 'Display'},
    };
    routes['/json/ldisplay.txt'] = {
      'ldisplay.txt': {'colour_time': '000001'},
    };
    await nodes.probe(ip, port: server.port);
    expect(nodes[ip].output, contains('TimeCode'));
    final api = nodes.apiFor(ip);
    expect(await api.read('directory'), {'ldisplay.txt': 'Display'});
    final values = await api.read('ldisplay.txt');
    expect(values, {'colour_time': '000001'});
    await api.write('ldisplay.txt', values);
    await api.action('identify', false);
    expect(posts.first.$1, '/json');
    expect(posts.first.$2, {'ldisplay.txt': values});
    expect(posts.last.$2, {'identify': 0});
    expect(gets, isNot(contains('/json/config/directory')));
  });

  test(
    'directory fallback chooses modern routes and preserves typed fields',
    () async {
      routes['/json/config/directory'] = {
        'files': {
          'config/network': 'Network',
          'action': 'Invalid',
          'config/../action': 'Invalid',
        },
      };
      routes['/json/config/network'] = {
        'hostname': 'matrix',
        'use_static_ip': false,
      };
      routes['/json/status/identify'] = {'identify': false};
      final api = ConfigApi((path) => Uri.http('$ip:${server.port}', path));
      expect(await api.read('directory'), {'config/network': 'Network'});
      expect(gets, ['/json/directory', '/json/config/directory']);
      final values = await api.read('config/network');
      expect(values['use_static_ip'], false);
      await api.write('config/network', {...values, 'use_static_ip': true});
      expect(posts.single.$1, '/json/config/network');
      expect(posts.single.$2, {'hostname': 'matrix', 'use_static_ip': true});
      await api.action('identify', true);
      await api.action('identify', false);
      expect(posts[1].$2, {'identify': true});
      expect(posts[2].$2, {'identify': false});
      expect(gets.where((p) => p.endsWith('identify')), hasLength(1));
      failPost = true;
      await expectLater(
        api.action('reboot', true),
        throwsA(isA<HttpException>()),
      );
      expect(posts.last.$2, {'reboot': true});
      expect(posts, hasLength(4));
    },
  );

  test(
    'numeric Identify status selects intermediate firmware actions',
    () async {
      routes['/json/status/identify'] = {'identify': 0};
      routes['/json/config/directory'] = {
        'files': {'config/global': 'Global'},
      };
      final api = ConfigApi(
        (path) => Uri.http('$ip:${server.port}', path),
        modern: true,
      );
      await api.action('identify', true);
      expect(posts.single.$2, {'identify': 1});
    },
  );
}
