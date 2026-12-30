<?php
declare(strict_types=1);
require_once __DIR__ . '/service-warranty.php';

/**
 * 18+ gate and terms/KVKK consent.
 *
 * Signing in by phone (api/verify_otp.php) is also the sign-up, so the client
 * has to confirm the user is an adult and has accepted the current version of
 * the legal texts. The version is a date string shared with the app
 * (flutter_app/lib/features/legal/legal_texts.dart: kLegalVersion); when it
 * changes, me.php answers needsConsent=true and the app asks again.
 *
 * Validators are pure so tests/php/consent_test.php runs them without a DB.
 */

require_once __DIR__ . '/rate-limit.php';

/** Bump together with kLegalVersion in the app whenever a legal text changes. */
const USTANOMI_TERMS_VERSION = '2026-12-17.2';

/** Documents a sign-in accepts in one go (slugs of /legal/:slug). */
const USTANOMI_CONSENT_DOCS = ['kullanim-kosullari', 'kvkk'];

/**
 * Documents a customer accepts when paying for an offer (api/checkout.php):
 * the pre-information form and the distance service contract. Mirrors
 * kCheckoutDocs in legal_texts.dart.
 */
const USTANOMI_CHECKOUT_CONSENT_DOCS = ['on-bilgilendirme', 'mesafeli-sozlesme'];

const USTANOMI_MIN_AGE = 18;

const USTANOMI_CONSENT_MSG_PRE_INFO = 'Ön Bilgilendirme Formu\'nu okuyup onaylamanız gerekir.';
const USTANOMI_CONSENT_MSG_CONTRACT = 'Mesafeli Hizmet Sözleşmesi\'ni okuyup onaylamanız gerekir.';

const USTANOMI_CONSENT_MSG_AGE      = '18 yaşından büyük olduğunuzu onaylamanız gerekir.';
const USTANOMI_CONSENT_MSG_VERSION  = 'Kullanım Koşulları güncellendi; lütfen güncel metni kabul edin.';
/** The client sent a version we no longer publish: its embedded texts are old, only an app update helps. */
const USTANOMI_CONSENT_MSG_APP_OUTDATED = 'Yasal metinler güncellendi. Devam etmek için uygulamayı mağazadan güncelleyin.';
const USTANOMI_CONSENT_MSG_BIRTH    = 'Doğum tarihi geçersiz (GG.AA.YYYY veya YYYY-AA-GG).';
const USTANOMI_CONSENT_MSG_UNDERAGE = 'Ustanomi 18 yaş ve üzeri kullanıcılar içindir.';

/** True when the client accepted exactly the version we currently publish. */
function consent_version_is_current(?string $version): bool
{
    return is_string($version) && trim($version) === USTANOMI_TERMS_VERSION;
}

/**
 * Error text for a termsVersion that is not current: a missing/empty one is
 * a consent problem, a different one means the app itself is out of date.
 */
function consent_version_message(mixed $version): string
{
    return is_string($version) && trim($version) !== '' ? USTANOMI_CONSENT_MSG_APP_OUTDATED : USTANOMI_CONSENT_MSG_VERSION;
}

/**
 * Parses "YYYY-MM-DD" or "DD.MM.YYYY" into "YYYY-MM-DD"; null when the text
 * is not a real calendar date or lies in the future.
 */
function consent_parse_birth_date(string $raw, ?DateTimeImmutable $today = null): ?string
{
    $today ??= new DateTimeImmutable('today');
    $raw = trim($raw);
    if (preg_match('/^(\d{4})-(\d{1,2})-(\d{1,2})$/', $raw, $m) === 1) {
        [$y, $mo, $d] = [(int)$m[1], (int)$m[2], (int)$m[3]];
    } elseif (preg_match('/^(\d{1,2})[.\/](\d{1,2})[.\/](\d{4})$/', $raw, $m) === 1) {
        [$d, $mo, $y] = [(int)$m[1], (int)$m[2], (int)$m[3]];
    } else {
        return null;
    }
    if (!checkdate($mo, $d, $y) || $y < 1900) {
        return null;
    }
    $date = sprintf('%04d-%02d-%02d', $y, $mo, $d);
    return $date > $today->format('Y-m-d') ? null : $date;
}

