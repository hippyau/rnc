import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rnc/discovery.dart';
import 'package:rnc/nodes.dart';

void main() {
  const ip = '127.0.0.1';
  test('accepts RemoteConfig replies only from the advertised sender', () {
    expect(parseListReply(ip, '$ip,LTC,DMX,1,Stage\n'.codeUnits), isNotNull);
    expect(parseListReply(ip, '?list#\n'.codeUnits), isNull);
    expect(parseListReply(ip, '192.168.1.1,LTC,DMX,1'.codeUnits), isNull);
  });

  group('HTTP discovery', () {
    late HttpServer server;
    late NodeRecords records;
    late String payload;
    late int requests;
    Future<void> announce(Candidate found) async => found(ip, server.port);

    setUp(() async {
      records = NodeRecords();
      requests = 0;
      payload = '{"list":{"name":"Stage","node":{"type":"LTC"}}}';
      server = await HttpServer.bind(ip, 0);
      server.listen((request) async {
        expect(request.uri.path, '/json/list');
        requests++;
        await Future<void>.delayed(const Duration(milliseconds: 50));
        request.response.write(payload);
        await request.response.close();
      });
    });

    tearDown(() => server.close(force: true));

    test('awaits a single request for duplicate announcements', () async {
      await records.findDevices(sources: [announce, announce]);
      expect(requests, 1);
      expect(records[ip].name, 'Stage');
      expect(records.endpoint(ip, '/json/directory').port, server.port);
    });

    test('falls back to IP when the node has no display name', () async {
      payload = '{"list":{"node":{"type":"LTC"}}}';
      await records.findDevices(sources: [announce]);
      expect(records[ip].name, ip);
    });

    test('drops stale devices when the response is malformed', () async {
      await records.findDevices(sources: [announce]);
      payload = 'not json';
      await records.findDevices(sources: [announce]);
      expect(records.foundDevices, isEmpty);
    });

    test('continues discovery if another source fails', () async {
      await records.findDevices(
        sources: [
          (_) async => throw const SocketException('unavailable'),
          announce,
        ],
      );
      expect(records[ip].type, 'LTC');
    });
  });
}
