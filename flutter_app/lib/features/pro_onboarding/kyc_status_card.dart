import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/theme.dart';
import '../auth/auth_repository.dart';
import 'pro_application.dart';

/// Profile card for customers: invitation to apply (`/become-pro`).
class BecomeProCard extends StatelessWidget {
  const BecomeProCard({super.key, required this.onApply});
  final VoidCallback onApply;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        child: Material(
          color: context.colors.bgElevated,
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            onTap: onApply,
            borderRadius: BorderRadius.circular(16),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(children: <Widget>[
                Icon(Icons.handyman_outlined,
                    color: context.colors.amberText, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Text('Hizmet vermek istiyorum',
                            style: TextStyle(
                                fontWeight: FontWeight.w700, fontSize: 15)),
                        const SizedBox(height: 2),
                        Text(
                            'Kimliğini doğrula, taleplere teklif ver. Ödemen iş onaylanana kadar PayTR\'de bekler.',
                            style: TextStyle(
                                color: context.colors.textMuted, fontSize: 12)),
                      ]),
                ),
                Icon(Icons.chevron_right, color: context.colors.textMuted),
              ]),
            ),
          ),
        ),
      );
}

/// Profile card for pros: Bekliyor / Onaylı / Reddedildi (+ reason and a
/// re-apply button after a rejection).
class KycStatusCard extends StatelessWidget {
  const KycStatusCard({super.key, required this.user, this.onReapply});
  final AuthUser user;
  final VoidCallback? onReapply;

  @override
  Widget build(BuildContext context) {
    final String status =
        user.isVerifiedMaster ? KycStatus.approved : user.kycStatus;
    final (IconData icon, Color color, String detail) = switch (status) {
      KycStatus.approved => (
          Icons.verified,
          context.colors.accentSecondary,
          'Doğrulanmış uzman rozetin profilinde görünür; taleplere teklif verebilirsin.'
        ),
      KycStatus.rejected => (
          Icons.cancel_outlined,
          context.colors.accentCoral,
          user.kycRejectionReason == null || user.kycRejectionReason!.isEmpty
              ? 'Belgelerin yeterli bulunmadı.'
              : 'Neden: ${user.kycRejectionReason}'
        ),
      KycStatus.pending => (
          Icons.hourglass_top,
          context.colors.amberText,
          'Başvurun inceleniyor. Onaylanınca bildirim alırsın; o zamana kadar teklif veremezsin.'
        ),
      _ => (
          Icons.badge_outlined,
          context.colors.textMuted,
          'Uzman doğrulaman için henüz başvuru yok.'
        ),
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.colors.bgElevated,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: color.withValues(alpha: 0.5)),
        ),
        child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Row(children: <Widget>[
                Icon(icon, color: color, size: 22),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Uzman doğrulaması',
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontWeight: FontWeight.w700)),
                ),
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                      color: color.withValues(alpha: 0.18),
                      borderRadius: BorderRadius.circular(999)),
                  child: Text(KycStatus.label(status),
                      style: TextStyle(
                          color: color,
                          fontSize: 12,
                          fontWeight: FontWeight.w700)),
                ),
              ]),
              const SizedBox(height: 8),
              Text(detail,
                  style:
                      TextStyle(color: context.colors.textMuted, fontSize: 13)),
              if (status == KycStatus.pending &&
                  GoRouter.maybeOf(context) != null)
                OutlinedButton.icon(
                  onPressed: () => context.push('/become-pro'),
                  icon: const Icon(Icons.access_time, size: 18),
                  label: const Text('Başvurumu takip et'),
                ),
              if (status == KycStatus.rejected &&
                  onReapply != null) ...<Widget>[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: onReapply,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Yeniden başvur'),
                ),
              ],
            ]),
      ),
    );
  }
}
