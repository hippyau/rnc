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
    key == 'panel_gamma_tenths' ? (value / 10).toStringAsFixed(1) : '$value%';

// Match RgbPanelDmx::SetCalibration, including its two rounding stages.
Color panelSample(Settings values, int level) {
  final gamma = (values['panel_gamma_tenths'] ?? 10) / 10;
  final curve = (255 * math.pow(level / 255, gamma)).round();
  final brightness = values['panel_brightness'] ?? 100;
  int channel(String name) =>
      curve * (values['panel_${name}_gain'] ?? 100) * brightness ~/ 10000;
  return Color.fromARGB(255, channel('red'), channel('green'), channel('blue'));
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
    final label = panelControls[key]!;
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
              activeColor: _tracks[key],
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

  Widget preview() {
    final saved = [
      for (int i = 0; i <= 255; i++) panelSample(data.confirmed, i),
    ];
    final draft = [for (int i = 0; i <= 255; i++) panelSample(data.draft, i)];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Grey ramp preview', style: caption),
        const SizedBox(height: 8),
        CustomPaint(
          size: const Size(double.infinity, 86),
          painter: _Response(draft, data.draft),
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
        if (k != 'panel_brightness') k: k == 'panel_gamma_tenths' ? 10 : 100,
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
      final colour = _tracks[key]!;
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
