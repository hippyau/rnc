import 'dart:math' as math;

import 'package:flutter/gestures.dart' show DragStartBehavior;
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

int calibrationFactor(String key) =>
    (controlKey(key) == 'panel_gamma_tenths' ? 10 : 1) *
    (isFineKey(key) ? 10 : 1);

String calibrationValue(String key, int value) {
  final factor = calibrationFactor(key);
  final text = (value / factor).toStringAsFixed(
    factor == 100
        ? 2
        : factor == 10
        ? 1
        : 0,
  );
  return controlKey(key) == 'panel_gamma_tenths' ? text : '$text%';
}

// Firmware interpolates adjacent 16-bit gamma curves for hundredths.
int _curve(Settings profile, int level, bool highDepth) {
  final int gamma =
      profile['panel_gamma_hundredths'] ??
      (profile['panel_gamma_tenths'] ?? 10) * 10;
  final base = gamma ~/ 10;
  final weight = gamma % 10;
  int sample(int index, int max) =>
      (max * math.pow(level / 255, index / 10)).round();
  if (weight == 0) return sample(base, highDepth ? 65535 : 255);
  final curve =
      (sample(base, 65535) * (10 - weight) +
          sample(base + 1, 65535) * weight +
          5) ~/
      10;
  return highDepth ? curve : (curve + 128) ~/ 257;
}

int _scale(Settings profile, String channel, [String prefix = 'panel']) {
  int tenths(String key) =>
      profile['${key}_tenths'] ?? (profile[key] ?? 100) * 10;
  return tenths('${prefix}_${channel}_gain') * tenths('${prefix}_brightness');
}

Color panelSample(Settings values, int level) {
  final curve = _curve(values, level, false);
  int channel(String name) => curve * _scale(values, name) ~/ 1000000;
  return Color.fromARGB(255, channel('red'), channel('green'), channel('blue'));
}

// Mirror both H3 encoder paths. Counts describe PWM drive, not light output.
List<int> panelPwm(Settings profile, int level, bool fine) {
  final curve = _curve(profile, level, fine);
  int pulses(String channel) {
    final scale = _scale(profile, channel);
    if (fine) {
      const denominator = 65535 * 500000;
      return (curve * scale * 84 + denominator ~/ 2) ~/ denominator;
    }
    return (curve * scale ~/ 1000000) * 84 ~/ 255;
  }

  return [pulses('red'), pulses('green'), pulses('blue')];
}

bool supportsHalfDuty(Settings values) {
  for (final prefix in [
    'panel',
    if (values['panel_independent'] == 1) 'panel2',
  ]) {
    for (final channel in ['red', 'green', 'blue']) {
      if (_scale(values, channel, prefix) > 500000) return false;
    }
  }
  return true;
}

Color pwmSample(Settings profile, int level, bool fine) {
  final rgb = panelPwm(profile, level, fine);
  int drive(int i) => (rgb[i] * 255 / (fine ? 168 : 84)).round();
  return Color.fromARGB(255, drive(0), drive(1), drive(2));
}

class PanelCorrections extends StatefulWidget {
  const PanelCorrections({
    super.key,
    required this.test,
    required this.uncertain,
    required this.data,
    required this.keys,
    required this.change,
    required this.edit,
  });
  final ConfigFile data;
  final List<String> keys;
  final ValueChanged<Settings> change;
  final ValueChanged<String> edit;

  final ValueChanged<String> test;
  final bool uncertain;
  @override
  State<PanelCorrections> createState() => _PanelCorrectionsState();
}

class _PanelCorrectionsState extends State<PanelCorrections> {
  String? previousPattern;
  int target = 1;

  static const fields = {
    'grey25': (
      '25% grey',
      64,
      'panel_brightness',
      'Start at low brightness. Dim the brighter panel until the seam fades.',
    ),
    'grey75': (
      '75% grey',
      191,
      'panel_brightness',
      'Dim the brighter panel until the seam fades.',
    ),
    'red': (
      'Red',
      255,
      'panel_red_gain',
      'Reduce red gain on the brighter side.',
    ),
    'green': (
      'Green',
      255,
      'panel_green_gain',
      'Reduce green gain on the brighter side.',
    ),
    'blue': (
      'Blue',
      255,
      'panel_blue_gain',
      'Reduce blue gain on the brighter side.',
    ),
    'grey50': (
      '50% grey',
      128,
      'panel_gamma_tenths',
      'Raise gamma to darken the midtones.',
    ),
    'match': (
      'Check bands',
      0,
      '',
      'Check for a seam in each band. Revisit any colour that differs.',
    ),
  };

