part of 'become_pro_screen.dart';

String _reviewTitle(AuthUser user) {
  if (user.isVerifiedMaster) return 'Başvurun onaylandı';
  if (user.kycRejected) return 'Belgeyi yenile';
  if (user.kycPending) return 'İnceleme sürüyor';
  return 'Başvuru durumu';
}

extension _Review on _ApplicationState {
  String reviewLabel(AuthUser u) => u.kycRejected
      ? 'Belgeyi düzelt'
      : u.kycPending && !demo
          ? 'Durumu yenile'
          : 'Profile dön';

  VoidCallback reviewAction(AuthUser u) {
    if (u.kycRejected) return fix;
    if (u.kycPending && !demo) {
      return () => run(() async {
            await ref.read(authControllerProvider.notifier).reloadProReview();
            if (active &&
                ref.read(authControllerProvider).user?.kycPending == true &&
                mounted) {
              ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('Başvurun hâlâ incelemede.')));
            }
          });
    }
    return back;
  }

  List<Widget> review(AuthUser u) {
    final denied = u.kycRejected;
    final approved = u.isVerifiedMaster;
    final note = u.kycRejectionReason?.trim();
    return [
      const SizedBox(height: 36),
      CircleAvatar(
          backgroundColor: denied
              ? const Color(0xffffe8e3)
              : approved
                  ? const Color(0xffe3f5eb)
                  : const Color(0xffffeec6),
          radius: 48,
          child: Icon(
              denied
                  ? Icons.info_outline
                  : approved
                      ? Icons.check
                      : Icons.access_time,
              size: 44,
              color: denied
                  ? const Color(0xffb42919)
                  : approved
                      ? _green
                      : const Color(0xff945100))),
      const SizedBox(height: 24),
      Semantics(
          liveRegion: true,
          child: Text(
              denied
                  ? (note == null || note.isEmpty
                      ? 'Belgelerini düzeltip yeniden başvur.'
                      : note)
                  : approved
                      ? 'Usta doğrulaman tamamlandı.'
                      : u.kycPending
                          ? (demo
                              ? 'Örnek başvuru beklemede.'
                              : 'Başvurun yetkili ekibe ulaştı.')
                          : 'Durum doğrulanamadı.',
              style: const TextStyle(
                  color: _muted, fontSize: 17, fontWeight: FontWeight.w600))),
      const SizedBox(height: 16),
      if (denied) ...[
        _tile(Icons.description_outlined, 'Başvuru belgeleri',
            value: 'Yeniden yükleme gerekiyor'),
        _tile(Icons.chat_bubble_outline, 'KVKK ve iletişim bilgileri',
            tap: () => context.push('/legal/kvkk')),
        const Text(
            'Yeni başvuru için kimliğini doğrula ve güncel belgelerini ekle.'),
      ] else if (!approved && u.kycPending) ...[
        Material(
            color: Colors.white,
            shape: RoundedRectangleBorder(
                side: const BorderSide(color: _line),
                borderRadius: BorderRadius.circular(16)),
            child: const Column(children: [
              ListTile(
                  minVerticalPadding: 20,
                  leading: Icon(Icons.check_circle, color: _green),
                  title: Text('Kimlik alındı')),
              Divider(height: 1, indent: 14, endIndent: 14, color: _line),
              ListTile(
                  minVerticalPadding: 20,
                  leading: Icon(Icons.check_circle, color: _green),
                  title: Text('Belgeler alındı')),
              Divider(height: 1, indent: 14, endIndent: 14, color: _line),
              ListTile(
                  minVerticalPadding: 20,
                  leading: Icon(Icons.access_time, color: _muted),
                  title: Text('İnceleme bekleniyor')),
            ])),
        const SizedBox(height: 16),
        const Text('Onaylanana kadar teklif veremezsin.'),
        if (!demo)
          TextButton(onPressed: back, child: const Text('Profile dön')),
      ],
    ];
  }
}
