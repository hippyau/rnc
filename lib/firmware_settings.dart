import 'firmware_forms.dart';

// Mirrors the firmware's config_*.js forms and JSON Store/Set handlers.
// The directory can advertise a mixture of file and section APIs.
enum ApplyMode { live, preview, reboot, unknown }

// LtcDisplayParamsConst::COLOUR and LtcDisplayRgb::SetRGB share these indices.
const ltcColourChannels = {
  'colour_time': 0,
  'colour_colon': 1,
  'colour_message': 2,
  'colour_fps': 3,
  'colour_info': 4,
  'colour_source': 5,
};

const panelPatterns = {
  'off': 'Off · sACN',
  'bars': 'Colour bars',
  'grey': 'Greyscale ramp',
  'ramps': 'RGB + grey ramps',
  'grid': '8-pixel grid',
  'checker': 'Checkerboard',
  'red': 'Red',
  'green': 'Green',
  'blue': 'Blue',
  'sweep': 'Moving line',
};

const matchingPatterns = {
  'match': 'Panel matching · Grey + RGB',
  'grey25': '25% grey · Shadows',
  'grey50': '50% grey · Midtones',
  'grey75': '75% grey · Highlights',
};

const panelControls = {
  'panel_brightness': 'Brightness',
  'panel_gamma_tenths': 'Gamma',
  'panel_red_gain': 'Red gain',
  'panel_green_gain': 'Green gain',
  'panel_blue_gain': 'Blue gain',
};

String secondKey(String key) => key.replaceFirst('panel_', 'panel2_');
String primaryKey(String key) => key.replaceFirst('panel2_', 'panel_');
final fineControls = {
  for (final key in panelControls.keys)
    key == 'panel_gamma_tenths' ? 'panel_gamma_hundredths' : '${key}_tenths':
        key,
};
bool isFineKey(String key) => fineControls.containsKey(primaryKey(key));
String controlKey(String key) =>
    fineControls[primaryKey(key)] ?? primaryKey(key);
final secondControls = {
  ...panelControls.keys,
  ...fineControls.keys,
}.map(secondKey).toSet();
final calibrationKeys = {
  ...panelControls.keys,
  ...fineControls.keys,
  'panel_independent',
  ...secondControls,
};

class FirmwareSettings {
  FirmwareSettings(this.file, this.values);
  final String file;
  final Map<String, dynamic> values;
  bool get panel =>
      file == 'config/dmxnode' && values.containsKey('panel_brightness');
  bool get calibration =>
      file == 'config/dmxnode' &&
      panelControls.keys.any(
        (key) => key != 'panel_brightness' && values.containsKey(key),
      ) &&
      panelControls.keys.every(
        (key) => !values.containsKey(key) || values[key] is int,
      );

  bool get livePanel => calibration && values['panel_preview'] is bool;

  bool get dualCalibration =>
      livePanel &&
      values['panel_independent'] is int &&
      const [0, 1].contains(values['panel_independent']) &&
      panelControls.keys.every(
        (key) => values[key] is int && values[secondKey(key)] is int,
      );
  bool get independent => dualCalibration && values['panel_independent'] == 1;

  bool get fineCalibration =>
      livePanel &&
      fineControls.keys.every(
        (key) =>
            values[key] is int &&
            (!dualCalibration || values[secondKey(key)] is int),
      );
  Iterable<String> get controls =>
      fineCalibration ? fineControls.keys : panelControls.keys;

  Map<String, dynamic> get calibrationValues => {
    for (final key in controls)
      if (values.containsKey(key)) key: values[key],
    if (dualCalibration) 'panel_independent': values['panel_independent'],
    if (independent)
      for (final key in controls.map(secondKey)) key: values[key],
  };

  bool get network => file == 'config/network' || file == 'network.txt';
  bool get panelLayout =>
      file == 'config/e131' &&
      const [1, 2].contains(values['panel_count']) &&
      values['panel_count'] is int &&
      values['panel_wiring'] is int &&
      values['panel_wiring'] >= 0 &&
      values['panel_wiring'] <= 15 &&
      values['start_universe'] is int &&
      const [13, 25].contains(values['universe_count']);
  int get count =>
      panelLayout ? (values['panel_count'] == 2 ? 25 : 13) : activeCount;
  bool get validRange =>
      !panelLayout ||
      (values['start_universe'] >= 1 &&
          values['start_universe'] <= 64000 - count);
  int get activeCount => int.tryParse('${values['universe_count']}') ?? 0;

