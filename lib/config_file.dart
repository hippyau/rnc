import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import 'firmware_settings.dart';

typedef Settings = Map<String, dynamic>;

class ConfigApi {
  ConfigApi(this.endpoint, {this.modern = false});
  final Uri Function(String) endpoint;

  // The discovery format is a hint. The directory is authoritative, and
  // a few intermediate releases still use numeric action flags.
  bool modern;
  bool? _booleanActions;
  final pendingReboot = <String>{};

  Future<Settings> _get(String path) async {
    final uri = endpoint('/json/$path');
    // Some single-connection nodes need a moment between requests.
    for (var attempt = 0; ; attempt++) {
      try {
        final response = await http
            .get(uri, headers: {'Accept': 'application/json'})
            .timeout(const Duration(seconds: 4));
        if (response.statusCode != 200) {
          throw HttpException('HTTP ${response.statusCode}', uri: uri);
        }
        final data = jsonDecode(utf8.decode(response.bodyBytes));
        if (data is! Settings) {
          throw const FormatException('Expected a JSON object');
        }
        return data;
      } on http.ClientException {
        if (attempt > 0) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 300));
      }
    }
  }

  Future<Settings> _directory(bool useModern) async {
    final data = await _get(useModern ? 'config/directory' : 'directory');
    final files = data['files'];
    if (files is! Settings) throw const FormatException('Missing files');
    final sections = <String, String>{};
    for (final entry in files.entries) {
      if (entry.value is! String) continue;
      if (entry.key == 'config/directory' ||
          (!_section.hasMatch(entry.key) && !_legacy.hasMatch(entry.key))) {
        continue;
      }
      sections[entry.key] = entry.value;
    }
    if (sections.isEmpty && files.isNotEmpty) {
      throw const FormatException('No valid configuration sections');
    }
    modern = useModern;
    return sections;
  }

  static final _section = RegExp(
    r'^config/[a-zA-Z0-9_-]+(?:/[a-zA-Z0-9_-]+)*$',
  );
  static final _legacy = RegExp(r'^[a-zA-Z0-9_.-]+\.txt$');

  Future<Settings> read(String file) async {
    if (file == 'directory') {
      try {
        return await _directory(modern);
      } on HttpException {
        return _directory(!modern);
      } on FormatException {
        return _directory(!modern);
      }
    }
    final data = await _get(file);
    if (file == 'version' || _section.hasMatch(file)) return data;
    final values = data[file];
    if (values is! Settings) throw FormatException('Missing $file');
    return values;
  }

  Future<void> _post(
    String path,
    Settings values, {
    required bool allowEmpty,
  }) async {
    final response = await http
        .post(
          endpoint(path),
          headers: {'Content-Type': 'application/json'},
          body: utf8.encode(jsonEncode(values)),
        )
        .timeout(const Duration(seconds: 4));
    final body = response.body.trim();
    if (response.statusCode != 200 ||
        !(allowEmpty && body.isEmpty ||
            body == 'OK' ||
            body.contains('<h1>OK</h1>') ||
            body == '"OK"')) {
      throw HttpException('Write not confirmed (HTTP ${response.statusCode})');
    }
  }

  Future<void> write(String file, Settings values) {
    if (_section.hasMatch(file) && file != 'config/directory') {
      return _post('/json/$file', values, allowEmpty: true);
    }
    if (_legacy.hasMatch(file)) {
      return _post('/json', {file: values}, allowEmpty: false);
    }
    throw ArgumentError('Unsupported configuration path: $file');
  }

  Future<void> setPanelPrecision(bool enabled) => _post(
    '/json/action/pattern',
    {'panel_precision': enabled ? 1 : 0},
    allowEmpty: true,
  );

  Future<void> setPanelPattern(String pattern) {
    if (!panelPatterns.containsKey(pattern) &&
        !matchingPatterns.containsKey(pattern)) {
      throw ArgumentError.value(pattern, 'pattern');
    }
    return _post('/json/action/pattern', {
      'panel_pattern': pattern,
    }, allowEmpty: true);
  }

  Future<void> previewPanel(Settings calibration) {
    if (!calibration.keys.every(calibrationKeys.contains)) {
      throw ArgumentError('Only panel calibration can be previewed');
    }
    return _post('/json/action/panel', calibration, allowEmpty: true);
  }

  Future<void> previewColour(String key, String hex) async {
    final channel = ltcColourChannels[key];
    if (channel == null) throw ArgumentError.value(key, 'key');
    if (!RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(hex)) {
      throw ArgumentError.value(hex, 'hex');
    }
    final target = InternetAddress(endpoint('/').host);
    final bytes = ascii.encode('7seg!rgb#$channel${hex.toUpperCase()}');
    final socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
    try {
      if (socket.send(bytes, target, 0x2812) != bytes.length) {
        throw const SocketException('Could not send display colour');
      }
    } finally {
      socket.close();
    }
  }

  Future<bool> _usesBooleans() async {
    try {
      final status = await _get('status/identify');
      return status['identify'] is! num;
    } on HttpException {
      // Builds without the optional status API use the current action format.
      return true;
    }
  }

  Future<void> action(String key, bool on) async {
    final boolean = modern && (_booleanActions ??= await _usesBooleans());
    await _post('/json/action', {
      key: boolean ? on : (on ? 1 : 0),
    }, allowEmpty: modern);
  }
}