/** Completed years between a "YYYY-MM-DD" birth date and today. */
function consent_age_on(string $birthDate, DateTimeImmutable $today): int
{
    $birth = DateTimeImmutable::createFromFormat('!Y-m-d', $birthDate);
    if ($birth === false) {
        return 0;
    }
    return $birth->diff($today)->invert === 1 ? 0 : (int)$birth->diff($today)->y;
}

function consent_is_adult(string $birthDate, ?DateTimeImmutable $today = null): bool
{
    return consent_age_on($birthDate, $today ?? new DateTimeImmutable('today')) >= USTANOMI_MIN_AGE;
}

/**
 * Validates the consent part of a verify_otp payload.
 *
 *   ageConfirmed  bool   required true
 *   termsVersion  string required, must equal USTANOMI_TERMS_VERSION
 *   birthDate     string optional; when present it must parse and be 18+
 *
 * @param array<string,mixed> $payload
 * @return array{errors: array<string,string>, values: array{birthDate: ?string}, underage: bool}
 */
function validate_signup_consent(array $payload, ?DateTimeImmutable $today = null): array
{
    $today ??= new DateTimeImmutable('today');
    $errors = [];
    $underage = false;

    $age = $payload['ageConfirmed'] ?? null;
    if (!($age === true || $age === 1 || $age === '1' || $age === 'true')) {
        $errors['ageConfirmed'] = USTANOMI_CONSENT_MSG_AGE;
    }

    $version = $payload['termsVersion'] ?? null;
    if (!is_string($version) || !consent_version_is_current($version)) {
        $errors['termsVersion'] = consent_version_message($version);
    }

    $birthDate = null;
    $rawBirth = trim((string)($payload['birthDate'] ?? ''));
    if ($rawBirth !== '') {
        $birthDate = consent_parse_birth_date($rawBirth, $today);
        if ($birthDate === null) {
            $errors['birthDate'] = USTANOMI_CONSENT_MSG_BIRTH;
        } elseif (!consent_is_adult($birthDate, $today)) {
            $errors['birthDate'] = USTANOMI_CONSENT_MSG_UNDERAGE;
            $underage = true;
            $birthDate = null; // never store a minor's birth date
        }
    }

    return ['errors' => $errors, 'values' => ['birthDate' => $birthDate], 'underage' => $underage];
}

/** Loose boolean the way JSON clients send it (true, 1, "1", "true"). */
function consent_flag_is_true(mixed $value): bool
{
    return $value === true || $value === 1 || $value === '1' || $value === 'true';
}

/**
 * Validates the `consents` object of a checkout payload:
 *
 *   preInfoAccepted          bool   required true
 *   distanceContractAccepted bool   required true
 *   termsVersion             string required, must equal USTANOMI_TERMS_VERSION
 *
 * Pure: returns field => message, empty when the customer may pay.
 *
 * @return array<string,string>
 */
function checkout_consent_errors(mixed $consents): array
{
    $c = is_array($consents) ? $consents : [];
    $errors = [];
    if (!consent_flag_is_true($c['preInfoAccepted'] ?? null)) {
        $errors['preInfoAccepted'] = USTANOMI_CONSENT_MSG_PRE_INFO;
    }
    if (!consent_flag_is_true($c['distanceContractAccepted'] ?? null)) {
        $errors['distanceContractAccepted'] = USTANOMI_CONSENT_MSG_CONTRACT;
    }
    $version = $c['termsVersion'] ?? null;
    if (!is_string($version) || !consent_version_is_current($version)) {
        $errors['termsVersion'] = consent_version_message($version);
    }
    return $errors;
}

/**
 * Rows for user_consents after a checkout: one per checkout document, tied
 * to the escrow job (service_requests.id) the acceptance created. Pure so
 * the test can check the shape; record_checkout_consent() inserts them.
 *
 * @return list<array{user_id:int, doc_slug:string, version:string, ip:string, service_request_id:int}>
 */