  bool readOnly(String key) => switch (file) {
    'version' => true,
    'config/network' => key == 'secondary_ip',
    'config/e131' => const {
      'universe_count',
      'active_start_universe',
      'reboot_required',
    }.contains(key),
    'config/dmxnode' =>
      key == 'panel_wiring' ||
          (panelControls.containsKey(controlKey(key)) &&
              isFineKey(key) != fineCalibration) ||
          (key == 'panel_independent' && !dualCalibration) ||
          (secondControls.contains(key) && !independent) ||
          const {
            'panel_precision',
            'panel_preview',
            'panel_pattern',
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
          }.contains(key),
    _ => false,
  };

  static final _label = RegExp(
    r'^(title|board_name|version|hostname|ip_address|net_mask|default_gateway|active_ports|dmx_start_address|(universe|destination_ip)_port_[a-d])$',
  );
  late final labels = [
    if (file == 'config/display' || file == 'display.txt')
      for (final entry in values.entries)
        if (_label.hasMatch(entry.key) &&
            RegExp(r'^[0-6]?$').hasMatch('${entry.value}'))
          entry.key,
  ];

  String labelAt(int row) =>
      labels.firstWhere((k) => '${values[k]}' == '$row', orElse: () => '');

  void assign(int row, String next, Map<String, dynamic> original) {
    final old = labelAt(row);
    if (old == next) return;
    void move(String key, int position) {
      final initial = original[key];
      values[key] = position == 0 && initial == ''
          ? ''
          : initial is String && initial != ''
          ? '$position'
          : position;
    }

    if (old.isNotEmpty) move(old, int.tryParse('${values[next]}') ?? 0);
    if (next.isNotEmpty) move(next, row);
  }

  static const layoutKeys = {'panel_count', 'panel_wiring', 'start_universe'};

  Map<String, dynamic> payload() => panelLayout
      ? {for (final key in layoutKeys) key: values[key]}
      : {
          for (final entry in values.entries)
            if (!readOnly(entry.key))
              entry.key:
                  file == 'config/display' &&
                      labels.contains(entry.key) &&
                      entry.value == ''
                  ? 0
                  : entry.value,
        };

  ApplyMode mode(String key) {
    if (panelLayout && layoutKeys.contains(key)) {
      return count == activeCount ? ApplyMode.live : ApplyMode.reboot;
    }

    if (file == 'ldisplay.txt' &&
        ltcColourChannels.containsKey(key) &&
        values[key] is String &&
        RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(values[key])) {
      return ApplyMode.preview;
    }
    if (file == 'rconfig.txt' && key == 'display_name') return ApplyMode.live;
    if (const {
      'ldisplay.txt',
      'ltc.txt',
      'network.txt',
      'rconfig.txt',
      'display.txt',
      'artnet.txt',
      'tcnet.txt',
      'gps.txt',
      'e131.txt',
      'config/ltc',
    }.contains(file)) {
      return ApplyMode.reboot;
    }
    if (file == 'config/ltcdisplays' && key == 'rotary_fullstep') {
      return ApplyMode.reboot;
    }
    if (file == 'config/gps' && const {'module', 'enable'}.contains(key)) {
      return ApplyMode.reboot;
    }
    final live = switch (file) {
      'config/dmxsend' => const {
        'break_time',
        'mab_time',
        'refresh_rate',
        'slots_count',
      }.contains(key),
      'config/dmxmonitor' => const {
        'dmx_start_address',
        'dmx_max_channels',
        'format',
      }.contains(key),
      'config/gps' => key == 'utc_offset',
      'config/rdmdevice' => key == 'label',
      'config/artnet' =>
        const {'enable_rdm', 'map_universe0'}.contains(key) ||
            RegExp(r'^(destination_ip|protocol|rdm_enable)_port_[a-d]$')
                .hasMatch(key),
      'config/showfile' => const {
        'show',
        'auto_play',
        'loop',
        'incoming_port',
        'outgoing_port',
      }.contains(key),
      'config/etc' => const {
        'destination_ip',
        'destination_port',
        'source_multicast_ip',
        'source_port',
        'udp_terminator',
      }.contains(key),
      'config/remote' => key == 'display_name',
      'config/global' => key == 'utc_offset',
      'config/network' => const {
        'hostname',
        'ip_address',
        'net_mask',
        'default_gateway',
        'use_static_ip',
        'ntp_server',
      }.contains(key),
      'config/display' =>
        labels.contains(key) ||
            const {
              'flip_vertically',
              'intensity',
              'sleep_timeout',
            }.contains(key),
      'config/dmxnode' =>
        calibrationKeys.contains(key) ||
            const {
              'node_name',
              'failsafe',
              'disable_merge_timeout',
            }.contains(key) ||
            RegExp(
              r'^(label|universe|direction|merge_mode|output_style)_port_[a-d]$',
            ).hasMatch(key),
      'config/e131' =>
        key == 'start_universe' || key.startsWith('priority_port_'),
      'config/ltcdisplays' => const {
        'oled_intensity',
        'max7219_type',
        'max7219_intensity',
      }.contains(key),
      'config/tcnet' => const {
        'layer',
        'timecode_type',
        'use_timecode',
      }.contains(key),
      _ => false,
    };
    return live ? ApplyMode.live : ApplyMode.unknown;
  }

