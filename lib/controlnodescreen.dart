import 'dart:io';

import 'package:material_ui/material_ui.dart';

import 'package:segment_display/segment_display.dart';
import 'package:numberpicker/numberpicker.dart';

import 'nodes.dart';
import 'timecode.dart';
import 'style.dart';

// configuration screen for a node
class ControlScreen extends StatefulWidget {
  final String ipaddress;

  const ControlScreen({super.key, required this.ipaddress});
  @override
  State<ControlScreen> createState() => _ControlScreenState();
}

class _ControlScreenState extends State<ControlScreen> {
  RawDatagramSocket? _receiver;
  String timeCodeIn = "--:--:--:--";

  final position = [0, 0, 0, 0];
  String direction = 'forward';
  String get target =>
      position.map((part) => part.toString().padLeft(2, '0')).join(':');
  static const rates = ['24', '25', '29', '30'];

  @override
  void initState() {
    super.initState();
    _listen();
  }

  Future<void> _listen() async {
    try {
      final socket = await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        6454,
      );
      if (!mounted) {
        socket.close();
        return;
      }
      _receiver = socket;
      socket.listen((event) {
        if (event != RawSocketEvent.read || !mounted) return;
        final packet = socket.receive();
        if (packet == null || packet.address.address != widget.ipaddress) {
          return;
        }
        final value = parseTimecode(packet.data);
        if (value == null || value == timeCodeIn) return;
        nodes[widget.ipaddress].timeCodeString = value;
        setState(() => timeCodeIn = value);
      }, onError: (Object e) => debugPrint('Art-Net receiver: $e'));
    } on SocketException catch (e) {
      debugPrint('Cannot listen for Art-Net timecode: $e');
    }
  }

  Future<void> _send(String command) async {
    try {
      await sendLtc(widget.ipaddress, command);
    } on SocketException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('LTC command failed: $e')));
      }
    }
  }

  @override
  void dispose() {
    _receiver?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final node = nodes[widget.ipaddress];
    final rate = int.parse(node.timeCodeType);
    final limits = [
      23,
      59,
      59,
      const [23, 24, 29, 29][rate],
    ];
    return Scaffold(
      appBar: AppBar(title: Text('${node.name}  /  LTC control')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Container(
                decoration: surface(),
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    const Text('Art-Net timecode', style: caption),
                    const SizedBox(height: 20),
                    FittedBox(
                      child: SevenSegmentDisplay(size: 6, value: timeCodeIn),
                    ),
                    const SizedBox(height: 22),
                    Wrap(
                      spacing: 12,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(
                          onPressed: () => _send('ltc!start'),
                          icon: const Icon(Icons.play_arrow),
                          label: const Text('Start'),
                        ),
                        OutlinedButton.icon(
                          onPressed: () => _send('ltc!stop'),
                          icon: const Icon(Icons.stop),
                          label: const Text('Stop'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              Container(
                decoration: surface(),
                padding: const EdgeInsets.all(18),
                child: Column(
                  children: [
                    const Text('Time position', style: caption),
                    const SizedBox(height: 16),
                    FittedBox(
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (int i = 0; i < 4; i++)
                            Column(
                              children: [
                                Text(
                                  const [
                                    'Hours',
                                    'Minutes',
                                    'Seconds',
                                    'Frames',
                                  ][i],
                                  style: const TextStyle(
                                    color: muted,
                                    fontSize: 12,
                                  ),
                                ),
                                NumberPicker(
                                  value: position[i],
                                  minValue: 0,
                                  maxValue: limits[i],
                                  itemWidth: 78,
                                  itemHeight: 40,
                                  textMapper: (value) => value.padLeft(2, '0'),
                                  onChanged: (value) =>
                                      setState(() => position[i] = value),
                                ),
                              ],
                            ),
                        ],
                      ),
                    ),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      alignment: WrapAlignment.center,
                      children: [
                        OutlinedButton(
                          onPressed: () => _send('ltc!start#$target'),
                          child: const Text('Set start'),
                        ),
                        OutlinedButton(
                          onPressed: () => _send('ltc!stop#$target'),
                          child: const Text('Set stop'),
                        ),
                        FilledButton(
                          onPressed: () => _send('ltc!start@$target'),
                          child: const Text('Start here'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    const Divider(),
                    ListTile(
                      title: const Text('Frame rate'),
                      trailing: DropdownButton<int>(
                        value: rate,
                        items: [
                          for (int i = 0; i < rates.length; i++)
                            DropdownMenuItem(
                              value: i,
                              child: Text('${i == 2 ? "29.97" : rates[i]} fps'),
                            ),
                        ],
                        onChanged: (i) {
                          if (i == null || i == rate) return;
                          setState(() {
                            node.timeCodeType = '$i';
                            position[3] = position[3].clamp(
                              0,
                              const [23, 24, 29, 29][i],
                            );
                          });
                          _send('ltc!rate#${rates[i]}');
                        },
                      ),
                    ),
                    ListTile(
                      title: const Text('Direction'),
                      trailing: DropdownButton<String>(
                        value: direction,
                        items: const [
                          DropdownMenuItem(
                            value: 'forward',
                            child: Text('Forward'),
                          ),
                          DropdownMenuItem(
                            value: 'backward',
                            child: Text('Backward'),
                          ),
                        ],
                        onChanged: (value) {
                          if (value == null || value == direction) return;
                          setState(() => direction = value);
                          _send('ltc!direction#$value');
                        },
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
