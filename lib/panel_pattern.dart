import 'package:material_ui/material_ui.dart';

import 'firmware_settings.dart';
import 'style.dart';

class PanelPattern extends StatelessWidget {
  const PanelPattern({
    super.key,
    required this.pattern,
    required this.busy,
    required this.uncertain,
    required this.select,
    this.align,
    this.failedHost,
    this.matching = false,
  });

  final VoidCallback? align;
  final String? failedHost;
  final String pattern;
  final bool matching;
  final bool busy;
  final bool uncertain;
  final ValueChanged<String?> select;

  @override
  Widget build(BuildContext context) {
    final active = pattern != 'off' || uncertain;
    final options = {
      'off': panelPatterns['off']!,
      if (matching) ...matchingPatterns,
      ...panelPatterns,
      if (!panelPatterns.containsKey(pattern) &&
          !(matching && matchingPatterns.containsKey(pattern)))
        pattern: matchingPatterns[pattern] ?? pattern,
    };
    final menu = DropdownButtonHideUnderline(
      child: DropdownButton<String>(
        key: const ValueKey('panel-pattern'),
        value: pattern,
        isExpanded: true,
        onChanged: busy
            ? null
            : (value) {
                if (value != null && value != pattern) select(value);
              },
        items: [
          for (final option in options.entries)
            DropdownMenuItem(
              value: option.key,
              child: Row(
                children: [
                  if (option.key == 'off')
                    const SizedBox(
                      width: 40,
                      child: Icon(
                        Icons.settings_ethernet,
                        size: 20,
                        color: muted,
                      ),
                    )
                  else
                    CustomPaint(
                      size: const Size(40, 20),
                      painter: _PatternIcon(option.key),
                    ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(option.value, overflow: TextOverflow.ellipsis),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
    final alignButton = TextButton.icon(
      onPressed: busy ? null : align,
      icon: const Icon(Icons.grid_view, size: 16),
      label: const Text('Panel layout'),
    );
    final resume = FilledButton.icon(
      onPressed: busy ? null : () => select('off'),
      icon: const Icon(Icons.keyboard_return, size: 17),
      label: const Text('Return to sACN'),
    );
    return Container(
      color: panel,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: LayoutBuilder(
        builder: (_, constraints) {
          final narrow = constraints.maxWidth < (align == null ? 540 : 660);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (!narrow) ...[
                    Text(
                      'Test pattern',
                      style: caption.copyWith(color: active ? accent : muted),
                    ),
                    const SizedBox(width: 20),
                  ],
                  Expanded(child: menu),
                  if (busy)
                    const SizedBox.square(
                      dimension: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else if (uncertain)
                    IconButton(
                      tooltip: 'Refresh pattern',
                      onPressed: () => select(null),
                      icon: const Icon(Icons.refresh),
                    ),
                  if (!narrow && align != null) alignButton,
                  if (!narrow && active) ...[const SizedBox(width: 12), resume],
                ],
              ),
              if (narrow)
                Wrap(
                  children: [
                    if (align != null) alignButton,
                    if (active) resume,
                  ],
                ),
              if (uncertain)
                Text(
                  failedHost == null
                      ? 'Output unconfirmed. Refresh or return to sACN.'
                      : 'Output unconfirmed. Request to $failedHost failed. Check power and Ethernet, then refresh.',
                  style: const TextStyle(color: accent),
                ),
            ],
          );
        },
      ),
    );
  }
}

// Small static identifiers for the panel's built-in patterns.
class _PatternIcon extends CustomPainter {
  const _PatternIcon(this.name);
  final String name;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final pen = Paint()..color = Colors.black;
    canvas.drawRect(rect, pen);
    switch (name) {
      case 'grey':
      case 'ramps':
        final colours = name == 'grey'
            ? [Colors.white]
            : [Colors.red, Colors.green, Colors.blue, Colors.white];
        final h = size.height / colours.length;
        for (var i = 0; i < colours.length; i++) {
          pen.shader = LinearGradient(colors: [Colors.black, colours[i]])
              .createShader(rect);
          canvas.drawRect(Rect.fromLTWH(0, i * h, size.width, h), pen);
        }
      case 'grid':
      case 'checker':
        for (int y = 0; y < 4; y++) {
          for (int x = 0; x < 8; x++) {
            final cell = Rect.fromLTWH(x * 5, y * 5, 5, 5);
            if (name == 'grid') {
              canvas.drawRect(
                cell,
                pen
                  ..style = PaintingStyle.stroke
                  ..color = Colors.cyan,
              );
            } else if ((x + y).isEven) {
              canvas.drawRect(cell, pen..color = Colors.white);
            }
          }
        }
      case 'sweep':
        canvas.drawRect(
          const Rect.fromLTWH(24, 0, 2, 20),
          pen..color = Colors.white,
        );
      default:
        const bars = [
          Colors.white,
          Colors.yellow,
          Colors.cyan,
          Colors.green,
          Colors.purpleAccent,
          Colors.red,
          Colors.blue,
          Colors.black,
        ];
        final colours = switch (name) {
          'red' => [Colors.red],
          'green' => [Colors.green],
          'blue' => [Colors.blue],
          'bars' => bars,
          'match' => [
            const Color(0xff404040),
            const Color(0xff808080),
            const Color(0xffbfbfbf),
            Colors.white,
            Colors.red,
            Colors.green,
            Colors.blue,
          ],
          'grey25' => [const Color(0xff404040)],
          'grey50' => [const Color(0xff808080)],
          'grey75' => [const Color(0xffbfbfbf)],
          _ => [muted],
        };
        final width = size.width / colours.length;
        for (int i = 0; i < colours.length; i++) {
          canvas.drawRect(
            Rect.fromLTWH(i * width, 0, width, size.height),
            pen..color = colours[i],
          );
        }
    }
  }

  @override
  bool shouldRepaint(_PatternIcon old) => name != old.name;
}
