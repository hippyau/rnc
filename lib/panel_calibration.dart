import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'config_file.dart';
import 'firmware_settings.dart';
import 'style.dart';

const _tracks = {
  'panel_brightness': accent,
  'panel_gamma_tenths': Color(0xffc8cbd2),
  'panel_red_gain': Color(0xffff7770),
  'panel_green_gain': Color(0xff72cd86),
  'panel_blue_gain': Color(0xff72aafa),
};

String calibrationValue(String key, int value) =>
    primaryKey(key) == 'panel_gamma_tenths'
    ? (value / 10).toStringAsFixed(1)
    : '$value%';

// Match RgbPanelDmx::SetCalibration, including its two rounding stages.
Color panelSample(Settings values, int level) {
  final gamma = (values['panel_gamma_tenths'] ?? 10) / 10;
  final curve = (255 * math.pow(level / 255, gamma)).round();
  final brightness = values['panel_brightness'] ?? 100;
  int channel(String name) =>
      curve * (values['panel_${name}_gain'] ?? 100) * brightness ~/ 10000;
  return Color.fromARGB(255, channel('red'), channel('green'), channel('blue'));
}

// Mirror both H3 encoder paths. Counts describe PWM drive, not light output.
List<int> panelPwm(Settings profile, int level, bool fine) {
  final gamma = (profile['panel_gamma_tenths'] ?? 10) / 10;
  final curve = ((fine ? 65535 : 255) * math.pow(level / 255, gamma)).round();
  int pulses(String channel) {
    final scale =
        (profile['panel_${channel}_gain'] as int) *
        (profile['panel_brightness'] as int);
    if (fine) {
      const denominator = 65535 * 5000;
      return (curve * scale * 84 + denominator ~/ 2) ~/ denominator;
    }
    return (curve * scale ~/ 10000) * 84 ~/ 255;
  }

  return [pulses('red'), pulses('green'), pulses('blue')];
}

bool supportsHalfDuty(Settings values) {
  for (final prefix in [
    'panel',
    if (values['panel_independent'] == 1) 'panel2',
  ]) {
    for (final channel in ['red', 'green', 'blue']) {
      if (values['${prefix}_brightness'] * values['${prefix}_${channel}_gain'] >
          5000) {
        return false;
      }
    }
  }
  return true;
}

Color pwmSample(Settings profile, int level, bool fine) {
  final rgb = panelPwm(profile, level, fine);
  int drive(int i) => (rgb[i] * 255 / (fine ? 168 : 84)).round();
  return Color.fromARGB(255, drive(0), drive(1), drive(2));
}

class PanelCorrections extends StatelessWidget {
  const PanelCorrections({
    super.key,
    required this.data,
    required this.keys,
    required this.change,
    required this.edit,
  });
  final ConfigFile data;
  final List<String> keys;
  final ValueChanged<Settings> change;
  final ValueChanged<String> edit;

  @override
  Widget build(BuildContext context) {
    final first = PanelCalibration(
      data: data,
      keys: keys,
      change: change,
      edit: edit,
    );
    if (!data.firmware.dualCalibration) return first;
    final separate = data.firmware.independent;
    final wiring = data.draft['panel_wiring'];
    String title(int index) {
      final name = 'Panel ${index + 1}';
      if (wiring is! int) return name;
      final positions = (wiring & 8) != 0
          ? ['Left', 'Right']
          : ['Top', 'Bottom'];
      return '$name · ${positions[index ^ (wiring & 1)]}';
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            TextButton.icon(
              onPressed: () => change({'panel_independent': separate ? 0 : 1}),
              icon: Icon(
                separate ? Icons.check_box : Icons.check_box_outline_blank,
                size: 18,
              ),
              label: const Text('Adjust separately'),
            ),
            Text(
              separate
                  ? 'Panel 1 connects to the controller.'
                  : 'Both panels use panel 1 settings.',
              style: caption,
            ),
          ],
        ),
        if (separate)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(title(0)),
          ),
        first,
        if (separate) ...[
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(title(1)),
              TextButton.icon(
                icon: const Icon(Icons.content_copy, size: 16),
                onPressed:
                    secondControls.any(
                      (k) => data.draft[k] != data.draft[primaryKey(k)],
                    )
                    ? () => change(data.copyFirstPanel)
                    : null,
                label: const Text('Copy panel 1'),
              ),
            ],
          ),
          PanelCalibration(
            data: data,
            keys: keys.map(secondKey).toList(),
            change: change,
            edit: edit,
          ),
        ],
      ],
    );
  }
}

class PanelCalibration extends StatelessWidget {
  const PanelCalibration({
    super.key,
    required this.data,
    required this.keys,
    required this.change,
    required this.edit,
  });
  final ConfigFile data;
  final List<String> keys;
  final ValueChanged<Settings> change;
  final ValueChanged<String> edit;

