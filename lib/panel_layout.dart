import 'package:material_ui/material_ui.dart';

import 'config_file.dart';
import 'style.dart';

/// Front view. The firmware stores chain order in bit 0, each tile's
/// half-turn in bits 1 and 2, and portrait mounting in bit 3.
class PanelLayout extends StatelessWidget {
  const PanelLayout({
    super.key,
    required this.data,
    required this.change,
    required this.pattern,
    required this.test,
  });
  final ConfigFile data;
  final ValueChanged<Settings> change;
  final String? pattern;
  final ValueChanged<String> test;

  int get wiring => data.draft['panel_wiring'];
  bool get dual => data.draft['panel_count'] == 2;
  bool get portrait => dual && (wiring & 8) != 0;
  List<String> get names =>
      portrait ? const ['Left', 'Right'] : const ['Top', 'Bottom'];
  bool reversed(int i) => (wiring & (2 << i)) != 0;

  Widget choice(
    String label,
    int selected,
    List<String> items,
    ValueChanged<int> select,
  ) {
    return Row(
      children: [
        SizedBox(width: 112, child: Text(label)),
        Expanded(
          child: DropdownButton<int>(
            key: ValueKey(label),
            value: selected,
            isExpanded: true,
            items: [
              for (final (i, item) in items.indexed)
                DropdownMenuItem(
                  value: i,
                  child: Text(item, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (i) {
              if (i != null) select(i);
            },
          ),
        ),
      ],
    );
  }

  Widget settings() {
    return Column(
      children: [
        choice(
          'Layout',
          dual ? (portrait ? 2 : 1) : 0,
          ['Single · 64 × 32', 'Stacked · 64 × 64', 'Side by side · 64 × 64'],
          (i) {
            change({
              'panel_count': i == 0 ? 1 : 2,
              'panel_wiring': i == 0 ? 0 : (wiring & 7) | (i == 2 ? 8 : 0),
            });
          },
        ),
        if (dual) ...[
          choice(
            'First connected',
            wiring & 1,
            names,
            (i) => change({'panel_wiring': (wiring & 14) | i}),
          ),
          for (int i = 0; i < 2; i++)
            choice(
              '${names[i]} panel',
              reversed(i) ? 1 : 0,
              portrait
                  ? ['90° clockwise', '90° anticlockwise']
                  : ['Upright', '180°'],
              (turn) => change({
                'panel_wiring': (wiring & ~(2 << i)) | (turn << (i + 1)),
              }),
            ),
        ],
      ],
    );
  }

  Widget diagram() {
    return SizedBox(
      width: 168,
      height: dual ? 168 : 84,
      child: Flex(
        direction: portrait ? Axis.horizontal : Axis.vertical,
        children: [
          for (int i = 0; i < (dual ? 2 : 1); i++)
            Expanded(
              child: Container(
                margin: const EdgeInsets.all(1),
                decoration: surface(color: sidebar, border: edge, radius: 2),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    RotatedBox(
                      quarterTurns:
                          (portrait ? 1 : 0) + (dual && reversed(i) ? 2 : 0),
                      child: const Icon(
                        Icons.arrow_upward,
                        size: 24,
                        color: accent,
                      ),
                    ),
                    Text(
                      dual
                          ? '${names[i]} • ${(wiring & 1) == i ? 1 : 2}'
                          : 'Single',
                      style: caption,
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget reference(String name, String title, String help) {
    final active = pattern == name;
    return OutlinedButton(
      key: ValueKey('align-$name'),
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.all(10),
        side: BorderSide(color: active ? accent : edge),
      ),
      onPressed: active ? null : () => test(name),
      child: Row(
        children: [
          CustomPaint(
            size: Size(64, data.firmware.activeCount == 25 ? 64 : 32),
            painter: _Reference(name),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  active ? '$title · Live' : title,
                  style: TextStyle(
                    color: active ? accent : ink,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  help,
                  style: const TextStyle(
                    color: muted,
                    fontSize: 13,
                    fontWeight: FontWeight.normal,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final spec = data.firmware;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text('Panel layout · Front view', style: caption),
        const SizedBox(height: 6),
        ColoredBox(
          color: panel,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: LayoutBuilder(
              builder: (_, box) => box.maxWidth >= 540
                  ? Row(
                      children: [
                        diagram(),
                        const SizedBox(width: 24),
                        Expanded(child: settings()),
                      ],
                    )
                  : Column(children: [diagram(), settings()]),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Text(
          spec.count != spec.activeCount
              ? 'Save and reboot to change panel count. Test patterns use the running layout until then.'
              : dual
              ? 'Panel 1 connects directly to the controller. Arrows mark each panel’s physical top edge. Save to apply wiring.'
              : 'Select a two-panel layout to configure chain order and rotation.',
          style: TextStyle(
            color: spec.count != spec.activeCount ? accent : muted,
            fontSize: 13,
          ),
        ),
        if (pattern != null) ...[
          const SizedBox(height: 16),
          const Text(
            'Alignment tests · Select to replace the live picture',
            style: caption,
          ),
          const SizedBox(height: 6),
          LayoutBuilder(
            builder: (_, box) {
              final width = box.maxWidth >= 560
                  ? (box.maxWidth - 10) / 2
                  : box.maxWidth;
              return Wrap(
                spacing: 10,
                runSpacing: 6,
                children: [
                  SizedBox(
                    width: width,
                    child: reference(
                      'grid',
                      'Check seam',
                      'Yellow only on the outside. No yellow at the centre seam.',
                    ),
                  ),
                  SizedBox(
                    width: width,
                    child: reference(
                      'ramps',
                      'Check orientation',
                      'Red at the top, grey at the bottom. All bands brighten to the right.',
                    ),
                  ),
                ],
              );
            },
          ),
        ],
        const SizedBox(height: 16),
      ],
    );
  }
}

class _Reference extends CustomPainter {
  const _Reference(this.name);
  final String name;

  @override
  void paint(Canvas canvas, Size size) {
    final pen = Paint();
    final rect = Offset.zero & size;
    if (name == 'grid') {
      canvas.drawRect(rect, pen..color = Colors.black);
      pen.color = const Color(0xff00ffff);
      for (double x = 8; x < size.width; x += 8) {
        canvas.drawRect(Rect.fromLTWH(x, 0, 1, size.height), pen);
      }
      for (double y = 8; y < size.height; y += 8) {
        canvas.drawRect(Rect.fromLTWH(0, y, size.width, 1), pen);
      }
      canvas.drawRect(
        rect.deflate(.5),
        pen
          ..color = const Color(0xffffff00)
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1,
      );
    } else {
      final h = size.height / 4;
      for (final (i, colour) in const [
        Color(0xffff0000),
        Color(0xff00ff00),
        Color(0xff0000ff),
        Colors.white,
      ].indexed) {
        pen.shader = LinearGradient(colors: [Colors.black, colour])
            .createShader(rect);
        canvas.drawRect(Rect.fromLTWH(0, i * h, size.width, h), pen);
      }
    }
  }

  @override
  bool shouldRepaint(_Reference old) => name != old.name;
}
