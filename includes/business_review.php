<?php
declare(strict_types=1);

/**
 * Admin review of business profiles: the state change and its audit entry in
 * one transaction (both or neither). Used by api/admin/business.php and
 * scripts/set-business-profile.php.
 */

require_once __DIR__ . '/admin-security.php';
require_once __DIR__ . '/business_profile.php';

final class BusinessReviewError extends RuntimeException
{
    /** @param array<string, mixed> $extra */
    public function __construct(public readonly string $errorCode, public readonly int $status, public readonly array $extra = [])
    {
        parent::__construct($errorCode);
    }
}

/** Columns the panel shows for one profile. */
const BUSINESS_ADMIN_COLUMNS = 'b.user_id, b.legal_name, b.brand_mark, b.brand_mark_approved, b.categories_json, b.service_area,
    b.website_url, b.review_status, b.review_note, b.reviewed_at, b.reviewed_by_admin_id, b.verified_at,
    b.created_at, b.updated_at, b.version, u.full_name AS owner_name, u.role AS owner_role, u.is_active AS owner_active,
    p.handle AS owner_handle, ra.full_name AS reviewer_name';

const BUSINESS_ADMIN_FROM = 'business_profiles b
    JOIN users u ON u.id = b.user_id
    LEFT JOIN pro_social_profiles p ON p.user_id = b.user_id
    LEFT JOIN admin_users ra ON ra.id = b.reviewed_by_admin_id';

/** @param array<string, mixed> $r */
function business_admin_row(array $r): array
{
    $codes = json_decode((string)$r['categories_json'], true);
    return [
        'user_id'             => (int)$r['user_id'],
        'legal_name'          => (string)$r['legal_name'],
        'brand_mark'          => (string)$r['brand_mark'],
        'brand_mark_approved' => (int)$r['brand_mark_approved'] === 1,
        'categories'          => is_array($codes) ? array_values(array_filter($codes, 'is_string')) : [],
        'service_area'        => (string)$r['service_area'],
        'website_url'         => $r['website_url'] !== null ? (string)$r['website_url'] : null,
        'status'              => (string)$r['review_status'],
        'review_note'         => $r['review_note'] !== null ? (string)$r['review_note'] : null,
        'reviewed_at'         => $r['reviewed_at'] !== null ? (string)$r['reviewed_at'] : null,
        'reviewer_name'       => $r['reviewer_name'] !== null ? (string)$r['reviewer_name'] : null,
        'verified_at'         => $r['verified_at'] !== null ? (string)$r['verified_at'] : null,
        'created_at'          => (string)$r['created_at'],
        'updated_at'          => (string)$r['updated_at'],
        'version'             => (int)$r['version'],
        'owner_name'          => (string)$r['owner_name'],
        'owner_handle'        => $r['owner_handle'] !== null ? (string)$r['owner_handle'] : null,
        'owner_role'          => (string)$r['owner_role'],
        'owner_active'        => (int)$r['owner_active'] === 1,
        'decisions'           => business_decisions_from((string)$r['review_status']),
    ];
}