  bool toggle(String key) {
    final v = values[key];
    return v is bool ||
        (const [0, 1, '0', '1'].contains(v) &&
            (formSwitches.contains('$file/$key') ||
                RegExp(r'^(use_|enable_|disable_)|_enable$').hasMatch(key) ||
                const {
                  'flip_vertically',
                  'rotary_fullstep',
                  'auto_start',
                  'show_systime',
                  'skip_free',
                  'alt_function',
                  'disable',
                }.contains(key)));
  }

  (int, int)? range(String key) {
    if (file == 'config/dmxnode' && isFineKey(key)) {
      final base = formRanges['$file/${controlKey(key)}']!;
      return (10 * base.$1, 10 * base.$2);
    }
    if (file == 'config/dmxnode' && secondControls.contains(key)) {
      key = primaryKey(key);
    }
    final form = formRanges['$file/$key'];
    if (form != null) return form;
    if (file == 'config/dmxpixel' && key.startsWith('start_uni_port_')) {
      return (0, 32768);
    }
    if (file == 'config/e131') {
      if (key == 'start_universe') return (1, 64000 - count.clamp(1, 63999));
      if (key.startsWith('priority_port_')) return (100, 200);
    }
    if (file == 'config/dmxnode') {
      if (key.startsWith('universe_port_')) return (0, 32768);
    }

    if (file == 'ldisplay.txt' && key == 'max7219_intensity') return (0, 15);
    if (const {
          'ldisplay.txt',
          'display.txt',
          'config/display',
          'config/ltcdisplays',
        }.contains(file) &&
        const {
          'intensity',
          'oled_intensity',
          'max7219_intensity',
        }.contains(key)) {
      return (0, 255);
    }
    if (file == 'ltc.txt' || file == 'config/ltc') {
      if (key == 'osc_port') return (1, 65535);
      if (key == 'month') return (1, 12);
      if (key == 'day') return (1, 31);
      if (key.endsWith('_hour')) return (0, 23);
      if (key.endsWith('_minute') || key.endsWith('_second')) return (0, 59);
    }
    return null;
  }

  String? validate(String key, String input) {
    final bounds = range(key);
    if (bounds != null) {
      final n = int.tryParse(input, radix: 10);
      if (file == 'config/dmxsend' &&
          key == 'slots_count' &&
          n != null &&
          n.isOdd) {
        return 'Use an even slot count.';
      }
      if (n == null || n < bounds.$1 || n > bounds.$2) {
        return 'Enter a whole number from ${bounds.$1} to ${bounds.$2}.';
      }
    } else if (values[key] is num && num.tryParse(input)?.isFinite != true) {
      return 'Enter a valid number.';
    }
    if (network &&
        const {
          'ip_address',
          'net_mask',
          'default_gateway',
          'ntp_server',
        }.contains(key)) {
      final parts = input.split('.');
      if (parts.length != 4 ||
          parts.any(
            (s) => !RegExp(r'^\d{1,3}$').hasMatch(s) || int.parse(s) > 255,
          )) {
        return 'Enter an IPv4 address.';
      }
    }
    if (file == 'config/network' &&
        key == 'hostname' &&
        !RegExp(r'^[A-Za-z0-9-]{0,63}$').hasMatch(input)) {
      return 'Use up to 63 letters, digits or hyphens.';
    }
    if (file == 'config/remote' &&
        key == 'display_name' &&
        !RegExp(r'^[A-Za-z0-9-]{1,20}$').hasMatch(input)) {
      return 'Use 1–20 letters, digits or hyphens.';
    }
    if (file == 'config/global' &&
        key == 'utc_offset' &&
        !RegExp(r'^[+-](0\d|1[0-4]):[0-5]\d$').hasMatch(input)) {
      return 'Use a signed UTC offset such as +10:00.';
    }
    if (file == 'config/dmxnode' &&
        key.startsWith('label_port_') &&
        !RegExp(r'^[ -~]{1,18}$').hasMatch(input)) {
      return 'Use 1–18 printable ASCII characters.';
    }
    if (file == 'config/dmxnode' &&
        key == 'node_name' &&
        !(panel ? RegExp(r'^[ -~]{0,63}$') : RegExp(r'^[ -~]{1,64}$')).hasMatch(
          input,
        )) {
      return panel
          ? 'Use up to 63 printable ASCII characters.'
          : 'Use 1–64 printable ASCII characters.';
    }
    return null;
  }
}
