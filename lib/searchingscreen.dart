import 'dart:io';

import 'package:material_ui/material_ui.dart';

class SearchingScreen extends StatefulWidget {
  const SearchingScreen({super.key});

  @override
  State<SearchingScreen> createState() => _SearchingScreenState();
}

class _SearchingScreenState extends State<SearchingScreen> {
  final interfaces = NetworkInterface.list(
    type: InternetAddressType.IPv4,
    includeLinkLocal: true,
  );

  @override
  Widget build(BuildContext context) {
    return Center(
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 20),
            const Text('Searching for nodes…'),
            const SizedBox(height: 12),
            FutureBuilder<List<NetworkInterface>>(
              future: interfaces,
              builder: (context, snapshot) => Text(
                [
                  for (final network in snapshot.data ?? <NetworkInterface>[])
                    for (final address in network.addresses)
                      '${network.name}   ${address.address}',
                ].join('\n'),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
