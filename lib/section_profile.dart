import 'package:material_ui/material_ui.dart';

import 'style.dart';

enum Family {
  output('Output', Icons.tune),
  protocol('Protocols', Icons.settings_ethernet),
  timing('Timecode', Icons.timer_outlined),
  motors('Motion', Icons.precision_manufacturing_outlined),
  device('Device', Icons.memory),
  other('Other', Icons.extension_outlined);

  const Family(this.title, this.icon);
  final String title;
  final IconData icon;
}

String module(String path) {
  if (path.startsWith('config/')) return path.split('/')[1];
  if (RegExp(r'^motor[0-7]\.txt$').hasMatch(path)) return 'dmxl6470';
  return const {
        'rconfig.txt': 'remote',
        'env.txt': 'global',
        'ldisplay.txt': 'ltcdisplays',
        'osc.txt': 'oscserver',
        'oscclnt.txt': 'oscclient',
        'node.txt': 'dmxnode',
        'params.txt': 'dmxsend',
        'devices.txt': 'dmxpixel',
        'mon.txt': 'dmxmonitor',
        'show.txt': 'showfile',
        'serial.txt': 'dmxserial',
        'pca9685.txt': 'dmxpca9685',
        'sparkfun.txt': 'sparkfundmx',
        'rdm_device.txt': 'rdmdevice',
        'sensors.txt': 'rdmsensors',
      }[path] ??
      path.replaceFirst(RegExp(r'\.txt$'), '');
}

Family familyOf(String path) => switch (module(path)) {
  'dmxnode' ||
  'dmxsend' ||
  'dmxmonitor' ||
  'dmxserial' ||
  'dmxpca9685' ||
  'dmxtlc59711' ||
  'dmxpixel' ||
  'rgbpanel' ||
  'ltcdisplays' ||
  'showfile' => Family.output,
  'artnet' ||
  'e131' ||
  'oscclient' ||
  'oscserver' ||
  'rdmdevice' ||
  'rdmsensors' ||
  'subdev' => Family.protocol,
  'gps' || 'etc' || 'tcnet' || 'ltc' || 'midi' => Family.timing,
  'sparkfundmx' || 'dmxl6470' => Family.motors,
  'network' || 'remote' || 'global' || 'display' || 'version' => Family.device,
  _ => Family.other,
};

