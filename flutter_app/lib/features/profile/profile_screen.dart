import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../../core/network/api_client.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: const Text('Profil'),
          backgroundColor: UstanomiTokens.bgPrimary),
      body: ListView(
        children: <Widget>[
          const SizedBox(height: 24),
          const Center(
            child: CircleAvatar(
              radius: 40,
              backgroundColor: UstanomiTokens.bgElevated,
              child:
                  Icon(Icons.person, size: 40, color: UstanomiTokens.textMuted),
            ),
          ),
          const SizedBox(height: 12),
          const Center(
              child: Text('Misafir',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w700))),
          const SizedBox(height: 24),
          ListTile(
            leading: const Icon(Icons.cloud_outlined),
            title: const Text('Sunucu'),
            subtitle: Text(
                kApiBase.isEmpty ? 'Demo modu (çevrimdışı içerik)' : kApiBase),
          ),
        ],
      ),
    );
  }
}
