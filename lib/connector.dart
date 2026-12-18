import 'package:material_ui/material_ui.dart';

import 'nodes.dart';

/// Representative hardware for the advertised function. Discovery doesn't
/// specify the physical connector fitted to an individual board.
enum Connector {
  dmx('xlr5', 'DMX / RDM'),
  ltc('ltc3', 'LTC'),
  hub75('hub75', 'RGB panel'),
  pixel('pixel', 'Pixel'),
  midi('midi', 'MIDI'),
  network('ethernet', 'Network');

  const Connector(this.filename, this.label);
  final String filename;
  final String label;
  String get asset => 'graphics/$filename.jpg';

  static Connector forNode(NodeRecord node) {
    final type = node.type.trim().toUpperCase();
    final output = node.outputType.trim().toUpperCase();
    // Version 1 used the LTC socket even on clocks with a DMX output.
    if (type.contains('LTC')) return ltc;
    if (type.contains('MIDI')) return midi;
    return switch (output.isEmpty ? type : output) {
      'DMX' || 'DMX512' || 'RDM' => dmx,
      'LTC' || 'TIMECODE' => ltc,
      'RGB PANEL' || 'HUB75' => hub75,
      'PIXEL' || 'PIXELS' => pixel,
      'MIDI' => midi,
      _ => network,
    };
  }
}

class ConnectorPhoto extends StatelessWidget {
  const ConnectorPhoto(this.node, {super.key, this.size = 44});
  final NodeRecord node;
  final double size;

  @override
  Widget build(BuildContext context) {
    final connector = Connector.forNode(node);
    return Tooltip(
      message: node.udpOnly
          ? '${connector.label} · UDP discovery only'
          : connector.label,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: ColoredBox(
          color: Colors.white,
          child: Image.asset(
            connector.asset,
            width: size,
            height: size,
            fit: BoxFit.contain,
            filterQuality: FilterQuality.medium,
            excludeFromSemantics: true,
          ),
        ),
      ),
    );
  }
}
