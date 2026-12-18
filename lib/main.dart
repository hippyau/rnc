/*
 * Filename: /home/hip/StudioProjects/myapp/lib/main.dart
 * Path: /home/hip/StudioProjects/myapp/lib
 * Created Date: Saturday, August 28th 2021, 5:24:31 pm
 * Author: hippy (dmxout->gmail.com)
 * (c) 2021 - WTFPL 
 */

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:prompt_dialog/prompt_dialog.dart';

import 'confignodescreen.dart';
import 'connector.dart';
import 'controlnodescreen.dart';
import 'searchingscreen.dart';
import 'nodes.dart';
import 'discovery.dart';
import 'style.dart';

/* app */
void main() {
  runApp(MyApp());
}

class MyApp extends StatelessWidget {
  const MyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Node Configuration Tool',
      // prompt_dialog, flutter_colorpicker and numberpicker still use SDK Material.
      // Remove this bridge once all three use material_ui.
      // ignore: deprecated_member_use
      builder: (context, child) => MaterialUiCompatibilityBridge(child: child!),
      theme: appTheme(),
      home: RCMConfigApp(),
    );
  }
}

class RCMConfigApp extends StatefulWidget {
  const RCMConfigApp({super.key});

  @override
  State<RCMConfigApp> createState() {
    return _RCMConfigAppState();
  }
}

// first page
class _RCMConfigAppState extends State<RCMConfigApp> {
  bool busy = true;
  String? selected;
  var config = GlobalKey<ConfigScreenState>();
  Future<bool> canLeave() async =>
      await config.currentState?.canLeave() ?? true;

  void select(String? ip) {
    selected = ip;
    config = GlobalKey<ConfigScreenState>();
  }

  Future<void> switchNode(String ip) async {
    if (ip != selected && await canLeave() && mounted) {
      setState(() => select(ip));
    }
  }

  @override
  void initState() {
    super.initState();
    scan();
  }

