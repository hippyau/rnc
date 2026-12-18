import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';

import 'colour_editor.dart';
import 'config_file.dart';
import 'nodes.dart';
import 'panel_calibration.dart';
import 'panel_pattern.dart';
import 'panel_layout.dart';
import 'firmware_settings.dart';
import 'setting_options.dart';
import 'section_profile.dart';
import 'stringclean.dart';
import 'style.dart';

// Only the read-only Version page expands nested build metadata.
Settings _versionRows(Settings values) {
  final build = values['build'];
  if (build is! Settings || build.isEmpty) return values;
  final rows = Map.of(values)..remove('build');
  for (final entry in build.entries) {
    final key = 'build_${entry.key}';
    var value = entry.value;
    if (entry.key == 'date' && value is String) {
      // The firmware uses C's __DATE__, with a space-padded day.
      final match = RegExp(r'^([A-Za-z]{3})\s+(\d{1,2}) (\d{4})$')
          .firstMatch(value);
      if (match != null) {
        value = '${match[2]} ${match[1]} ${match[3]}';
      }
    }
    rows[rows.containsKey(key) ? '$key (build)' : key] = value;
  }
  return rows;
}

class ConfigScreen extends StatefulWidget {
  const ConfigScreen({
    super.key,
    required this.ipaddress,
    this.api,
    this.rgbPanel = false,
  });
  final String ipaddress;
  final bool rgbPanel;
  final ConfigApi? api;

  @override
  State<ConfigScreen> createState() => ConfigScreenState();
}

class ConfigScreenState extends State<ConfigScreen> {
  late final api = widget.api ?? nodes.apiFor(widget.ipaddress);
  final sections = <String, String>{};
  String selected = '';
  String? search;
  void choose(String path) {
    if (path != selected) load(path);
  }

  ConfigFile? current;
  String? error;
  bool saving = false;
  String? _layoutPattern;
  bool _layoutMatching = false;
  bool _patternBusy = false;
  bool _patternUnconfirmed = false;
  bool _patternRequestFailed = false;
  bool get busy => saving || _patternBusy;
  int generation = 0;

  @override
  void initState() {
    super.initState();
    load();
  }