function checkout_consent_rows(int $userId, string $ip, int $serviceRequestId): array
{
    $rows = [];
    foreach (USTANOMI_CHECKOUT_CONSENT_DOCS as $slug) {
        $rows[] = [
            'user_id'            => $userId,
            'doc_slug'           => $slug,
            'version'            => USTANOMI_TERMS_VERSION,
            'ip'                 => mb_substr($ip, 0, 45),
            'service_request_id' => $serviceRequestId,
        ];
    }
    return $rows;
}

/** Inserts the checkout consent rows; call inside the checkout transaction. */
function record_checkout_consent(PDO $pdo, int $userId, string $ip, int $serviceRequestId): void
{
    $ins = $pdo->prepare(
        'INSERT INTO user_consents (user_id, doc_slug, version, accepted_at, ip, service_request_id)
         VALUES (:uid, :slug, :v, NOW(), :ip, :srid)'
    );
    foreach (checkout_consent_rows($userId, $ip, $serviceRequestId) as $row) {
        $ins->execute([
            ':uid'  => $row['user_id'],
            ':slug' => $row['doc_slug'],
            ':v'    => $row['version'],
            ':ip'   => $row['ip'],
            ':srid' => $row['service_request_id'],
        ]);
    }
}

/** Cancellation and refund terms as shown on the checkout sheet. */
const USTANOMI_CHECKOUT_TERMS_TEXT = 'Teslimi onaylayana kadar ödeme bekler. Yanıt vermezsen teslim incelemeye alınır. '
    . 'İş başlamadan İşlerim üzerinden tam iadeyle iptal edebilirsin. Erken başlama için ayrı onayın gerekir.';

/**
 * The filled-in particulars of one checkout, as the customer saw them on the
 * confirmation sheet. Pure; key order is fixed so the hash is stable.
 *
 * @param array<string,mixed> $lead  leads row (service_title, category, city, details)
 * @param array<string,mixed> $offer pro_offers row (id, pro_user_id, pro_display_name,
 *                                   estimated_duration, warranty_label, proposal_note)
 * @param array{commission:int, master:int} $split
 * @return array<string,mixed>
 */
function checkout_agreement_snapshot(array $lead, array $offer, int $customerId, string $customerName,
    int $totalKurus, array $split, string $termsVersion, string $acceptedAtUtc): array
{
    return [
        'documents'     => USTANOMI_CHECKOUT_CONSENT_DOCS,
        'termsVersion'  => $termsVersion,
        'acceptedAt'    => $acceptedAtUtc,
        'customer'      => ['userId' => $customerId, 'name' => $customerName],
        'pro'           => ['userId' => (int)$offer['pro_user_id'], 'name' => (string)($offer['pro_display_name'] ?? '')],
        'service'       => [
            'leadId'   => (int)$lead['id'],
            'title'    => (string)($lead['service_title'] ?? ''),
            'category' => (string)($lead['category'] ?? ''),
            'city'     => (string)($lead['city'] ?? ''),
            'details'  => mb_substr((string)($lead['details'] ?? ''), 0, 500),
        ],
        'offer'         => [
            'offerId'           => (int)$offer['id'],
            'estimatedDuration' => (string)($offer['estimated_duration'] ?? ''),
            'warranty'          => (string)($offer['warranty_label'] ?? ''),
            'quote'             => $offer['quote'] ?? null,
            'approvedChanges'   => $offer['approvedChanges'] ?? [],
            'warrantyTerms'     => SERVICE_WARRANTIES[$offer['warranty_label'] ?? ''] ?? null,
            'note'              => mb_substr((string)($offer['proposal_note'] ?? ''), 0, 500),
        ],
        'price'         => [
            'totalKurus'      => $totalKurus,
            'proShareKurus'   => $split['master'],
            'platformFeeKurus'=> $split['commission'],
            'platformFeeBps'  => $split['feeBps'] ?? 1200,
            'currency'        => 'TRY',
        ],
        'terms'         => USTANOMI_CHECKOUT_TERMS_TEXT,
    ];
}

