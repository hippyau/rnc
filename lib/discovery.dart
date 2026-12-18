import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart' show debugPrint;

import 'package:multicast_dns/multicast_dns.dart';

typedef UdpNode = ({String name, String type, String output, int count});
typedef Candidate = void Function(String ip, int httpPort, {UdpNode? udp});
typedef DiscoverySource = Future<void> Function(Candidate found);

Future<void> browseMdns(Candidate found) async {
  final client = MDnsClient();
  const timeout = Duration(seconds: 2);

  Future<void> resolve(String instance, bool http) async {
    final records = client.lookup<SrvResourceRecord>(
      ResourceRecordQuery.service(instance),
      timeout: timeout,
    );
    await for (final srv in records) {
      final addresses = client.lookup<IPAddressResourceRecord>(
        ResourceRecordQuery.addressIPv4(srv.target),
        timeout: timeout,
      );
      await for (final address in addresses) {
        // The _config SRV port is for UDP, not the web API.
        found(address.address.address, http ? srv.port : 80);
      }
    }
  }

  Future<void> browse(String service) async {
    final pending = <String, Future<void>>{};
    final records = client.lookup<PtrResourceRecord>(
      ResourceRecordQuery.serverPointer(service),
      timeout: const Duration(seconds: 4),
    );
    await for (final ptr in records) {
      pending.putIfAbsent(
        ptr.domainName,
        () => resolve(ptr.domainName, service == '_http._tcp.local').catchError(
          (Object e) => debugPrint('Cannot resolve ${ptr.domainName}: $e'),
        ),
      );
    }
    await Future.wait(pending.values);
  }

  try {
    await client.start();
    await Future.wait([
      browse('_http._tcp.local'),
      browse('_config._udp.local'),
    ]);
  } finally {
    client.stop();
  }
}

UdpNode? parseListReply(String source, List<int> bytes) {
  // RemoteConfig::HandleList returns IP,node,output,count[,display name].
  final fields = utf8.decode(bytes, allowMalformed: true).trim().split(',');
  if (fields.length < 4 ||
      fields.first != source ||
      fields[1].trim().isEmpty ||
      fields[2].trim().isEmpty) {
    return null;
  }
  final count = int.tryParse(fields[3]);
  if (count == null || count < 0) return null;
  final name = fields.skip(4).join(',').trim();
  return (
    name: name.isEmpty ? fields[2].trim() : name,
    type: fields[1].trim(),
    output: fields[2].trim(),
    count: count,
  );
}

Future<bool> hasLinkLocalIPv4() async {
  final interfaces = await NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: true,
  );
  return interfaces.any(
    (network) => network.addresses.any((address) => address.isLinkLocal),
  );
}

Future<void> browseRemoteConfig(
  Candidate found, {
  String? target,
  Iterable<String> manual = const [],
}) async {
  // The firmware always replies to port 10501, even for ephemeral senders.
  const port = 10501;
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, port);
  try {
    final done = Completer<void>();
    socket.broadcastEnabled = target == null;
    socket.listen((event) {
      if (event != RawSocketEvent.read) return;
      final packet = socket.receive();
      if (packet == null || packet.port != port) return;
      final ip = packet.address.address;
      if (target != null && ip != target) return;
      final reply = parseListReply(ip, packet.data);
      if (reply == null) return;
      found(ip, 80, udp: reply);
      if (target != null && !done.isCompleted) done.complete();
    }, onError: (Object e) => debugPrint('RemoteConfig socket: $e'));
    final query = ascii.encode('?list#\n');
    socket.send(query, InternetAddress(target ?? '255.255.255.255'), port);
    for (final ip in manual) {
      socket.send(query, InternetAddress(ip), port);
    }
    if (target == null && await hasLinkLocalIPv4()) {
      socket.send(query, InternetAddress('169.254.255.255'), port);
    }
    await done.future.timeout(const Duration(seconds: 2), onTimeout: () {});
  } finally {
    socket.close();
  }
}
