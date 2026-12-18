import 'package:flutter_colorpicker/flutter_colorpicker.dart'
    show ColorPicker, PaletteType;
import 'package:material_ui/material_ui.dart';

import 'stringclean.dart';
import 'style.dart';

class ColourEditor extends StatefulWidget {
  const ColourEditor({
    super.key,
    required this.label,
    required this.initial,
    this.onPreview,
    this.previewNote,
  });
  final ValueChanged<String>? onPreview;
  final String? previewNote;
  final String label;
  final String initial;

  @override
  State<ColourEditor> createState() => _ColourEditorState();
}

class _ColourEditorState extends State<ColourEditor> {
  late String selected = widget.initial.toLowerCase();
  int pickerVersion = 0;

  void choose(String hex, {bool reset = false}) {
    if (hex == selected && !reset) return;
    if (hex != selected) widget.onPreview?.call(hex);
    setState(() {
      selected = hex;
      if (reset) pickerVersion++;
    });
  }

  @override
  Widget build(BuildContext context) {
    final changed = selected != widget.initial.toLowerCase();
    final colour = HexColor.fromHex(selected);
    return AlertDialog(
      title: Text(widget.label),
      content: SizedBox(
        width: 340,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.onPreview == null
                    ? 'Choose a colour, then save the section and reboot the node to apply it.'
                    : [
                        if (widget.previewNote != null) widget.previewNote!,
                        'Live preview over UDP. Cancel restores the opening colour. Choose Done, then Save to keep it.',
                      ].join(' '),
                style: const TextStyle(color: muted),
              ),
              const SizedBox(height: 18),
              ColorPicker(
                key: ValueKey(pickerVersion),
                pickerColor: colour,
                onColorChanged: (color) => choose(color.toHex().substring(3)),
                colorPickerWidth: 330,
                portraitOnly: true,
                pickerAreaHeightPercent: .6,
                enableAlpha: false,
                displayThumbColor: true,
                paletteType: PaletteType.hsv,
                labelTypes: const [],
                pickerAreaBorderRadius: BorderRadius.circular(10),
              ),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  for (final preset in [
                    'ff354f',
                    'ff9100',
                    'ffdb24',
                    '00ff00',
                    '00dfff',
                    '375aff',
                    'c84cff',
                    'ffffff',
                  ])
                    IconButton(
                      tooltip: '#${preset.toUpperCase()}',
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(
                        width: 31,
                        height: 34,
                      ),
                      onPressed: () => choose(preset, reset: true),
                      icon: Icon(
                        Icons.circle,
                        color: HexColor.fromHex(preset),
                        size: 28,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(
                    '#${selected.toUpperCase()}',
                    style: mono.copyWith(color: Colors.white, fontSize: 16),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: changed
                        ? () =>
                              choose(widget.initial.toLowerCase(), reset: true)
                        : null,
                    icon: const Icon(Icons.undo),
                    label: const Text('Undo'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () =>
              Navigator.pop(context, changed ? selected : widget.initial),
          child: const Text('Done'),
        ),
      ],
    );
  }
}
