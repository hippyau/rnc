import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

/// ArtTimeCode uses a little-endian OpCode after the eight-byte Art-Net ID.
String? parseTimecode(Uint8List packet) {
  if (packet.length < 19 ||
      String.fromCharCodes(packet, 0, 8) != 'Art-Net\x00' ||
      ByteData.sublistView(packet).getUint16(8, Endian.little) != 0x9700) {
    return null;
  }
  final rate = packet[18];
  if (rate > 3 ||
      packet[14] >= const [24, 25, 30, 30][rate] ||
      packet[15] >= 60 ||
      packet[16] >= 60 ||
      packet[17] >= 24) {
    return null;
  }
  return [for (int i = 17; i >= 14; i--) packet[i].toString().padLeft(2, '0')]
      .join(':');
}

Future<void> sendLtc(String ip, String command) async {
  final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
  try {
    socket.send(ascii.encode(command), InternetAddress(ip), 21571);
  } finally {
    socket.close();
  }
}