/** @return array<string, mixed>|null locked row (caller is in a transaction) */
function business_lock_row(PDO $pdo, int $userId): ?array
{
    $q = $pdo->prepare('SELECT user_id, legal_name, brand_mark, brand_mark_approved, categories_json, service_area,
            website_url, review_status, review_note, version
        FROM business_profiles WHERE user_id = :u FOR UPDATE');
    $q->execute([':u' => $userId]);
    $row = $q->fetch();
    return is_array($row) ? $row : null;
}

/**
 * Applies one decision. $admin: the panel's admin session, or
 * ['id' => null, 'role' => 'CLI'] for the server CLI.
 * $version: what the admin saw; a different current version means someone
 * else changed it first (409 STALE, nothing written). A repeat of a decision
 * that already holds is a no-op (no second audit entry).
 * Brand decisions (approve_brand / withdraw_brand) change only the flag.
 * @param array<string, mixed> $admin
 * @return array{status: string, brand_mark_approved: bool, version: int, unchanged: bool}
 */
function business_apply_decision(PDO $pdo, array $admin, int $userId, string $decision, ?int $version, string $reason): array
{
    $isBrand = in_array($decision, ['approve_brand', 'withdraw_brand'], true);
    if (!$isBrand && !isset(USTANOMI_BUSINESS_DECISIONS[$decision])) {
        throw new BusinessReviewError('INVALID_DECISION', 422);
    }
    $needsReason = $isBrand || USTANOMI_BUSINESS_DECISIONS[$decision]['reason'];
    $reason = trim($reason);
    if ($needsReason && mb_strlen($reason) < 10) {
        throw new BusinessReviewError('REASON_REQUIRED', 422);
    }
    $reason = mb_substr($reason, 0, 500);

    $pdo->beginTransaction();
    try {
        $row = business_lock_row($pdo, $userId);
        if ($row === null) {
            throw new BusinessReviewError('BUSINESS_NOT_FOUND', 404);
        }
        if (isset($admin['linked_user_id'])) {
            admin_assert_not_party($admin, [$userId]);
        }
        $status = (string)$row['review_status'];
        $brand  = (int)$row['brand_mark_approved'] === 1;
        $cur    = (int)$row['version'];
        if ($isBrand) {
            $wantBrand = $decision === 'approve_brand';
            $same = $brand === $wantBrand;
            $to = $status;
        } else {
            $t = business_decision_target($decision, $status);
            if (!$t['ok']) {
                throw new BusinessReviewError((string)$t['error'], 409, ['current' => ['status' => $status, 'version' => $cur]]);
            }
            $same = (bool)$t['same'];
            $to = (string)$t['to'];
            $wantBrand = $brand;
        }
        if ($same) {
            $pdo->commit();
            return ['status' => $status, 'brand_mark_approved' => $brand, 'version' => $cur, 'unchanged' => true];
        }
        if ($version !== null && $version !== $cur) {
            throw new BusinessReviewError('STALE', 409, ['current' => ['status' => $status, 'version' => $cur]]);
        }
        $adminId = isset($admin['id']) ? (int)$admin['id'] : null;
        $upd = $pdo->prepare('UPDATE business_profiles SET review_status = :s, brand_mark_approved = :b,
                review_note = :n, reviewed_at = UTC_TIMESTAMP(), reviewed_by_admin_id = :a,
                verified_at = CASE WHEN :s2 = "VERIFIED" THEN COALESCE(verified_at, UTC_TIMESTAMP()) ELSE NULL END,
                verified_by_admin_id = CASE WHEN :s3 = "VERIFIED" THEN :a2 ELSE NULL END,
                version = version + 1
            WHERE user_id = :u AND version = :v');
        $upd->execute([
            ':s' => $to, ':b' => $wantBrand ? 1 : 0, ':n' => $reason !== '' ? $reason : null, ':a' => $adminId,
            ':s2' => $to, ':s3' => $to, ':a2' => $adminId, ':u' => $userId, ':v' => $cur,
        ]);
        if ($upd->rowCount() !== 1) {
            throw new BusinessReviewError('STALE', 409);
        }
        admin_audit($admin, 'BUSINESS_' . strtoupper($decision), 'BUSINESS_PROFILE', (string)$userId,
            ['status' => $status, 'brand_mark_approved' => $brand],
            ['status' => $to, 'brand_mark_approved' => $wantBrand], $reason);
        $pdo->commit();
        return ['status' => $to, 'brand_mark_approved' => $wantBrand, 'version' => $cur + 1, 'unchanged' => false];
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
}

/**
 * Admin correction of the stored fields (legal name, draft brand mark,
 * categories, area, store link). Changing the brand mark withdraws its
 * approval. Same lock/version/audit rules as decisions.
 * @param array<string, mixed> $admin
 * @param array<string, mixed> $fields
 * @return array{version: int, unchanged: bool}
 */
function business_apply_update(PDO $pdo, array $admin, int $userId, int $version, array $fields, string $reason): array
{
    $reason = trim($reason);
    if (mb_strlen($reason) < 10) {
        throw new BusinessReviewError('REASON_REQUIRED', 422);
    }
    $legal = trim((string)($fields['legal_name'] ?? ''));
    $mark  = trim((string)($fields['brand_mark'] ?? ''));
    $area  = trim((string)($fields['service_area'] ?? ''));
    if ($legal === '' || mb_strlen($legal) > 200 || $mark === '' || mb_strlen($mark) > 80 || $area === '' || mb_strlen($area) > 120) {
        throw new BusinessReviewError('INVALID_INPUT', 422, ['field' => 'text']);
    }
    try {
        $cats = normalize_business_categories($fields['categories'] ?? null);
        $web  = normalize_business_website($fields['website_url'] ?? null);
    } catch (InvalidArgumentException $e) {
        throw new BusinessReviewError('INVALID_INPUT', 422, ['message' => $e->getMessage()]);
    }
    $new = ['legal_name' => $legal, 'brand_mark' => $mark, 'categories_json' => json_encode($cats), 'service_area' => $area, 'website_url' => $web];

    $pdo->beginTransaction();
    try {
        $row = business_lock_row($pdo, $userId);
        if ($row === null) {
            throw new BusinessReviewError('BUSINESS_NOT_FOUND', 404);
        }
        if (isset($admin['linked_user_id'])) {
            admin_assert_not_party($admin, [$userId]);
        }
        $cur = (int)$row['version'];
        $old = [
            'legal_name' => (string)$row['legal_name'], 'brand_mark' => (string)$row['brand_mark'],
            'categories_json' => json_encode(json_decode((string)$row['categories_json'], true)),
            'service_area' => (string)$row['service_area'], 'website_url' => $row['website_url'],
        ];
        if ($old === $new) {
            $pdo->commit();
            return ['version' => $cur, 'unchanged' => true];
        }
        if ($version !== $cur) {
            throw new BusinessReviewError('STALE', 409, ['current' => ['status' => (string)$row['review_status'], 'version' => $cur]]);
        }
        $brandChanged = $old['brand_mark'] !== $mark;
        $upd = $pdo->prepare('UPDATE business_profiles SET legal_name = :l, brand_mark = :m, categories_json = :c,
                service_area = :ar, website_url = :w,
                brand_mark_approved = CASE WHEN :bc = 1 THEN 0 ELSE brand_mark_approved END,
                version = version + 1
            WHERE user_id = :u AND version = :v');
        $upd->execute([':l' => $legal, ':m' => $mark, ':c' => $new['categories_json'], ':ar' => $area, ':w' => $web,
            ':bc' => $brandChanged ? 1 : 0, ':u' => $userId, ':v' => $cur]);
        if ($upd->rowCount() !== 1) {
            throw new BusinessReviewError('STALE', 409);
        }
        $changed = [];
        foreach ($new as $k => $v) {
            if ($old[$k] !== $v) {
                $changed[$k] = true;
            }
        }
        admin_audit($admin, 'BUSINESS_UPDATED', 'BUSINESS_PROFILE', (string)$userId,
            array_intersect_key($old, $changed), array_intersect_key($new, $changed), mb_substr($reason, 0, 500));
        $pdo->commit();
        return ['version' => $cur + 1, 'unchanged' => false];
    } catch (Throwable $e) {
        if ($pdo->inTransaction()) {
            $pdo->rollBack();
        }
        throw $e;
    }
}
