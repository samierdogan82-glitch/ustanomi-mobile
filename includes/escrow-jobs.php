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
        'district'            => '',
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
    if ($role === 'ADMIN') {
        return match ($status) {
            'PENDING_PAYMENT'    => ['FUNDS_HELD_IN_POOL'],
            'FUNDS_HELD_IN_POOL' => ['WORK_IN_PROGRESS', 'REFUNDED'],
            'WORK_IN_PROGRESS'   => ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
            'DISPUTED'           => ['CUSTOMER_APPROVED_RELEASED', 'REFUNDED'],
            default              => [],
        };
    }
    if ($role === 'MASTER') {
        return $status === 'FUNDS_HELD_IN_POOL' ? ['WORK_IN_PROGRESS'] : [];
    }
    if ($role === 'CUSTOMER') {
        return match ($status) {
            'WORK_IN_PROGRESS' => ['CUSTOMER_APPROVED_RELEASED', 'DISPUTED'],
            'DISPUTED'         => ['CUSTOMER_APPROVED_RELEASED'],
            default            => [],
        };
    }
    return [];
}
