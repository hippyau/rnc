import 'firmware_forms.dart';

Map<String, String>? optionsFor(String file, String key) {
  if (file == 'config/rgbpanel' && key == 'type') {
    return const {'HUB75': 'HUB75', 'FM6126A': 'FM6126A', 'FM6127': 'FM6127'};
  }
  if (key.contains("direction")) {
    if (file == 'config/dmxnode') {
      return const {
        'disable': 'Disabled',
        'input': 'Input',
        'output': 'Output',
      };
    }
    return const {'disabled': 'Disabled', 'input': 'Input', 'output': 'Output'};
  }
  if (key.contains("failsafe")) {
    return const {
      'hold': 'Hold',
      'off': 'Off',
      'on': 'On',
      'playback': 'Playback',
    };
  }
  if (key == "source" && file.contains("ltc")) {
    return {
      'ltc': 'LTC',
      'midi': 'MIDI',
      'artnet': 'Art-Net',
      'rtp-midi': 'RTP-MIDI',
      'tcnet': 'TC-Net',
      'internal': 'Internal Generator',
      'systime': 'System Time',
      if (file == 'config/ltc') 'etc': 'ETC',
    };
  }
  if (key.contains("module") && file.contains("gps")) {
    return const {
      'Undefined': 'None',
      'ATGM336H': 'ATGM336H',
      'ublox-NEO7': 'ublox-NEO7',
      'MTK3339': 'MTK3339',
    };
  }
  if (key.contains("colon_blink") && file.contains("display")) {
    return const {'off': 'Solid', 'down': 'Fade down', 'up': 'Fade up'};
  }
  if (key.contains("max7219_type") && file.contains("display")) {
    return const {'matrix': 'Matrix', '7segment': '7 Segment'};
  }
  if (key.contains("ws28xx_type") && file.contains("display")) {
    return const {'matrix': 'Matrix', '7segment': '7 Segment'};
  }
  if (key.contains("led_type") && file.contains("display")) {
    return const {
      'WS2801': 'WS2801',
      'WS2811': 'WS2811',
      'WS2812': 'WS2812',
      'WS2812B': 'WS2812B',
      'WS2813': 'WS2813',
      'WS2815': 'WS2815',
      'SK6812': 'SK6812',
      'SK6812W': 'SK6812W',
      'SK9822': 'SK9822',
      'APA102': 'APA102',
      'TLC59711': 'TLC59711',
      'UCS1903': 'UCS1903',
      'UCS2903': 'UCS2903',
      'CS8812': 'CS8812',
      'P9813': 'P9813',
    };
  }
  if (key.contains("led_rgb_mapping") && file.contains("display")) {
    return const {
      'RGB': 'RGB',
      'RBG': 'RBG',
      'GRB': 'GRB',
      'GBR': 'GBR',
      'BRG': 'BRG',
      'BGR': 'BGR',
    };
  }
  if (file.contains('artnet') && key.contains('protocol')) {
    return const {'artnet': 'Art-Net', 'sacn': 'sACN'};
  }
  if (key.contains('merge_mode')) return const {'htp': 'HTP', 'ltp': 'LTP'};
  final items = formChoices['$file/$key'];
  if (items != null) {
    const labels = {
      'hex': 'Hexadecimal',
      'pct': 'Percentage',
      'dec': 'Decimal',
      'led': 'LED',
      'servo': 'Servo',
    };
    return {for (final v in items) v: labels[v] ?? v};
  }
  return null;
}