  Widget match(String Function(int) title) {
    final data = widget.data;
    final pattern = data.draft['panel_pattern'] as String;
    final finish = TextButton(
      onPressed: () {
        final previous = previousPattern!;
        setState(() => previousPattern = null);
        if (fields.containsKey(pattern) && previous != pattern) {
          widget.test(previous);
        }
      },
      child: const Text('Finish matching'),
    );
    if (!data.firmware.independent) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          const Text('Both panels now share a profile.'),
          TextButton(
            onPressed: () => widget.change({'panel_independent': 1}),
            child: const Text('Adjust separately'),
          ),
          finish,
        ],
      );
    }
    final field = widget.uncertain ? null : fields[pattern];
    final keys = target == 0
        ? widget.keys
        : widget.keys.map(secondKey).toList();
    final controls = PanelCalibration(
      data: data,
      keys: keys,
      change: widget.change,
      edit: widget.edit,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Adjust'),
            for (final index in [0, 1])
              ChoiceChip(
                label: Text(title(index)),
                selected: target == index,
                onSelected: (_) => setState(() => target = index),
              ),
            Text('Reference · ${title(1 - target)}', style: caption),
            finish,
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 6,
          runSpacing: 4,
          children: [
            for (final entry in fields.entries)
              ChoiceChip(
                label: Text(entry.value.$1),
                selected: !widget.uncertain && pattern == entry.key,
                onSelected: (_) => widget.test(entry.key),
              ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 12),
          child: Text(
            widget.uncertain
                ? 'Matching paused. Retry any pending preview, then select a field.'
                : field?.$4 ?? 'Select a matching field above to send equal input to both panels.',
          ),
        ),
        if (field != null && field.$2 != 0) ...[
          controls.control(keys.firstWhere((k) => controlKey(k) == field.$3)),
          pulseSteps(controls, field.$2, field.$3),
        ] else if (!widget.uncertain && pattern == 'match')
          controls,
        const SizedBox(height: 8),
        const Text(
          'Finish matching returns to the previous pattern. Save keeps the calibration. Revert restores saved values.',
          style: caption,
        ),
      ],
    );
  }

  Widget pulseSteps(PanelCalibration controls, int level, String setting) {
    final data = widget.data;
    final draft = data.draft;
    final half = draft['panel_precision'] == 1 && supportsHalfDuty(draft);
    final key = controls.keys.firstWhere((k) => controlKey(k) == setting);
    final value = draft[key] as int;
    final (low, high) = data.firmware.range(key)!;
    final channel = [
      'panel_red_gain',
      'panel_green_gain',
      'panel_blue_gain',
    ].indexOf(setting);
    final current = controls.profile(draft);
    final reference = target == 1
        ? draft
        : {for (final k in data.firmware.controls) k: draft[secondKey(k)]};
    String drive(Settings profile) {
      final rgb = panelPwm(profile, level, half);
      return channel < 0 ? rgb.join(' / ') : rgb[channel].toString();
    }

    final initial = drive(current);
    // Each channel is monotonic for one control at a fixed input level.
    // Find the first changed count, keeping the PWM mode fixed.
    int? next(int direction) {
      int end = direction > 0 ? high : low;
      bool possible(int v) => !half || supportsHalfDuty({...draft, key: v});
      bool differs(int v) => drive({...current, primaryKey(key): v}) != initial;
      int start = value;
      while ((end - start).abs() > 1) {
        final middle = (start + end) ~/ 2;
        if (!possible(middle) || differs(middle)) {
          end = middle;
        } else {
          start = middle;
        }
      }
      return possible(end) && differs(end) ? end : null;
    }

    Widget step(int direction) {
      final nextValue = next(direction);
      return OutlinedButton(
        key: ValueKey('pulse-$direction'),
        onPressed: nextValue == null
            ? null
            : () => widget.change({key: nextValue}),
        child: Text(
          '${direction < 0 ? "−" : "+"}  ${nextValue == null ? "Limit" : calibrationValue(key, nextValue)}',
        ),
      );
    }

    return Wrap(
      spacing: 10,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        Text(
          '${channel < 0 ? "RGB" : fields[draft["panel_pattern"]]!.$1} pulses · Adjusted $initial · Reference ${drive(reference)}',
          style: mono,
        ),
        const Text('Next PWM change', style: caption),
        step(-1),
        step(1),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final data = widget.data;
    final keys = widget.keys;
    final change = widget.change;
    final edit = widget.edit;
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

    final canMatch =
        data.draft['panel_pattern'] is String &&
        keys.length == panelControls.length;
    if (canMatch && previousPattern != null) return match(title);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            if (canMatch)
              OutlinedButton.icon(
                icon: const Icon(Icons.compare, size: 18),
                label: const Text('Match panels'),
                onPressed: () {
                  final pattern = data.draft['panel_pattern'] as String;
                  setState(() {
                    previousPattern = pattern;
                    target = 1;
                  });
                  if (!separate) change({'panel_independent': 1});
                  widget.test('grey25');
                },
              ),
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
                    data.firmware.controls
                        .map(secondKey)
                        .any((k) => data.draft[k] != data.draft[primaryKey(k)])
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
    final label = panelControls[controlKey(key)]!;
    final value = data.draft[key] as int;
    final saved = data.confirmed[key] as int;
    final (low, high) = data.firmware.range(key)!;
    final text = calibrationValue(key, value);
    void adjust(int next) {
      final target = next.clamp(low, high);
      if (target != data.draft[key]) change({key: target});
    }

    Widget step(int delta) {
      final up = delta > 0;
      final target = value + delta;
      return SizedBox.square(
        dimension: 32,
        child: IconButton(
          key: ValueKey('${up ? "increase" : "decrease"}-$key'),
          tooltip:
              '${up ? "Increase" : "Decrease"} $label by ${calibrationValue(key, 1)}',
          padding: EdgeInsets.zero,
          icon: Icon(up ? Icons.add : Icons.remove, size: 16),
          onPressed: target < low || target > high
              ? null
              : () => adjust((data.draft[key] as int) + delta),
        ),
      );
    }

    final slider = Semantics(
      label: label,
      child: Slider(
        key: ValueKey(key),
        value: value.clamp(low, high).toDouble(),
        min: low.toDouble(),
        max: high.toDouble(),
        divisions: high - low,
        allowedInteraction: SliderInteraction.slideOnly,
        activeColor: _tracks[controlKey(key)],
        label: text,
        semanticFormatterCallback: (v) => calibrationValue(key, v.round()),
        onChanged: (v) => adjust(v.round()),
      ),
    );
    return LayoutBuilder(
      builder: (_, box) {
        final compact = box.maxWidth < 370;
        final row = Row(
          children: [
            SizedBox(
              width: 82,
              child: Text(
                label,
                style: TextStyle(color: value != saved ? accent : ink),
              ),
            ),
            if (compact) const Spacer() else Expanded(child: slider),
            step(-1),
            _FineValue(
              key: ValueKey('fine-$key'),
              onStep: (delta) => adjust((data.draft[key] as int) + delta),
              child: SizedBox(
                width: 66,
                child: Tooltip(
                  message:
                      'Drag sideways for fine adjustment or click to enter $label',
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
            ),
            step(1),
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
        return compact ? Column(children: [row, slider]) : row;
      },
    );
  }

  Settings profile(Settings values) => secondControls.contains(keys.first)
      ? {for (final key in data.firmware.controls) key: values[secondKey(key)]}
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
        if (controlKey(k) != 'panel_brightness')
          k:
              (controlKey(k) == 'panel_gamma_tenths' ? 10 : 100) *
              (isFineKey(k) ? 10 : 1),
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

// Keep sub-step movement across rebuilds while live previews are sent.
class _FineValue extends StatefulWidget {
  const _FineValue({super.key, required this.onStep, required this.child});
  final ValueChanged<int> onStep;
  final Widget child;

  @override
  State<_FineValue> createState() => _FineValueState();
}

class _FineValueState extends State<_FineValue> {
  double remainder = 0;

  @override
  Widget build(BuildContext context) {
    const pixelsPerStep = 16;
    return GestureDetector(
      dragStartBehavior: DragStartBehavior.down,
      onHorizontalDragStart: (_) => remainder = 0,
      onHorizontalDragUpdate: (details) {
        remainder += details.delta.dx;
        final steps = remainder ~/ pixelsPerStep;
        if (steps == 0) return;
        remainder -= steps * pixelsPerStep;
        widget.onStep(steps);
      },
      child: widget.child,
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
      final peak = (values['${key}_tenths'] ?? values[key] ?? 100).toDouble();
      final previous = lines[peak]?.colour;
      final colour = _tracks[controlKey(key)]!;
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
