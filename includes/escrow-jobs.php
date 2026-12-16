<?php
declare(strict_types=1);

/**
 * Escrow job ("service_requests") helpers shared by checkout.php and
 * escrow_jobs.php. Pure functions: unit-tested without a database.
 */

const ESCROW_JOB_CODE_MAX = 32; // service_requests.request_code VARCHAR(32)

/**
 * The service_requests row that accepting an offer creates. The lead is the
 * customer's request, the offer is the winning pro's bid; money stays in
 * kuruş (agreed_amount_cents) and the job starts with funds held in the pool.
 *
 * @param array<string,mixed> $lead  leads row: owner_customer_id, service_title, category, city, details
 * @param array<string,mixed> $offer pro_offers row: pro_user_id
 * @return array<string,mixed> column => value
 */
function checkout_job_row(array $lead, array $offer, int $totalKurus, string $jobCode): array
{
    if ($totalKurus <= 0) {
        throw new InvalidArgumentException('totalKurus must be positive');
    }
    $title = trim((string)($lead['service_title'] ?? ''));
    $details = trim((string)($lead['details'] ?? ''));
    return [
        'request_code'        => mb_substr($jobCode, 0, ESCROW_JOB_CODE_MAX),
        'customer_id'         => (int)($lead['owner_customer_id'] ?? 0),
        'master_id'           => (int)($offer['pro_user_id'] ?? 0),
        'category'            => mb_substr((string)($lead['category'] ?? 'Genel'), 0, 80),
        'city'                => mb_substr((string)($lead['city'] ?? ''), 0, 80),
        'district'            => (string)($lead['district'] ?? ''),
        'title'               => mb_substr($title === '' ? 'Hizmet' : $title, 0, 180),
        'description'         => mb_substr($details === '' ? $title : $details, 0, 2500),
        'agreed_amount_cents' => $totalKurus,
        'escrow_status'       => 'FUNDS_HELD_IN_POOL',
    ];
}

/**
 * Which escrow transitions a viewer may trigger from a status; mirrors the
 * ownership rules in escrow_jobs.php so clients can offer the right buttons.
 *
 * @return list<string>
 */
function escrow_actions_for(string $status, string $role): array
{
    // Money states (FUNDS_HELD_IN_POOL, REFUNDED) never move from the app:
    // paid only by a verified webhook, refunded only by the admin panel
    // (four-eyes + provider refund). An app-side ADMIN gets the party moves.
    if ($role === 'ADMIN') {
        return match ($status) {
            'FUNDS_HELD_IN_POOL' => ['WORK_IN_PROGRESS', 'DISPUTED'],
            'WORK_IN_PROGRESS'   => ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
            'DISPUTED'           => ['CUSTOMER_APPROVED_RELEASED'],
            default              => [],
        };
    }
    if ($role === 'MASTER') {
        return $status === 'FUNDS_HELD_IN_POOL' ? ['WORK_IN_PROGRESS'] : [];
    }
    if ($role === 'CUSTOMER') {
        return match ($status) {
            // Paid but the pro never started: the customer can dispute (refund via the dispute center).
            'FUNDS_HELD_IN_POOL' => ['DISPUTED'],
            'WORK_IN_PROGRESS' => ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
            'DISPUTED'         => ['CUSTOMER_APPROVED_RELEASED'],
            default            => [],
        };
    }
    return [];
}

/**
 * Why the app may NOT move job $req to $next for this user, or null when it
 * may. The only app transitions: the assigned pro starts work; the owning
 * customer releases or disputes. Payment (FUNDS_HELD_IN_POOL) and refunds
 * are never accepted here, whatever the role.
 * @param array{customer_id:int|string, master_id:int|string|null} $req
 */