  Future<void> scan() async {
    if (!busy) {
      if (!await canLeave() || !mounted) return;
      setState(() => busy = true);
    }
    try {
      await nodes.findDevices();
      select(
        nodes.foundDevices.containsKey(selected)
            ? selected
            : nodes.foundDevices.keys.firstOrNull,
      );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> addByIp() async {
    final input = await prompt(
      context,
      title: const Text('Add node by IPv4 address'),
      hintText: '192.168.1.100',
      textOK: const Text('Connect'),
    );
    if (!mounted || input == null) return;
    final ip = InternetAddress.tryParse(input.trim());
    if (ip == null || ip.type != InternetAddressType.IPv4) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a valid IPv4 address.')),
      );
      return;
    }
    if (!await canLeave() || !mounted) return;
    setState(() => busy = true);
    try {
      await nodes.addByIp(ip.address);
      select(ip.address);
    } catch (e) {
      var message = 'No HTTP or RemoteConfig response from ${ip.address}. $e';
      if (ip.isLinkLocal && !await hasLinkLocalIPv4()) {
        message =
            'No local 169.254.x.x address. Enable IPv4 link-local '
            'addressing on the adapter connected to ${ip.address} and retry.';
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(message),
            duration: const Duration(seconds: 8),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  void message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  Future<void> reboot(String ip) async {
    if (!await canLeave() || !mounted) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('Reboot ${nodes[ip].name}?'),
        content: Text('Output from $ip will stop while the node restarts.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Reboot'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      final api = nodes.apiFor(ip);
      await api.action('reboot', true);
      api.pendingReboot.clear();
      if (!mounted) return;
      setState(() {});
      message('Reboot requested. Scan again when the node restarts.');
    } catch (_) {
      message('No confirmation from $ip. The node may be restarting.');
    }
  }

  bool identifying = false;
  Future<void> identify(String ip) async {
    setState(() => identifying = true);
    try {
      await nodes.apiFor(ip).action('identify', true);
      if (mounted) {
        await showDialog<void>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text('Identifying ${nodes[ip].name}'),
            content: const Text('Look for the flashing LED on the node.'),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Stop identifying'),
              ),
            ],
          ),
        );
      }
    } catch (_) {
      message('Could not confirm identification on $ip.');
    } finally {
      try {
        await nodes.apiFor(ip).action('identify', false);
      } catch (_) {
        message('Could not confirm that the LED has stopped flashing.');
      }
      if (mounted) setState(() => identifying = false);
    }
  }

  Widget rail(bool compact) => Container(
    decoration: BoxDecoration(
      color: sidebar,
      border: compact
          ? const Border(bottom: BorderSide(color: edge))
          : const Border(right: BorderSide(color: edge)),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const SizedBox(width: 8),
            Text(
              'Nodes (${nodes.foundDevices.length})',
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Add by IP',
              onPressed: busy ? null : addByIp,
              icon: const Icon(Icons.add),
            ),
            IconButton(
              tooltip: 'Scan again',
              onPressed: busy ? null : scan,
              icon: const Icon(Icons.refresh),
            ),
          ],
        ),
        if (!compact) ...[
          const SizedBox(height: 8),
          Expanded(
            child: ListView(
              children: [
                for (final entry in nodes.foundDevices.entries)
                  Container(
                    margin: const EdgeInsets.only(bottom: 2),
                    decoration: BoxDecoration(
                      border: Border(
                        left: BorderSide(
                          width: 3,
                          color: selected == entry.key
                              ? accent
                              : Colors.transparent,
                        ),
                      ),
                    ),
                    child: Material(
                      color: selected == entry.key
                          ? selection
                          : Colors.transparent,
                      child: ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 10,
                        ),
                        horizontalTitleGap: 10,
                        minLeadingWidth: 20,
                        enabled: !busy,
                        leading: ConnectorPhoto(entry.value),
                        trailing: entry.value.udpOnly
                            ? const Icon(Icons.sensors, size: 16, color: muted)
                            : null,
                        title: Text(
                          entry.value.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          entry.key == entry.value.name
                              ? entry.value.type
                              : entry.key,
                          style: mono.copyWith(fontSize: 12),
                        ),
                        onTap: () => switchNode(entry.key),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ] else if (nodes.foundDevices.length > 1)
          DropdownButton<String>(
            value: selected,
            isExpanded: true,
            items: [
              for (final entry in nodes.foundDevices.entries)
                DropdownMenuItem(
                  value: entry.key,
                  child: Text('${entry.value.name}  ·  ${entry.key}'),
                ),
            ],
            onChanged: busy ? null : (ip) => switchNode(ip!),
          ),
      ],
    ),
  );

  Widget workspace(String ip, bool compact) {
    final node = nodes[ip];
    final controls = Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (node.type.toUpperCase().contains('LTC'))
          OutlinedButton.icon(
            icon: const Icon(Icons.play_arrow, size: 19),
            label: const Text('Control'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => ControlScreen(ipaddress: ip)),
            ),
          ),
        const SizedBox(width: 6),
        if (!node.udpOnly)
          PopupMenuButton<String>(
            tooltip: 'Device actions',
            icon: const Icon(Icons.more_horiz),
            onSelected: (value) =>
                value == 'identify' ? identify(ip) : reboot(ip),
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'identify',
                enabled: !identifying,
                child: const Text('Identify'),
              ),
              const PopupMenuItem(value: 'reboot', child: Text('Reboot')),
            ],
          ),
      ],
    );
    return Padding(
      padding: EdgeInsets.fromLTRB(
        compact ? 12 : 18,
        compact ? 8 : 12,
        compact ? 12 : 18,
        0,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (compact && MediaQuery.sizeOf(context).width >= 420) ...[
                ConnectorPhoto(node, size: 38),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      node.name,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 21,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(node.type, style: const TextStyle(color: muted)),
                        if (node.output.isNotEmpty)
                          Text(
                            node.output,
                            style: const TextStyle(color: muted),
                          ),
                        if (compact && node.name != ip) Text(ip, style: mono),
                      ],
                    ),
                  ],
                ),
              ),
              controls,
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          Expanded(
            child: node.udpOnly
                ? Center(
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.router_outlined,
                            color: accent,
                            size: 42,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'UDP discovery only',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            '$ip answered RemoteConfig. HTTP configuration is unavailable.',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: muted),
                          ),
                          const SizedBox(height: 16),
                          OutlinedButton.icon(
                            onPressed: scan,
                            icon: const Icon(Icons.refresh),
                            label: const Text('Scan again'),
                          ),
                        ],
                      ),
                    ),
                  )
                : ConfigScreen(
                    key: config,
                    ipaddress: ip,
                    rgbPanel: node.outputType.toLowerCase().contains(
                      "rgb panel",
                    ),
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 860;
    return Scaffold(
      body: SafeArea(
        child: Flex(
          direction: compact ? Axis.vertical : Axis.horizontal,
          children: [
            SizedBox(width: compact ? null : 238, child: rail(compact)),
            Expanded(
              child: busy
                  ? const SearchingScreen()
                  : selected == null
                  ? Center(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.router_outlined,
                            size: 44,
                            color: accent,
                          ),
                          const SizedBox(height: 16),
                          const Text(
                            'No nodes found',
                            style: TextStyle(
                              fontSize: 22,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 12),
                          const Text(
                            'Check your network or connect by IP address.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: muted),
                          ),
                          const SizedBox(height: 16),
                          FilledButton(
                            onPressed: addByIp,
                            child: const Text('Add by IP'),
                          ),
                        ],
                      ),
                    )
                  : workspace(selected!, compact),
            ),
          ],
        ),
      ),
    );
  }
}