/** SHA-256 of the canonical JSON: proof the stored copy was not edited. */
function checkout_agreement_hash(array $snapshot): string
{
    return hash('sha256', (string)json_encode($snapshot, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES));
}

/** Stores the snapshot with the job; call inside the checkout transaction. */
function record_checkout_agreement(PDO $pdo, int $serviceRequestId, int $leadId, array $snapshot, string $ip): void
{
    $json = (string)json_encode($snapshot, JSON_UNESCAPED_UNICODE | JSON_UNESCAPED_SLASHES);
    $pdo->prepare(
        'INSERT INTO checkout_agreements (service_request_id, customer_user_id, pro_user_id, lead_id, offer_id, terms_version,
                                          snapshot_json, snapshot_sha256, accepted_at, ip)
         VALUES (:sr, :c, :p, :l, :o, :v, :j, :h, :at, :ip)'
    )->execute([
        ':sr' => $serviceRequestId,
        ':c'  => (int)$snapshot['customer']['userId'],
        ':p'  => (int)$snapshot['pro']['userId'],
        ':l'  => $leadId,
        ':o'  => (int)$snapshot['offer']['offerId'],
        ':v'  => (string)$snapshot['termsVersion'],
        ':j'  => $json,
        ':h'  => checkout_agreement_hash($snapshot),
        ':at' => (string)$snapshot['acceptedAt'],
        ':ip' => mb_substr($ip, 0, 45),
    ]);
}

/** True when the users row has not accepted the current terms version. */
function user_needs_consent(array $row): bool
{
    return !consent_version_is_current(isset($row['terms_version']) ? (string)$row['terms_version'] : null);
}

/** Error envelope for a failed consent validation (HTTP 400). */
function consent_error_payload(array $errors, array $extra = []): array
{
    return array_merge([
        'status'    => 'error',
        'success'   => false,
        'errorCode' => 'CONSENT_REQUIRED',
        'error'     => 'CONSENT_REQUIRED',
        'message'   => (string)(reset($errors) ?: USTANOMI_CONSENT_MSG_AGE),
        'errors'    => $errors,
        // The app compares this with its embedded kLegalVersion and, when
        // older, tells the user to update instead of retrying forever.
        'currentTermsVersion' => USTANOMI_TERMS_VERSION,
        'appUpdateRequired'   => ($errors['termsVersion'] ?? '') === USTANOMI_CONSENT_MSG_APP_OUTDATED,
    ], $extra);
}

/**
 * Records an acceptance: latest state on users, one user_consents row per
 * document. $birthDate is only written when given (never cleared).
 */
function record_user_consent(PDO $pdo, int $userId, string $ip, ?string $birthDate = null): void
{
    $sets = 'age_confirmed_at = NOW(), terms_version = :v, terms_accepted_at = NOW()';
    $params = [':v' => USTANOMI_TERMS_VERSION, ':id' => $userId];
    if ($birthDate !== null) {
        $sets .= ', birth_date = :bd';
        $params[':bd'] = $birthDate;
    }
    $pdo->prepare("UPDATE users SET $sets WHERE id = :id")->execute($params);

    $ins = $pdo->prepare(
        'INSERT INTO user_consents (user_id, doc_slug, version, accepted_at, ip)
         VALUES (:uid, :slug, :v, NOW(), :ip)'
    );
    foreach (USTANOMI_CONSENT_DOCS as $slug) {
        $ins->execute([':uid' => $userId, ':slug' => $slug, ':v' => USTANOMI_TERMS_VERSION, ':ip' => mb_substr($ip, 0, 45)]);
    }
}

/** Client IP for the consent row (same proxy rule as the rate limiter). */
function consent_client_ip(array $server): string
{
    $ip = rate_limit_client_ip($server);
    return $ip === '' ? '0.0.0.0' : $ip;
}