function escrow_transition_denied(array $req, string $role, int $userId, string $current, string $next): ?string
{
    if (in_array($next, ['FUNDS_HELD_IN_POOL', 'REFUNDED', 'PENDING_PAYMENT'], true)) {
        return 'NOT_FROM_APP';
    }
    // What the user is ON THIS JOB decides, not the account role: a customer
    // who later became a pro still releases/disputes the jobs they ordered.
    $party = match (true) {
        (int)$req['customer_id'] === $userId          => 'CUSTOMER',
        (int)($req['master_id'] ?? 0) === $userId     => 'MASTER',
        $role === 'ADMIN'                             => 'ADMIN',
        default                                       => null,
    };
    if ($party === null) {
        return 'NOT_PARTY';
    }
    return in_array($next, escrow_actions_for($current, $party), true) ? null : 'INVALID_TRANSITION';
}

// ---------------------------------------------------------------------------
// Dispute center (dispute_cases). Pure helpers shared by api/escrow_jobs.php
// and api/admin/disputes.php; mirrored in flutter_app features/jobs.
// ---------------------------------------------------------------------------

const DISPUTE_REASON_CODES = ['NOT_STARTED', 'INCOMPLETE', 'POOR_QUALITY', 'DAMAGE', 'OVERCHARGE', 'OTHER'];
const DISPUTE_DESCRIPTION_MIN = 20;
const DISPUTE_TEXT_MAX = 2000; // dispute_cases.description / pro_reply VARCHAR(2000)
const DISPUTE_EVIDENCE_MAX = 5;

/** An unanswered delivery is queued for review. Only explicit approval can release funds. */
const ESCROW_REVIEW_AFTER_DAYS = 7;

/** Turkish label of a reason code; unknown codes fall back to "Diğer". */
function dispute_reason_label(string $code): string
{
    return match ($code) {
        'NOT_STARTED'  => 'İşe başlanmadı',
        'INCOMPLETE'   => 'İş tamamlanmadı',
        'POOR_QUALITY' => 'İşçilik kalitesi düşük',
        'DAMAGE'       => 'Hasar oluştu',
        'OVERCHARGE'   => 'Fazla ücret istendi',
        default        => 'Diğer',
    };
}

/**
 * Field => message for the payload a customer sends with the DISPUTED
 * transition (`reasonCode`, `description`). Empty array means valid.
 *
 * @param array<string,mixed> $payload
 * @return array<string,string>
 */
function dispute_payload_errors(array $payload): array
{
    $errors = [];
    $code = trim((string)($payload['reasonCode'] ?? $payload['reason_code'] ?? ''));
    if ($code === '') {
        $errors['reasonCode'] = 'Lütfen itiraz nedenini seçin.';
    } elseif (!in_array($code, DISPUTE_REASON_CODES, true)) {
        $errors['reasonCode'] = 'Geçersiz itiraz nedeni.';
    }
    $text = trim((string)($payload['description'] ?? ''));
    if (mb_strlen($text) < DISPUTE_DESCRIPTION_MIN) {
        $errors['description'] = 'Sorunu en az ' . DISPUTE_DESCRIPTION_MIN . ' karakterle açıklayın.';
    } elseif (mb_strlen($text) > DISPUTE_TEXT_MAX) {
        $errors['description'] = 'Açıklama en fazla ' . DISPUTE_TEXT_MAX . ' karakter olabilir.';
    }
    return $errors;
}

/**
 * Field => message for the pro's single reply. Empty array means valid.
 *
 * @return array<string,string>
 */
function dispute_reply_errors(string $reply): array
{
    $text = trim($reply);
    if ($text === '') {
        return ['reply' => 'Yanıt boş olamaz.'];
    }
    if (mb_strlen($text) > DISPUTE_TEXT_MAX) {
        return ['reply' => 'Yanıt en fazla ' . DISPUTE_TEXT_MAX . ' karakter olabilir.'];
    }
    return [];
}

/** True while the case still accepts a pro reply. */
function dispute_can_reply(string $caseStatus): bool
{
    return $caseStatus === 'OPEN';
}

/**
 * dispute_cases.status once the admin decided (escrow_dispute_decisions.final_decision).
 */
function dispute_status_for_decision(string $finalDecision): string
{
    return match ($finalDecision) {
        'RELEASE_FULL_TO_PRO'     => 'RESOLVED_PRO',
        'FULL_REFUND_TO_CUSTOMER' => 'RESOLVED_CUSTOMER',
        default                   => 'RESOLVED_SPLIT',
    };
}