  Future<bool> canLeave() async {
    if (busy) return false;
    if (current?.firmware.livePanel == true &&
        !current!.calibrationDirty &&
        (_panelTimer != null || _panelRequest != null)) {
      if (!await revertCalibration(current!) || !mounted) return false;
    }
    if (current?.dirty != true) return true;
    final leave =
        await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: const Text('Discard unsaved settings?'),
            content: const Text(
              'All unsaved edits in this section will be lost.',
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Keep editing'),
              ),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Discard'),
              ),
            ],
          ),
        ) ??
        false;
    if (!leave || !mounted) return false;
    return discard(current!);
  }

  // Serialise socket opens so a delayed preview cannot overtake an undo.
  Future<void> _sending = Future.value();
  void preview(String key, String hex) {
    _sending = _sending.then((_) => api.previewColour(key, hex)).catchError((
      Object e,
    ) {
      if (mounted) {
        notify(
          'Could not preview ${prettyConfigText(key)}. Check the display after saving.',
        );
      }
    });
  }

  List<String> changedColours(ConfigFile data) => data.changed
      .where((key) => data.firmware.mode(key) == ApplyMode.preview)
      .toList();

  Timer? _panelTimer;
  Future<void>? _panelRequest;
  bool _queued = false;
  bool _previewFailed = false;

  @override
  void dispose() {
    _panelTimer?.cancel();
    super.dispose();
  }

  void updateCalibration(ConfigFile data, Settings values) {
    setState(() => data.updateCalibration(values));
    if (!data.firmware.livePanel) return;
    schedulePreview(data);
  }

  // Coalesce drag events without overlapping requests on the single-
  // connection firmware. Take the latest complete snapshot at send time.
  void schedulePreview(ConfigFile data) {
    _queued = true;
    if (_panelTimer != null || _panelRequest != null) return;
    _panelTimer = Timer(const Duration(milliseconds: 50), () async {
      _panelTimer = null;
      _queued = false;
      final request = sendPreview(data);
      _panelRequest = request;
      await request;
      _panelRequest = null;
      if (mounted && current == data && !busy && _queued) {
        schedulePreview(data);
      }
    });
  }

  Future<void> sendPreview(ConfigFile data) async {
    var failed = false;
    final restore = !data.calibrationDirty;
    try {
      final settings = restore
          ? <String, dynamic>{}
          : data.firmware.calibrationValues;
      await api.previewPanel(settings);
      if (data.draft['panel_precision'] == 1 &&
          (restore || !supportsHalfDuty(settings))) {
        final actual = await api.read('config/dmxnode');
        data.confirmed['panel_precision'] = data.draft['panel_precision'] =
            actual['panel_precision'];
      }
    } catch (_) {
      failed = true;
    }
    if (mounted && current == data && !saving) {
      setState(() {
        _previewFailed = failed;
        if (failed && restore && !_queued) {
          data.confirmed['panel_preview'] = true;
        }
      });
    }
  }

  Future<void> stopPreview() async {
    _panelTimer?.cancel();
    _panelTimer = null;
    _queued = false;
    await _panelRequest;
  }

  Future<void> selectPattern(
    ConfigFile data,
    String? name, {
    bool? fine,
  }) async {
    if (busy) return;
    setState(() => _patternBusy = true);
    try {
      // Finish any calibration preview first. The node handles one request at a time.
      final pending = _queued;
      await stopPreview();
      if (pending) await sendPreview(data);
      if (name != null) await api.setPanelPattern(name);
      if (fine != null) await api.setPanelPrecision(fine);
      final actual = await api.read('config/dmxnode');
      if (!mounted || current != data) return;
      if (actual['panel_pattern'] is! String) {
        throw const FormatException('Missing pattern');
      }
      if (data.firmware.panelLayout) _layoutPattern = actual['panel_pattern'];
      // Refresh only output status. Keep calibration and unrelated drafts intact.
      for (final key in [
        'panel_pattern',
        'panel_precision',
        'panel_state',
        'panel_peak',
        'panel_bottom_peak',
        'panel_refresh_count',
        'panel_frame_count',
        'panel_replaced',
        'panel_partial',
        'panel_rx_errors',
        'panel_encode_max_us',
      ]) {
        if (actual.containsKey(key) && data.draft.containsKey(key)) {
          data.confirmed[key] = data.draft[key] = actual[key];
        }
      }
      _patternRequestFailed = false;
      if (data.firmware.livePanel &&
          data.firmware.calibrationValues.entries.any(
            (entry) => actual[entry.key] != entry.value,
          )) {
        _previewFailed = true;
      }
      _patternUnconfirmed =
          (name != null && actual['panel_pattern'] != name) ||
          (fine != null && actual['panel_precision'] != (fine ? 1 : 0));
    } catch (_) {
      _patternUnconfirmed = true;
      _patternRequestFailed = true;
    } finally {
      if (mounted) setState(() => _patternBusy = false);
    }
  }

  Future<bool> revertCalibration(ConfigFile data) async {
    if (busy) return false;
    setState(() => saving = true);
    try {
      await stopPreview();
      await api.previewPanel({});
      data.acceptCalibration(await api.read(data.file));
      _previewFailed = false;
      return true;
    } catch (_) {
      // Even if a final slider undo matched the local baseline, the
      // device may still be previewing. Keep Revert available.
      data.confirmed['panel_preview'] = true;
      _previewFailed = true;
      if (mounted) {
        notify('Could not confirm the saved calibration. Try Revert again.');
      }
      return false;
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  Future<bool> discard(ConfigFile data) async {
    if (data.firmware.livePanel &&
        (data.calibrationDirty ||
            _panelTimer != null ||
            _panelRequest != null) &&
        !await revertCalibration(data)) {
      return false;
    }
    if (!mounted) return false;

    for (final key in changedColours(data)) {
      preview(key, data.confirmed[key]);
    }
    setState(data.discard);
    return true;
  }

  Future<void> load([String? file]) async {
    if (!await canLeave() || !mounted) return;
    final request = ++generation;
    setState(() {
      error = null;
      _patternUnconfirmed = false;
      search = null;
      _previewFailed = false;
      current = null;
      if (file != null) selected = file;
    });
    try {
      if (sections.isEmpty) {
        final directory = await api.read('directory');
        if (!mounted || request != generation) return;
        sections.addAll(directory.cast<String, String>());
        sections['version'] = 'Version';
        if (widget.rgbPanel && sections.containsKey('config/dmxnode')) {
          sections['config/dmxnode'] = 'Panel output';
        }
        selected = [
          if (widget.rgbPanel) 'config/dmxnode',
          'ldisplay.txt',
          'config/ltcdisplays',
          'config/rgbpanel',
          'rgbpanel.txt',
          'config/display',
        ].firstWhere(sections.containsKey, orElse: () => sections.keys.first);
        setState(() {});
      }
      final values = await api.read(selected);
      if (!mounted || request != generation) return;
      _layoutPattern = null;
      _layoutMatching = false;
      if (FirmwareSettings(selected, values).panelLayout) {
        updateLayoutReminder(values);
        if (sections.containsKey('config/dmxnode')) {
          try {
            final status = await api.read('config/dmxnode');
            if (!mounted || request != generation) return;
            if (status['panel_pattern'] is String) {
              _layoutPattern = status['panel_pattern'];
              _layoutMatching = FirmwareSettings(
                'config/dmxnode',
                status,
              ).dualCalibration;
            }
          } catch (_) {
            // Layout remains usable on builds without pattern support.
          }
        }
      }
      if (!mounted || request != generation) return;
      setState(
        () => current = ConfigFile(
          selected,
          selected == 'version' ? _versionRows(values) : values,
          api.write,
        ),
      );
    } catch (e) {
      if (mounted && request == generation) {
        setState(
          () => error =
              'Could not read ${sections[selected] ?? "configuration"} from ${widget.ipaddress}.',
        );
      }
    }
  }

  void updateLayoutReminder(Settings values) {
    final label = sections['config/e131']!;
    if (values['reboot_required'] == true) {
      api.pendingReboot.add(label);
    } else if (values['reboot_required'] == false) {
      api.pendingReboot.remove(label);
    }
  }

  String impact(ConfigFile data) {
    final modes = data.changed.map(data.firmware.mode).toSet();
    if (modes.contains(ApplyMode.reboot)) return 'Reboot after saving';
    if (modes.contains(ApplyMode.unknown)) return 'Reboot requirement unknown';
    if (data.firmware.livePanel && data.calibrationDirty) {
      if (_previewFailed) return 'Preview unconfirmed';
      return 'Save to keep calibration';
    }
    if (modes.contains(ApplyMode.preview)) return 'Live preview · Save to keep';
    return 'Applies on save · No reboot';
  }

  Future<void> write(ConfigFile data) async {
    if (busy) return;
    final reboot = data.changed.any(
      (k) => data.firmware.mode(k) == ApplyMode.reboot,
    );
    final liveColours = changedColours(data);
    final message = reboot
        ? 'Settings saved. Reboot to apply settings without live preview.'
        : data.firmware.livePanel && data.calibrationDirty
        ? 'Panel settings saved. No reboot needed.'
        : liveColours.isNotEmpty
        ? 'Display colours saved.'
        : 'Settings saved. ${impact(data)}';
    setState(() => saving = true);
    try {
      if (data.firmware.livePanel) await stopPreview();
      final verify =
          data.firmware.panel ||
          data.firmware.calibration ||
          data.file == 'config/display' ||
          data.file == 'config/e131' && data.firmware.count > 0;
      await data.save(verify: verify ? api.read : null);
      if (data.dirty) {
        if (mounted) {
          notify(
            'The node returned different settings. Review the remaining edits.',
          );
        }
        return;
      }
      _previewFailed = false;
      for (final key in liveColours) {
        preview(key, data.confirmed[key]);
      }
      if (data.firmware.panelLayout) {
        updateLayoutReminder(data.confirmed);
        if (mounted) {
          notify(
            data.confirmed['reboot_required'] == true
                ? 'Layout saved. Reboot to change panel count.'
                : 'Layout saved and applied.',
          );
        }
      } else {
        if (reboot) api.pendingReboot.add(sections[data.file] ?? data.file);
        if (mounted) notify(message);
      }
    } catch (_) {
      if (mounted) {
        if (data.firmware.livePanel) _previewFailed = true;
        notify('Save unconfirmed. Check the device before retrying.');
      }
    } finally {
      if (mounted) setState(() => saving = false);
    }
  }

  void notify(String message) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> editColour(ConfigFile data, String key) async {
    final initial = data.draft[key] as String;
    final live = data.firmware.mode(key) == ApplyMode.preview;
    Timer? timer;
    var lastSent = initial.toLowerCase();
    var latest = lastSent;
    void flush() {
      if (latest == lastSent) return;
      preview(key, latest);
      lastSent = latest;
    }

    final hex = await showDialog<String>(
      context: context,
      builder: (_) => ColourEditor(
        label: prettyConfigText(key),
        initial: initial,
        previewNote: switch (key) {
          'colour_message' => 'Visible when a message is displayed.',
          'colour_fps' || 'colour_info' || 'colour_source' =>
            'RGB panel only. Visible when the field is redrawn.',
          _ => null,
        },
        onPreview: !live
            ? null
            : (value) {
                latest = value;
                if (timer?.isActive != true) {
                  timer = Timer(const Duration(milliseconds: 75), flush);
                }
              },
      ),
    );
    timer?.cancel();
    if (live) {
      latest = (hex ?? initial).toLowerCase();
      flush();
    }
    if (!mounted || hex == null) return;
    final original = data.confirmed[key] as String;
    setState(
      () => data.draft[key] = hex.toLowerCase() == original.toLowerCase()
          ? original
          : hex,
    );
  }

  Widget swatch(ConfigFile data, String key) {
    final hex = data.draft[key] as String;
    final original = data.confirmed[key] as String;
    final name = prettyConfigText(key.replaceFirst(RegExp(r'^colou?r_'), ''));
    return Material(
      color: panel,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(3),
        side: const BorderSide(color: edge),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(3),
        onTap: () => editColour(data, key),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 8, 6, 8),
          child: Row(
            children: [
              Container(
                width: 34,
                height: 34,
                decoration: surface(
                  color: HexColor.fromHex(hex),
                  border: Colors.white24,
                  radius: 2,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      name,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                      overflow: TextOverflow.ellipsis,
                    ),
                    const SizedBox(height: 3),
                    Text('#${hex.toUpperCase()}', style: mono),
                  ],
                ),
              ),
              if (original != hex)
                IconButton(
                  tooltip: 'Undo $name to #${original.toUpperCase()}',
                  onPressed: () {
                    if (data.firmware.mode(key) == ApplyMode.preview) {
                      preview(key, original);
                    }
                    setState(() => data.draft[key] = original);
                  },
                  icon: const Icon(Icons.undo, size: 19, color: accent),
                )
              else
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Icon(Icons.edit_outlined, size: 16, color: muted),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> editValue(ConfigFile data, String key) async {
    final current = data.draft[key];
    final form = GlobalKey<FormState>();
    final bounds = data.firmware.range(key);
    final gamma =
        data.firmware.calibration && controlKey(key) == 'panel_gamma_tenths';
    final label = data.firmware.calibration
        ? panelControls[controlKey(key)] ?? prettyConfigText(key)
        : prettyConfigText(key);
    final decimal = gamma || (data.firmware.calibration && isFineKey(key));
    final factor = calibrationFactor(key);
    final hint = gamma
        ? (factor == 100
              ? '1.00 – 3.00 in steps of 0.01'
              : '1.0 – 3.0 in steps of 0.1')
        : '${(bounds?.$1 ?? 0) / factor} – 100.0 in steps of 0.1';
    var input = decimal
        ? calibrationValue(key, current).replaceAll('%', '')
        : '$current';
    final result = await showDialog<String>(
      context: context,
      builder: (dialog) {
        void submit() {
          if (form.currentState!.validate()) Navigator.pop(dialog, input);
        }

        return AlertDialog(
          title: Text(label),
          content: Form(
            key: form,
            child: TextFormField(
              autofocus: true,
              initialValue: input,
              keyboardType: decimal
                  ? const TextInputType.numberWithOptions(decimal: true)
                  : current is num
                  ? TextInputType.number
                  : TextInputType.text,
              decoration: InputDecoration(
                helperText: decimal
                    ? hint
                    : bounds == null
                    ? null
                    : '${bounds.$1} – ${bounds.$2}',
                errorMaxLines: 2,
              ),
              validator: (value) {
                if (decimal) {
                  final number = double.tryParse(value ?? '');
                  if (number == null ||
                      !number.isFinite ||
                      bounds == null ||
                      number < bounds.$1 / factor ||
                      number > bounds.$2 / factor ||
                      (number * factor - (number * factor).round()).abs() >
                          1e-8) {
                    return 'Enter $hint.';
                  }
                  return null;
                }
                return data.firmware.validate(key, value ?? '');
              },
              onChanged: (value) => input = value,
              onFieldSubmitted: (_) => submit(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialog),
              child: const Text('Cancel'),
            ),
            FilledButton(onPressed: submit, child: const Text('Set')),
          ],
        );
      },
    );
    if (!mounted || result == null) return;
    final value = decimal
        ? (double.parse(result) * factor).round()
        : current is num
        ? num.parse(result)
        : result;
    if (data.firmware.calibration &&
        panelControls.containsKey(controlKey(key))) {
      updateCalibration(data, {key: value});
    } else {
      setState(() => data.draft[key] = value);
    }
  }

  Widget field(ConfigFile data, String key) {
    final v = data.draft[key];
    final spec = data.firmware;
    final label = switch ((selected, key)) {
      ('config/dmxnode', 'panel_brightness') => 'Panel brightness (%)',
      ('config/dmxnode', 'failsafe_timeout_ms') => 'Signal loss timeout (ms)',
      ('config/dmxnode', 'panel_peak') => 'Panel peak (0–255)',
      ('config/display', 'sleep_timeout') => 'Sleep after (min, 0 = never)',
      ('config/network', 'use_static_ip') => 'Static IP (off uses DHCP)',
      _ => prettyConfigText(key),
    };
    final choices = spec.panel && key == 'failsafe'
        ? {
            'hold': 'Hold last frame',
            'off': 'Blackout',
            if (!data.draft.containsKey('panel_pattern'))
              'on': 'White at panel brightness',
          }
        : optionsFor(selected, key);
    final bounds = spec.range(key);
    void change(dynamic value) => setState(() => data.draft[key] = value);
    Widget editor;
    if (spec.readOnly(key) || v is Map || v is List || v == null) {
      editor = SelectableText(
        v is Map || v is List ? jsonEncode(v) : '$v',
        style: mono,
      );
    } else if (spec.toggle(key)) {
      editor = Switch(
        value: v == 1 || v == true || v == '1',
        onChanged: (on) => change(
          v is bool
              ? on
              : v is String
              ? (on ? '1' : '0')
              : (on ? 1 : 0),
        ),
      );
    } else if (choices != null) {
      editor = DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: '$v',
          isExpanded: true,
          alignment: Alignment.centerRight,
          items: [
            for (final item in {
              ...choices,
              if (!choices.containsKey('$v')) '$v': '$v',
            }.entries)
              DropdownMenuItem(
                value: item.key,
                alignment: Alignment.centerRight,
                child: Text(item.value, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (val) {
            if (val != null) change(v is num ? num.tryParse(val) ?? val : val);
          },
        ),
      );
    } else if (bounds != null &&
        (key.endsWith('intensity') ||
            key == 'panel_brightness' ||
            key == 'global_brightness') &&
        v is num) {
      final (min, max) = bounds;
      editor = Row(
        children: [
          Expanded(
            child: Slider(
              value: v.clamp(min, max).toDouble(),
              min: min.toDouble(),
              max: max.toDouble(),
              divisions: max - min,
              onChanged: (x) => change(x.round()),
            ),
          ),
          SizedBox(
            width: 32,
            child: InkWell(
              onTap: () => editValue(data, key),
              child: Text('$v', textAlign: TextAlign.end, style: mono),
            ),
          ),
        ],
      );
    } else {
      editor = TextButton(
        onPressed: () => editValue(data, key),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                v == '' ? 'Set value' : '$v',
                overflow: TextOverflow.ellipsis,
              ),
            ),
            const SizedBox(width: 10),
            const Icon(Icons.edit_outlined, size: 16),
          ],
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 42),
        child: Row(
          children: [
            Expanded(
              child: Text(
                label,
                style: TextStyle(
                  color: data.confirmed[key] != v ? accent : null,
                ),
              ),
            ),
            Expanded(
              child: Align(alignment: Alignment.centerRight, child: editor),
            ),
            if (data.confirmed[key] != v)
              IconButton(
                tooltip: 'Undo $label to ${data.confirmed[key]}',
                icon: const Icon(Icons.undo, size: 18, color: accent),
                onPressed: () => change(data.confirmed[key]),
              )
            else if (spec.readOnly(key) && selected != 'version')
              const Tooltip(
                message: 'Read only',
                child: Padding(
                  padding: EdgeInsets.only(left: 10),
                  child: Icon(Icons.lock_outline, size: 15, color: muted),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget layoutRows(ConfigFile data) {
    final spec = data.firmware;
    final previous = FirmwareSettings(data.file, data.confirmed);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text('Status display', style: caption),
        const SizedBox(height: 6),
        const Text(
          'Choose what each row shows. Selecting a label already in use swaps rows. Edit addresses in Network.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 12),
        Container(
          decoration: surface(),
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: Column(
            children: [
              for (var i = 1; i <= 6; i++)
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'Row $i',
                        style: TextStyle(
                          color: previous.labelAt(i) != spec.labelAt(i)
                              ? accent
                              : null,
                        ),
                      ),
                    ),
                    Expanded(
                      flex: 2,
                      child: DropdownButtonHideUnderline(
                        child: DropdownButton<String>(
                          key: ValueKey('display-row-$i'),
                          value: spec.labelAt(i),
                          isExpanded: true,
                          items: [
                            for (final k in ['', ...spec.labels])
                              DropdownMenuItem(
                                value: k,
                                child: Text(
                                  k == '' ? 'Blank' : prettyConfigText(k),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                          ],
                          onChanged: (k) {
                            if (k != null) {
                              setState(() => spec.assign(i, k, data.confirmed));
                            }
                          },
                        ),
                      ),
                    ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 22),
      ],
    );
  }

  String changeSummary(ConfigFile data) {
    final spec = data.firmware;
    final original = FirmwareSettings(data.file, data.confirmed);
    return [
      if (data.inheritedPreview) 'Unsaved panel calibration',
      if (spec.labels.isNotEmpty)
        for (var i = 1; i <= 6; i++)
          if (spec.labelAt(i) != original.labelAt(i))
            'Row $i → ${spec.labelAt(i).isEmpty ? "Blank" : prettyConfigText(spec.labelAt(i))}',
      for (final key in data.changed)
        if (!spec.labels.contains(key))
          if (spec.dualCalibration && key == 'panel_independent')
            spec.independent ? 'Adjust separately' : 'Both use panel 1'
          else if (spec.calibration &&
              panelControls.containsKey(controlKey(key)))
            '${spec.independent ? (secondControls.contains(key) ? "Panel 2 " : "Panel 1 ") : ""}${panelControls[controlKey(key)]} ${calibrationValue(key, data.draft[key])}'
          else
            prettyConfigText(key),
    ].join(', ');
  }

  Widget panelStatus(ConfigFile data, List<String> keys) {
    Widget metric(String key) {
      final value = data.draft[key];
      final (name, reading) = switch (key) {
        'panel_peak' => ('Peak', '$value / 255'),
        'panel_bottom_peak' => ('Bottom half peak', '$value / 255'),
        'panel_refresh_count' => ('Refresh count', '$value'),
        'panel_frame_count' => ('Frame count', '$value'),
        'panel_replaced' => ('Replaced frames', '$value'),
        'panel_partial' => ('Partial frames', '$value'),
        'panel_rx_errors' => ('Ethernet RX errors', '$value'),
        'panel_encode_max_us' => ('Max encode time', '$value µs'),
        'failsafe_timeout_ms' => (
          'Signal loss',
          value is num ? '${value / 1000} s' : '$value ms',
        ),
        _ => (
          data.draft.containsKey('panel_pattern') ? 'sACN state' : 'State',
          normaliseName('$value'),
        ),
      };
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    name,
                    style: const TextStyle(color: muted, fontSize: 13),
                  ),
                ),
                const Tooltip(
                  message: 'Read only',
                  child: Icon(Icons.lock_outline, size: 14, color: muted),
                ),
              ],
            ),
            const SizedBox(height: 5),
            Text(
              reading,
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w500),
            ),
          ],
        ),
      );
    }

    return LayoutBuilder(
      builder: (_, box) {
        final width = box.maxWidth < keys.length * 130
            ? box.maxWidth
            : (box.maxWidth - 10 * (keys.length - 1)) / keys.length;
        return ColoredBox(
          color: panel,
          child: Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              for (final k in keys) SizedBox(width: width, child: metric(k)),
            ],
          ),
        );
      },
    );
  }

  Widget settings(ConfigFile data) {
    final spec = data.firmware;
    final start = int.tryParse('${data.draft['start_universe']}');
    final activeStart =
        data.draft['active_start_universe'] ?? data.confirmed['start_universe'];
    final rangeChanged =
        spec.panelLayout &&
        (spec.count != spec.activeCount || activeStart != start);

    final pattern = selected == 'config/dmxnode'
        ? data.draft['panel_pattern']
        : _layoutPattern;
    final query = search?.toLowerCase().trim() ?? '';
    bool matches(String key) =>
        '$key ${prettyConfigText(key)} ${spec.calibration && panelControls.containsKey(controlKey(key)) ? 'colour calibration rgb' : fieldGroup(selected, key)}'
            .toLowerCase()
            .contains(query);
    final showPanels =
        spec.panelLayout &&
        'panel layout orientation rotation wiring first connected alignment seam grid ramps'
            .contains(query);
    final showLayout =
        spec.labels.isNotEmpty &&
        ('status display row'.contains(query) || spec.labels.any(matches));
    final colours = data.draft.keys
        .where(matches)
        .where(
          (key) =>
              !spec.readOnly(key) &&
              RegExp('colou?r').hasMatch(key) &&
              data.draft[key] is String &&
              RegExp(r'^[a-fA-F0-9]{6}$').hasMatch(data.draft[key]),
        )
        .toList();
    final controls = [
      if (spec.calibration)
        for (final key in spec.controls)
          if (data.draft.containsKey(key) &&
              (matches(key) ||
                  (spec.dualCalibration &&
                      (matches(secondKey(key)) ||
                          matches('panel_independent') ||
                          'adjust separately panel 1 panel 2 matching'.contains(
                            query,
                          )))))
            key,
    ];
    final rest = data.draft.keys
        .where(matches)
        .where(
          (key) =>
              !(spec.panelLayout &&
                  key != 'start_universe' &&
                  (spec.readOnly(key) ||
                      FirmwareSettings.layoutKeys.contains(key))) &&
              !(pattern is String && key == 'panel_pattern') &&
              !(spec.calibration && key == 'panel_preview') &&
              !(selected == 'config/dmxnode' &&
                  (key == 'panel_wiring' ||
                      (panelControls.containsKey(controlKey(key)) &&
                          !spec.controls.contains(key)) ||
                      key == 'panel_precision' ||
                      key == 'panel_independent' ||
                      secondControls.contains(key))) &&
              !colours.contains(key) &&
              !spec.labels.contains(key) &&
              !controls.contains(key),
        )
        .toList();
    final groups = groupFields(selected, rest);
    if (spec.calibration && groups.containsKey('Output & signal loss')) {
      final failsafe = groups.remove('Output & signal loss')!;
      (groups['Node & merging'] ??= []).insertAll(0, failsafe);
    }
    return Column(
      children: [
        if (pattern is String)
          PanelPattern(
            matching: spec.dualCalibration || _layoutMatching,
            pattern: pattern,
            align:
                selected == 'config/dmxnode' &&
                    sections.containsKey('config/e131') &&
                    data.draft.containsKey('panel_refresh_count')
                ? () => choose('config/e131')
                : null,
            busy: busy,
            uncertain: _patternUnconfirmed,
            failedHost: _patternRequestFailed ? widget.ipaddress : null,
            select: (name) => selectPattern(data, name),
          ),
        Expanded(
          child: AbsorbPointer(
            absorbing: busy,
            child: ListView(
              key: ValueKey((selected, query)),
              padding: const EdgeInsets.only(top: 16, bottom: 24),
              children: [
                if (!(pattern is String && 'test pattern'.contains(query)) &&
                    !showPanels &&
                    !showLayout &&
                    colours.isEmpty &&
                    rest.isEmpty &&
                    controls.isEmpty)
                  Text(
                    query.isEmpty
                        ? 'No settings reported.'
                        : 'No matching settings in this section.',
                    style: const TextStyle(color: muted),
                  ),
                if (showPanels)
                  PanelLayout(
                    data: data,
                    pattern: pattern,
                    change: (v) => setState(() => data.draft.addAll(v)),
                    test: (name) => selectPattern(data, name),
                  ),
                if (showLayout) layoutRows(data),
                if (controls.isNotEmpty) ...[
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          spec.livePanel
                              ? 'Live calibration'
                              : 'Colour calibration',
                          style: caption,
                        ),
                      ),
                      if (spec.livePanel && _previewFailed)
                        TextButton(
                          onPressed: saving
                              ? null
                              : () => schedulePreview(data),
                          child: const Text('Retry preview'),
                        ),
                      if (spec.livePanel)
                        TextButton.icon(
                          icon: const Icon(Icons.restore, size: 16),
                          onPressed: saving || !data.calibrationDirty
                              ? null
                              : () => revertCalibration(data),
                          label: const Text('Revert'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 7),
                  if (spec.dualCalibration &&
                      data.draft['panel_precision'] is int)
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 12,
                      children: [
                        TextButton.icon(
                          key: const ValueKey('precision-mode'),
                          icon: Icon(
                            data.draft['panel_precision'] == 1
                                ? Icons.check_box
                                : Icons.check_box_outline_blank,
                            size: 18,
                          ),
                          label: const Text('Half-duty PWM'),
                          onPressed:
                              busy ||
                                  (data.draft['panel_precision'] == 0 &&
                                      !supportsHalfDuty(data.draft))
                              ? null
                              : () => selectPattern(
                                  data,
                                  null,
                                  fine: data.draft['panel_precision'] == 0,
                                ),
                        ),
                        Text(
                          supportsHalfDuty(data.draft)
                              ? 'Experimental · Resets on reboot'
                              : 'Requires brightness × gain at or below 50% on both panels.',
                          style: caption,
                        ),
                      ],
                    ),
                  PanelCorrections(
                    key: ObjectKey(data),
                    uncertain: _patternUnconfirmed || _previewFailed,
                    test: (name) => selectPattern(data, name),
                    data: data,
                    keys: controls,
                    change: (values) => updateCalibration(data, values),
                    edit: (key) => editValue(data, key),
                  ),
                  const SizedBox(height: 16),
                ],
                if (spec.panel && !spec.calibration && query.isEmpty)
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'Failsafe takes effect on signal loss or when the stream ends.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                if (query.isEmpty &&
                    selected == 'config/network' &&
                    [false, 0, '0'].contains(data.draft['use_static_ip']))
                  const Padding(
                    padding: EdgeInsets.only(bottom: 16),
                    child: Text(
                      'DHCP supplies the current address, mask and gateway. Enable static IP to use manual values.',
                      style: TextStyle(color: muted),
                    ),
                  ),
                if (rangeChanged && (query.isEmpty || !spec.validRange))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Running sACN universes $activeStart–${activeStart + spec.activeCount - 1}',
                      style: const TextStyle(color: muted),
                    ),
                  ),
                if (!spec.validRange)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Choose a starting universe from 1 to ${64000 - spec.count} before saving.',
                      style: const TextStyle(color: accent),
                    ),
                  )
                else if (query.isEmpty &&
                    selected == 'config/e131' &&
                    start != null &&
                    spec.count > 0)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      '${rangeChanged ? 'Configured sACN' : 'sACN'} universes $start–${start + spec.count - 1}  ·  ${spec.count} consecutive universes',
                      style: const TextStyle(color: accent),
                    ),
                  ),
                if (colours.isNotEmpty) ...[
                  Wrap(
                    spacing: 16,
                    runSpacing: 5,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      const Text('Colours', style: caption),
                      if (colours.any((k) => spec.mode(k) == ApplyMode.preview))
                        const Text(
                          'Live preview · Save to keep changes',
                          style: TextStyle(color: muted, fontSize: 12),
                        )
                      else if (spec.mode(colours.first) == ApplyMode.reboot)
                        const Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.restart_alt, size: 16, color: muted),
                            Text(
                              ' Save and reboot to apply',
                              style: TextStyle(color: muted, fontSize: 12),
                            ),
                          ],
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  LayoutBuilder(
                    builder: (_, constraints) {
                      final columns = (constraints.maxWidth / 218)
                          .floor()
                          .clamp(1, 3);
                      return Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          for (final k in colours)
                            SizedBox(
                              width:
                                  (constraints.maxWidth - 10 * (columns - 1)) /
                                  columns,
                              child: swatch(data, k),
                            ),
                        ],
                      );
                    },
                  ),
                  const SizedBox(height: 26),
                ],
                for (final group in groups.entries) ...[
                  Text(
                    spec.calibration && group.key == "Node & merging"
                        ? "Node & signal loss"
                        : group.key,
                    style: caption,
                  ),
                  const SizedBox(height: 7),
                  if (group.key == 'Panel status' &&
                      group.value.every(spec.readOnly))
                    panelStatus(data, group.value)
                  else
                    ColoredBox(
                      color: panel,
                      child: Column(
                        children: [
                          for (final k in group.value) ...[
                            if (k != group.value.first)
                              const Divider(
                                height: 1,
                                indent: 12,
                                endIndent: 12,
                                color: edge,
                              ),
                            field(data, k),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 20),
                ],
              ],
            ),
          ),
        ),
        if (data.dirty || saving)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        saving
                            ? 'Sending…'
                            : data.inheritedPreview
                            ? impact(data)
                            : '${data.changed.length} unsaved · ${impact(data)}',
                        style: const TextStyle(color: accent),
                      ),
                      if (!saving)
                        Text(
                          changeSummary(data),
                          style: const TextStyle(color: muted, fontSize: 12),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      if (spec.network)
                        const Text(
                          'Changing network settings may disconnect this node.',
                          style: TextStyle(color: Colors.amber),
                        ),
                    ],
                  ),
                ),
                TextButton(
                  onPressed: busy ? null : () => discard(data),
                  child: const Text('Discard'),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  onPressed: busy || !spec.validRange
                      ? null
                      : () => write(data),
                  child: const Text('Save'),
                ),
              ],
            ),
          ),
      ],
    );
  }

  SectionMenu menu(ValueChanged<String> onChoose) => SectionMenu(
    sections: sections,
    selected: selected,
    choose: busy ? null : onChoose,
    pending: api.pendingReboot,
    dirty: current?.dirty ?? false,
  );

  Future<void> browse() async {
    final path = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18),
          child: menu((key) => Navigator.pop(sheet, key)),
        ),
      ),
    );
    if (mounted && path != null) choose(path);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (_, constraints) {
      final compact = constraints.maxWidth < 680;
      if (compact || sections.isEmpty) return editorPane(compact);
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: 184, child: menu(choose)),
          const VerticalDivider(width: 36, color: edge),
          Expanded(child: editorPane(false)),
        ],
      );
    },
  );

  Widget editorPane(bool compact) => Column(
    children: [
      if (sections.isNotEmpty)
        Row(
          children: [
            if (compact)
              IconButton(
                tooltip: 'Browse sections',
                onPressed: busy ? null : browse,
                icon: const Icon(Icons.menu_open, color: accent),
              ),
            Expanded(
              child: search != null
                  ? TextField(
                      autofocus: true,
                      decoration: const InputDecoration(
                        hintText: 'Filter this section',
                        border: InputBorder.none,
                      ),
                      onChanged: (value) => setState(() => search = value),
                    )
                  : InkWell(
                      onTap: compact && !busy ? browse : null,
                      child: Text(
                        sections[selected]!,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
            ),
            IconButton(
              tooltip: search == null ? 'Filter settings' : 'Clear filter',
              icon: Icon(
                search == null ? Icons.search : Icons.close,
                size: 20,
                color: muted,
              ),
              onPressed: () =>
                  setState(() => search = search == null ? '' : null),
            ),
            IconButton(
              onPressed: busy ? null : () => load(selected),
              tooltip: 'Reload section',
              icon: const Icon(Icons.refresh_outlined, size: 19, color: muted),
            ),
          ],
        ),
      const Divider(height: 1, color: edge),
      if (api.pendingReboot.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Row(
            children: [
              const Icon(Icons.restart_alt, size: 18, color: Colors.amber),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Reboot from the device menu to apply ${api.pendingReboot.join(', ')}.',
                  style: const TextStyle(color: Colors.amber),
                ),
              ),
            ],
          ),
        ),
      Expanded(
        child: error != null
            ? Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(error!),
                    TextButton(
                      onPressed: () => load(),
                      child: const Text('Retry'),
                    ),
                  ],
                ),
              )
            : current == null
            ? const Center(child: CircularProgressIndicator())
            : settings(current!),
      ),
    ],
  );
}