class ConfigFile {
  ConfigFile(this.file, Settings values, this.write)
    : confirmed = Map.of(values),
      draft = Map.of(values);

  final String file;
  final Future<void> Function(String, Settings) write;
  final Settings confirmed;
  final Settings draft;

  late final firmware = FirmwareSettings(file, draft);
  Iterable<String> get changed => draft.keys.where(
    (key) =>
        draft[key] != confirmed[key] &&
        !(secondControls.contains(key) &&
            firmware.dualCalibration &&
            !firmware.independent),
  );

  Settings get copyFirstPanel => {
    for (final key in firmware.controls) secondKey(key): draft[key],
  };

  void updateCalibration(Settings values) {
    // Seed a new profile from the current draft. Keep a separately edited
    // profile available if the user toggles linking before saving.
    if (values['panel_independent'] == 1 &&
        confirmed['panel_independent'] == 0 &&
        firmware.controls
            .map(secondKey)
            .every((key) => draft[key] == confirmed[key])) {
      draft.addAll(copyFirstPanel);
    }
    draft.addAll(values);
  }

  // The firmware returns active values, so an inherited preview has no
  // known saved baseline until the device acknowledges Save or Revert.
  bool get inheritedPreview =>
      firmware.livePanel && confirmed['panel_preview'] == true;
  bool get calibrationDirty =>
      inheritedPreview || changed.any(calibrationKeys.contains);
  bool get dirty => inheritedPreview || changed.isNotEmpty;

  void acceptCalibration(Settings actual) {
    if (actual['panel_preview'] != false ||
        (firmware.dualCalibration &&
            !FirmwareSettings(file, actual).dualCalibration) ||
        !firmware.calibrationValues.keys.every((k) => actual[k] is int)) {
      throw const FormatException('Panel calibration unconfirmed');
    }
    for (final key in draft.keys.toList()) {
      if (actual.containsKey(key) &&
          (calibrationKeys.contains(key) || firmware.readOnly(key))) {
        confirmed[key] = draft[key] = actual[key];
      }
    }
  }

  void discard() => draft.addAll(confirmed);

  Future<void> save({Future<Settings> Function(String)? verify}) async {
    if (!firmware.validRange) {
      throw const FormatException('Invalid panel universe range');
    }
    final snapshot = Map<String, dynamic>.of(draft);
    // Every live preview is relative to flash, including previews opened
    // by a different controller. Persist the complete active calibration.
    final payload = firmware.payload();
    if (firmware.calibration) {
      payload.removeWhere(
        (key, _) =>
            draft[key] == confirmed[key] &&
            !(firmware.livePanel &&
                calibrationDirty &&
                calibrationKeys.contains(key)),
      );
    }
    await write(file, payload);
    if (verify == null) {
      confirmed.addAll(snapshot);
      return;
    }

    // A successful POST can still mean the firmware ignored a value.
    final actual = await verify(file);
    if (firmware.panelLayout &&
        payload.keys.any((key) => actual[key] != payload[key])) {
      throw const FormatException('Panel layout not confirmed');
    }
    if (firmware.livePanel &&
        (actual['panel_preview'] != false ||
            (firmware.dualCalibration &&
                !FirmwareSettings(file, actual).dualCalibration) ||
            firmware.calibrationValues.keys.any(
              (key) => actual[key] != snapshot[key],
            ))) {
      throw const FormatException('Panel save unconfirmed');
    }
    final edits = changed.toSet();
    for (final key in snapshot.keys) {
      if (!actual.containsKey(key)) continue;
      confirmed[key] = actual[key];
      if (!edits.contains(key) ||
          actual[key] == snapshot[key] ||
          (firmware.labels.contains(key) &&
              const ['', 0, '0'].contains(actual[key]) &&
              const ['', 0, '0'].contains(snapshot[key]))) {
        draft[key] = actual[key];
      }
    }
  }
}