/**
 * Timeline the dispute screen draws: opened -> pro reply -> decision. Entries
 * that have not happened yet are returned with `done => false` and no time.
 *
 * @param array<string,mixed>      $case     dispute_cases row (reason_code, description, status, pro_reply, replied_at, created_at)
 * @param array<string,mixed>|null $decision escrow_dispute_decisions row (final_decision, reason, created_at) or null
 * @return list<array{key:string,title:string,body:string,at:?string,done:bool}>
 */
function dispute_timeline(array $case, ?array $decision): array
{
    $reply   = trim((string)($case['pro_reply'] ?? ''));
    $decided = $decision !== null && (string)($decision['final_decision'] ?? '') !== '';
    $decisionBody = match ((string)($decision['final_decision'] ?? '')) {
        'RELEASE_FULL_TO_PRO'     => 'Ödemenin tamamı uzmana aktarıldı.',
        'FULL_REFUND_TO_CUSTOMER' => 'Ödemenin tamamı müşteriye iade edildi.',
        'PARTIAL_SETTLEMENT'      => 'Kısmi uzlaşma: ödeme uzman ve müşteri arasında bölündü.',
        default                   => 'Destek ekibi belgeleri inceliyor.',
    };
    $note = trim((string)($decision['reason'] ?? ''));
    return [
        [
            'key'   => 'opened',
            'title' => 'İtiraz açıldı',
            'body'  => dispute_reason_label((string)($case['reason_code'] ?? '')) . ' · ' . trim((string)($case['description'] ?? '')),
            'at'    => (string)($case['created_at'] ?? '') ?: null,
            'done'  => true,
        ],
        [
            'key'   => 'pro_reply',
            'title' => $reply === '' ? 'Uzman yanıtı bekleniyor' : 'Uzman yanıtladı',
            'body'  => $reply,
            'at'    => $reply === '' ? null : ((string)($case['replied_at'] ?? '') ?: null),
            'done'  => $reply !== '',
        ],
        [
            'key'   => 'decision',
            'title' => $decided ? 'Karar verildi' : 'Karar bekleniyor',
            'body'  => $decided ? $decisionBody . ($note === '' ? '' : ' ' . $note) : $decisionBody,
            'at'    => $decided ? ((string)($decision['created_at'] ?? '') ?: null) : null,
            'done'  => $decided,
        ],
    ];
}

/**
 * Per-party dispute evidence quota (customer and pro each get DISPUTE_EVIDENCE_MAX
 * independent slots so one party cannot exhaust the shared cap to block defense).
 *
 * @param list<array<string,mixed>> $evidenceRows rows with `uploader_user_id` or `uploaderUserId`
 * @return array{myEvidenceCount:int,evidenceMax:int,evidenceRemaining:int,overLimit:bool}
 */
function dispute_evidence_quota_for(array $evidenceRows, int $viewerUserId, int $maxPerParty = DISPUTE_EVIDENCE_MAX): array
{
    $mine = 0;
    if ($viewerUserId > 0) {
        foreach ($evidenceRows as $row) {
            $uid = (int)($row['uploader_user_id'] ?? $row['uploaderUserId'] ?? 0);
            if ($uid === $viewerUserId) {
                $mine++;
            }
        }
    }
    $remaining = max(0, $maxPerParty - $mine);
    return [
        'myEvidenceCount'   => $mine,
        'evidenceMax'       => $maxPerParty,
        'evidenceRemaining' => $remaining,
        'overLimit'         => $mine >= $maxPerParty,
    ];
}

/**
 * @return array{errorCode:string,message:string,status:int}|null
 */
function dispute_evidence_limit_error(int $existingUploaderCount, int $maxPerParty = DISPUTE_EVIDENCE_MAX): ?array
{
    if ($existingUploaderCount >= $maxPerParty) {
        return [
            'errorCode' => 'EVIDENCE_LIMIT',
            'message'   => 'Taraf başına en fazla ' . $maxPerParty . ' kanıt ekleyebilirsiniz.',
            'status'    => 409,
        ];
    }
    return null;
}