String fieldGroup(String path, String key) {
  final port = RegExp(r'(?:_port_|^output_style_)([a-d]|\d+)$').firstMatch(key);
  if (port != null) return 'Port ${port[1]!.toUpperCase()}';
  switch (module(path)) {
    case 'dmxnode':
      if (key == 'panel_brightness' || key == 'failsafe') {
        return 'Output & signal loss';
      }
      if (const {
        'panel_peak',
        'panel_bottom_peak',
        'panel_refresh_count',
        'panel_frame_count',
        'panel_replaced',
        'panel_partial',
        'panel_rx_errors',
        'panel_encode_max_us',
        'panel_state',
        'failsafe_timeout_ms',
      }.contains(key)) {
        return 'Panel status';
      }
      return 'Node & merging';
    case 'ltcdisplays':
      if (key.startsWith('max7219')) return 'MAX7219';
      if (key.startsWith('oled') || key.startsWith('rotary')) {
        return 'Local controls';
      }
      if (key.startsWith('led_') || key.startsWith('ws28')) {
        return 'LED hardware';
      }
      return 'Appearance';
    case 'ltc':
      if (key.startsWith('start_') || key == 'ignore_start') {
        return 'Start time';
      }
      if (key.startsWith('stop_') || key == 'ignore_stop') return 'Stop time';
      if (key.startsWith('disable_') ||
          key.endsWith('_enable') &&
              !key.startsWith('ntp') &&
              !key.startsWith('osc')) {
        return 'Outputs';
      }
      if (key.startsWith('osc_')) return 'OSC control';
      if (const {
        'ntp_enable',
        'year',
        'month',
        'day',
        'utc_offset',
      }.contains(key)) {
        return 'Clock & date';
      }
      if (key.startsWith('skip_') || key == 'alt_function') return 'Playback';
      return 'Source & timing';
    case 'network':
      if (key.startsWith('ntp_')) return 'Time server';
      if (key == 'hostname' || key == 'secondary_ip') return 'Identity';
      return 'IPv4 addressing';
    case 'remote':
      return key == 'display_name' ? 'Identity' : 'Remote access';
    case 'global':
      return 'Local time';
    case 'version':
      return 'Firmware';
    case 'display':
      return 'Screen controls';
    case 'e131':
      return 'Universe assignment';
    case 'artnet':
      return 'Routing';
    case 'rgbpanel':
      return 'Panel geometry';
    case 'dmxsend':
      return 'DMX timing';
    case 'dmxmonitor':
      return 'Channel range & format';
    case 'dmxpca9685':
      if (key.startsWith('servo_')) return 'Servo travel';
      if (key.startsWith('led_')) return 'LED output';
      return 'Channels & addressing';
    case 'dmxpixel':
      if (key.startsWith('dmx_')) return 'DMX patch';
      if (key.startsWith('gamma') ||
          key.contains('brightness') ||
          key == 'test_pattern') {
        return 'Image';
      }
      return 'Pixel hardware';
    case 'dmxserial':
      if (key.contains('_')) return key.split('_').first.toUpperCase();
      return 'Interface';
    case 'dmxl6470':
      if (key.startsWith('motor_')) return 'Motor';
      if (key.startsWith('sparkfun_')) return 'Controller';
      if (key.startsWith('l6470_')) return 'Drive';
      return 'Motion & limits';
    case 'oscclient':
    case 'oscserver':
      if (key.startsWith('cmd')) return 'Commands';
      if (key.startsWith('led')) return 'LED feedback';
      if (key.startsWith('path')) return 'OSC paths';
      return 'Connection';
    case 'showfile':
      return key.endsWith('_port') ? 'OSC ports' : 'Playback';
    case 'etc':
      return key.startsWith('source') ? 'Source' : 'Destination';
    default:
      return 'Settings';
  }
}

Map<String, List<String>> groupFields(String path, Iterable<String> keys) {
  final result = <String, List<String>>{};
  for (final key in keys) {
    (result[fieldGroup(path, key)] ??= []).add(key);
  }
  if (result.containsKey('Panel status')) {
    final status = result.remove('Panel status')!;
    result['Panel status'] = status;
  }
  return result;
}

class SectionMenu extends StatelessWidget {
  const SectionMenu({
    super.key,
    required this.sections,
    required this.selected,
    required this.choose,
    required this.pending,
    required this.dirty,
  });
  final Map<String, String> sections;
  final String selected;
  final ValueChanged<String>? choose;
  final Set<String> pending;
  final bool dirty;

  @override
  Widget build(BuildContext context) {
    final grouped = <Family, List<String>>{};
    for (final path in sections.keys) {
      (grouped[familyOf(path)] ??= []).add(path);
    }
    return ListView(
      padding: const EdgeInsets.only(bottom: 18),
      children: [
        for (final family in Family.values)
          if (grouped.containsKey(family)) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 16, 0, 6),
              child: Row(
                children: [
                  Icon(family.icon, color: muted, size: 15),
                  const SizedBox(width: 8),
                  Text(family.title, style: caption),
                ],
              ),
            ),
            for (final path in grouped[family]!)
              Tooltip(
                message: path,
                child: TextButton(
                  style: TextButton.styleFrom(
                    alignment: Alignment.centerLeft,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(2),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 7,
                    ),
                    minimumSize: const Size(0, 34),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    foregroundColor: path == selected ? ink : Colors.white70,
                    backgroundColor: path == selected ? selection : null,
                  ),
                  onPressed: choose == null ? null : () => choose!(path),
                  child: Row(
                    children: [
                      Expanded(child: Text(sections[path]!)),
                      if (path == selected && dirty)
                        const Icon(Icons.circle, size: 8, color: accent)
                      else if (pending.contains(sections[path]))
                        const Icon(
                          Icons.restart_alt,
                          size: 16,
                          color: Colors.amber,
                        ),
                    ],
                  ),
                ),
              ),
          ],
      ],
    );
  }
}
