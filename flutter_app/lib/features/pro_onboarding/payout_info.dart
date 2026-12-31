import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../legal/document_library.dart';

Future<void> showPayoutInfo(BuildContext context) async {
  final route = await showModalBottomSheet<String>(
    context: context,
    useSafeArea: true,
    backgroundColor:
        Theme.of(context).brightness == Brightness.dark ? null : Colors.white,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
          child:
              Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Semantics(
                header: true,
                child: const Text('Ödeme hesabı',
                    style:
                        TextStyle(fontSize: 22, fontWeight: FontWeight.w800))),
            const SizedBox(height: 14),
            const Text(
                'Hizmet payını doğru hesaba aktarabilmek için gerekli bilgiler istenir.'),
            const SizedBox(height: 20),
            const ListTile(
                leading: Icon(Icons.lock_outline),
                title: Text('Kimler erişebilir?'),
                subtitle: Text(
                    'Ödeme işlemi için yetkilendirilen kişiler. Bilgilerin açık profilinde yer almaz.')),
            const Divider(),
            ListTile(
                leading: const Icon(Icons.description_outlined),
                title: const Text('Veri işleme bilgisi'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(sheet, 'kvkk')),
            const Divider(),
            ListTile(
                leading: const Icon(Icons.chat_bubble_outline),
                title: const Text('Destek al'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.pop(sheet, 'support')),
            const SizedBox(height: 34),
            FilledButton(
                style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xfffaa925),
                    foregroundColor: const Color(0xff211b15),
                    minimumSize: const Size(0, 50)),
                onPressed: () => Navigator.pop(sheet),
                child: const Text('Anladım')),
          ]),
        )),
  );
  if (!context.mounted) return;
  if (route == 'kvkk') context.push('/legal/kvkk');
  if (route == 'support') showDocumentSupport(context);
}
