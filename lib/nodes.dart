import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:http/http.dart' as http;

import 'discovery.dart';
import 'config_file.dart';

/* global nodes register */
NodeRecords nodes = NodeRecords();

// contains the record of a single node
class NodeRecord {
  int httpPort = 80;
  String name = "Node";
  String type = "None";

  String timeCodeString = "00:00:00:00";
  String timeCodeType = "1";

  String outputType = '';
  String outputCount = '';
  String get output => outputType.isEmpty
      ? ''
      : '$outputType  ·  $outputCount ${udpOnly ? "outputs" : "ports"}';
  bool udpOnly = false;
  ConfigApi? api;
}

class NodeRecords {
  final foundDevices = <String, NodeRecord>{};
  NodeRecord operator [](String ip) => foundDevices[ip]!;

  final _manual = <String>{};

  Uri endpoint(String ip, String path) => Uri(
    scheme: 'http',
    host: ip,
    port: foundDevices[ip]?.httpPort ?? 80,
    path: path,
  );

  ConfigApi apiFor(String ip) {
    final node = this[ip];
    if (node.udpOnly) throw StateError('HTTP unavailable on $ip');
    return node.api ??= ConfigApi((path) => endpoint(ip, path));
  }

  void _useUdp(String ip, UdpNode info) {
    foundDevices[ip] = NodeRecord()
      ..name = info.name
      ..type = info.type
      ..outputType = info.output
      ..outputCount = '${info.count}'
      ..udpOnly = true;
  }

  Future<void> addByIp(String ip) async {
    try {
      await probe(ip, port: foundDevices[ip]?.httpPort ?? 80);
    } catch (_) {
      UdpNode? reply;
      await browseRemoteConfig((_, _, {udp}) => reply = udp, target: ip);
      if (reply == null) rethrow;
      _useUdp(ip, reply!);
    }
    _manual.add(ip);
  }

  Future<void> probe(String ip, {int port = 80}) async {
    final uri = Uri(scheme: 'http', host: ip, port: port, path: '/json/list');
    final client = http.Client();
    try {
      final request = http.Request('GET', uri)
        ..followRedirects = false
        ..headers['Accept'] = 'application/json';
      final response = await client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 3));
      if (response.statusCode != 200) {
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
      }
      final body = jsonDecode(utf8.decode(response.bodyBytes));
      final list = body is Map ? body['list'] : null;
      final node = list is Map ? list['node'] : null;
      final type = node is Map ? node['type'] : null;
      if (type is! String || type.trim().isEmpty) {
        throw const FormatException('Missing node type in /json/list');
      }
      final name = list['name'];
      final record = foundDevices.putIfAbsent(ip, () => NodeRecord());
      record.name = name is String && name.trim().isNotEmpty ? name.trim() : ip;
      record.type = type;
      final output = node['output'] ?? node['port'];
      record.outputType = output is Map && output['type'] is String
          ? output['type']
          : '';
      record.outputCount = output is Map ? '${output["count"] ?? "–"}' : '';
      record.httpPort = port;
      record.udpOnly = false;
      record.api = ConfigApi(
        (path) => Uri(scheme: 'http', host: ip, port: port, path: path),
        modern: node['output'] is Map,
      );
    } finally {
      client.close();
    }
  }

  Future<void> findDevices({List<DiscoverySource>? sources}) async {
    sources ??= [
      browseMdns,
      (found) => browseRemoteConfig(found, manual: _manual),
    ];
    final pending = <String, Future<void>>{};
    final seen = <String>{};
    final replies = <String, UdpNode>{};
    Future<void> check(String ip, int port) async {
      try {
        await probe(ip, port: port);
        seen.add(ip);
      } catch (e) {
        debugPrint('Discovery failed for $ip:$port/json/list: $e');
      }
    }

    void found(String ip, int port, {UdpNode? udp}) {
      if (udp != null) replies[ip] = udp;
      pending.putIfAbsent('$ip:$port', () => check(ip, port));
    }

    for (final ip in _manual) {
      found(ip, foundDevices[ip]?.httpPort ?? 80);
    }
    await Future.wait(
      sources.map((source) async {
        try {
          await source(found);
        } catch (e) {
          debugPrint("Discovery source $source failed: $e");
        }
      }),
    );
    await Future.wait(pending.values);
    // HTTP on any advertised port takes precedence over a UDP announcement.
    for (final entry in replies.entries) {
      if (seen.add(entry.key)) _useUdp(entry.key, entry.value);
    }
    foundDevices.removeWhere((ip, _) => !seen.contains(ip));
    debugPrint(
      'Discovery checked ${pending.length} endpoints, found ${seen.length} nodes.',
    );
  }
}