  Widget control(String key) {
    final label = panelControls[primaryKey(key)]!;
    final value = data.draft[key] as int;
    final saved = data.confirmed[key] as int;
    final (low, high) = data.firmware.range(key)!;
    final text = calibrationValue(key, value);
    return Row(
      children: [
        SizedBox(
          width: 86,
          child: Text(
            label,
            style: TextStyle(color: value != saved ? accent : ink),
          ),
        ),
        Expanded(
          child: Semantics(
            label: label,
            child: Slider(
              key: ValueKey(key),
              value: value.clamp(low, high).toDouble(),
              min: low.toDouble(),
              max: high.toDouble(),
              divisions: high - low,
              activeColor: _tracks[primaryKey(key)],
              label: text,
              semanticFormatterCallback: (v) =>
                  calibrationValue(key, v.round()),
              onChanged: (v) => change({key: v.round()}),
            ),
          ),
        ),
        SizedBox(
          width: 58,
          child: Tooltip(
            message: 'Enter $label',
            child: TextButton(
              key: ValueKey('edit-$key'),
              style: TextButton.styleFrom(
                padding: EdgeInsets.zero,
                minimumSize: const Size(54, 32),
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                backgroundColor: canvas,
              ),
              onPressed: () => edit(key),
              child: Text(
                text,
                style: const TextStyle(
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
        ),
        SizedBox(
          width: 36,
          child: value == saved
              ? null
              : IconButton(
                  tooltip: 'Undo $label to ${calibrationValue(key, saved)}',
                  icon: const Icon(Icons.undo, size: 17, color: accent),
                  onPressed: () => change({key: saved}),
                ),
        ),
      ],
    );
  }

  Settings profile(Settings values) => secondControls.contains(keys.first)
      ? {for (final key in panelControls.keys) key: values[secondKey(key)]}
      : values;

  Widget preview() {
    final initial = profile(data.confirmed);
    final current = profile(data.draft);
    final compare =
        data.firmware.dualCalibration && data.draft['panel_precision'] is int;
    final fine =
        compare &&
        data.draft['panel_precision'] == 1 &&
        supportsHalfDuty(data.draft);
    final level = switch (data.draft['panel_pattern']) {
      'grey25' => 64,
      'grey75' => 191,
      _ => 128,
    };
    List<Color> ramp(Settings profile, bool half) => [
      for (int i = 0; i <= 255; i++)
        compare ? pwmSample(profile, i, half) : panelSample(profile, i),
    ];
    final saved = ramp(initial, fine && supportsHalfDuty(data.confirmed));
    final draft = ramp(current, fine);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (compare)
          Text(
            '${(level * 100 / 255).round()}% grey · RGB pulses  ${panelPwm(current, level, fine).join(' / ')}',
            style: caption,
          )
        else
          const Text('Grey ramp preview', style: caption),
        const SizedBox(height: 8),
        CustomPaint(
          size: const Size(double.infinity, 86),
          painter: _Response(draft, current),
        ),
        const SizedBox(height: 8),
        for (final (title, colours) in [
          (data.inheritedPreview ? 'Initial' : 'Saved', saved),
          ('Draft', draft),
        ])
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Row(
              children: [
                SizedBox(
                  width: 50,
                  child: Text(
                    title,
                    style: const TextStyle(color: muted, fontSize: 12),
                  ),
                ),
                Expanded(
                  child: Container(
                    height: 18,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(colors: colours),
                    ),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final neutral = <String, int>{
      for (final k in keys)
        if (primaryKey(k) != 'panel_brightness')
          k: primaryKey(k) == 'panel_gamma_tenths' ? 10 : 100,
    };
    final sliders = Column(children: [for (final k in keys) control(k)]);
    return ColoredBox(
      color: panel,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            LayoutBuilder(
              builder: (_, box) => box.maxWidth >= 620
                  ? Row(
                      children: [
                        Expanded(flex: 5, child: sliders),
                        const SizedBox(width: 16),
                        Expanded(flex: 3, child: preview()),
                      ],
                    )
                  : Column(
                      children: [
                        sliders,
                        const SizedBox(height: 8),
                        preview(),
                        const SizedBox(height: 12),
                      ],
                    ),
            ),
            const Divider(height: 12),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 12,
              children: [
                const Text(
                  'Higher gamma darkens midtones.',
                  style: TextStyle(fontSize: 13, color: muted),
                ),
                if (neutral.isNotEmpty)
                  TextButton.icon(
                    icon: const Icon(Icons.tune, size: 16),
                    onPressed:
                        neutral.keys.any((k) => data.draft[k] != neutral[k])
                        ? () => change(neutral)
                        : null,
                    label: Text(
                      neutral.length == 4
                          ? 'Neutral colour'
                          : 'Reset shown values',
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Response extends CustomPainter {
  _Response(this.samples, this.values);
  final Settings values;
  final List<Color> samples;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint()..color = sidebar;
    canvas.drawRect(Offset.zero & size, pen);
    pen
      ..color = edge
      ..strokeWidth = 1;
    for (var i = 1; i < 4; i++) {
      final x = size.width * i / 4, y = size.height * i / 4;
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }
    canvas.drawLine(
      Offset(0, size.height),
      Offset(size.width, 0),
      pen..color = muted.withValues(alpha: .6),
    );
    pen
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    // Combine coincident channels into a single white or secondary-colour line.
    final lines = <double, ({Color colour, double Function(Color) read})>{};
    for (final (key, read) in [
      ('panel_red_gain', (Color c) => c.r),
      ('panel_green_gain', (Color c) => c.g),
      ('panel_blue_gain', (Color c) => c.b),
    ]) {
      final peak = (values[key] ?? 100).toDouble();
      final previous = lines[peak]?.colour;
      final colour = _tracks[primaryKey(key)]!;
      lines[peak] = (
        colour: previous == null
            ? colour
            : Color.from(
                alpha: 1,
                red: math.max(previous.r, colour.r),
                green: math.max(previous.g, colour.g),
                blue: math.max(previous.b, colour.b),
              ),
        read: read,
      );
    }
    for (final line in lines.values) {
      final path = Path()..moveTo(0, size.height - 1);
      for (int i = 1; i < samples.length; i++) {
        path.lineTo(
          i * size.width / 255,
          1 + (1 - line.read(samples[i])) * (size.height - 2),
        );
      }
      canvas.drawPath(path, pen..color = line.colour);
    }
  }

  @override
  bool shouldRepaint(_Response old) => true;
}
