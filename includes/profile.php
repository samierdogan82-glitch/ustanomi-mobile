<?php
declare(strict_types=1);

/**
 * Profile editing helpers for api/me.php (pure: unit-tested without a DB).
 */

require_once __DIR__ . '/social.php';
require_once __DIR__ . '/consent.php';
require_once __DIR__ . '/kyc.php';
require_once __DIR__ . '/avatar.php';
require_once __DIR__ . '/service-areas.php';

const PROFILE_CITIES = ['İstanbul', 'Ankara', 'İzmir', 'Bursa', 'Antalya', 'Kocaeli', 'Konya', 'Adana', 'Gaziantep', 'Kayseri'];

/** pro_social_profiles.work_mode values (how the pro delivers the work). */
const PROFILE_WORK_MODES = ['ONSITE', 'REMOTE', 'WORKSHOP', 'HYBRID'];

/** Longest warranty a pro may promise (months). */
const PROFILE_WARRANTY_MAX_MONTHS = 60;

/**
 * Validates an `update_profile` payload for the given role.
 *
 * @param array<string,mixed> $payload
 * @return array{errors: array<string,string>, values: array<string,string>}
 */
function validate_profile_update(array $payload, string $role): array
{
    $errors = [];
    $values = [];

    $fullName = preg_replace('/\s+/u', ' ', trim((string)($payload['fullName'] ?? '')));
    $len = mb_strlen((string)$fullName);
    if ($len < 2 || $len > 150) {
        $errors['fullName'] = 'Ad soyad 2-150 karakter olmalı.';
    } elseif (preg_match('/[<>{}\\\\\/]/u', (string)$fullName) === 1) {
        $errors['fullName'] = 'Ad soyad geçersiz karakter içeriyor.';
    } else {
        $values['fullName'] = (string)$fullName;
    }

    $city = trim((string)($payload['city'] ?? ''));
    if ($city !== '') {
        if (mb_strlen($city) > 80) {
            $errors['city'] = 'Şehir en fazla 80 karakter olabilir.';
        } else {
            $values['city'] = $city;
        }
    }

    // District (ilçe) is optional; sent empty it is cleared, absent it stays.
    if (array_key_exists('district', $payload)) {
        $district = preg_replace('/\s+/u', ' ', trim((string)$payload['district'])) ?? '';
        if (mb_strlen($district) > 80) {
            $errors['district'] = 'İlçe en fazla 80 karakter olabilir.';
        } elseif (preg_match('/[<>{}\\\\\/]/u', $district) === 1) {
            $errors['district'] = 'İlçe geçersiz karakter içeriyor.';
        } else {
            $values['district'] = $district;
        }
    }

    // Bio for every role; sent empty it is cleared (null), absent it is left as is.
    if (array_key_exists('bio', $payload)) {
        $bio = trim((string)$payload['bio']);
        if (mb_strlen($bio) > 300) {
            $errors['bio'] = 'Biyografi en fazla 300 karakter olabilir.';
        } elseif (preg_match('/[<>{}]/u', $bio) === 1) {
            $errors['bio'] = 'Biyografi geçersiz karakter içeriyor.';
        } else {
            $values['bio'] = $bio === '' ? null : $bio;
        }
    }

    // Every account has a handle; absent or empty = unchanged.
    $rawHandle = trim((string)($payload['handle'] ?? ''));
    if ($rawHandle !== '') {
        $handle = normalize_handle($rawHandle);
        if ($handle === null) {
            $errors['handle'] = 'Kullanıcı adı 2-64 karakter; harf, rakam ve alt çizgi.';
        } else {
            $values['handle'] = $handle;
        }
    }

    if ($role === 'MASTER') {
        if (array_key_exists('serviceDistricts', $payload)) {
            $districts = $payload['serviceDistricts'];
            if (!is_array($districts) || !array_is_list($districts) || count($districts) > 81
                || ($districts && !isset($values['city']))) {
                $errors['serviceDistricts'] = 'Şehir ve hizmet ilçelerini kontrol edin.';
            } else {
                $valid = [];
                foreach ($districts as $d) {
                    if (!service_district_valid($city, $d) || in_array($d, $valid, true)) {
                        $errors['serviceDistricts'] = 'Aynı şehirden farklı ilçeler seçin.';
                        break;
                    }
                    $valid[] = $d;
                }
                $values['district'] = $valid[0] ?? '';
                $values['serviceDistricts'] = json_encode($valid, JSON_UNESCAPED_UNICODE | JSON_THROW_ON_ERROR);
            }
        } elseif (isset($values['district'])) {
            $values['serviceDistricts'] = '[]';
        }
        if (array_key_exists('workshopAddress', $payload)) {
            $address = $payload['workshopAddress'];
            if (!is_string($address) || (trim($address) !== '' && mb_strlen(trim($address)) < 8)
                || mb_strlen($address) > 360 || preg_match('/[\x00-\x1f<>]/', $address)) {
                $errors['workshopAddress'] = 'Atölye adresi 8–360 karakter olmalı.';
            } else {
                $values['workshopAddress'] = trim($address);
            }
        }
        $title = preg_replace('/\s+/u', ' ', trim(str_replace('&amp;', '&', (string)($payload['professionTitle'] ?? '')))) ?? '';
        if ($title !== '') {
            if (mb_strlen($title) > 140) {
                $errors['professionTitle'] = 'Meslek başlığı en fazla 140 karakter olabilir.';
            } elseif (!service_profession_known($title)) {
                $errors['professionTitle'] = 'Listeden geçerli bir meslek seçin.';
            } else {
                $values['professionTitle'] = $title;
            }
        }

        // How the work is delivered; absent = unchanged.
        $workMode = strtoupper(trim((string)($payload['workMode'] ?? '')));
        if ($workMode !== '') {
            if (!in_array($workMode, PROFILE_WORK_MODES, true)) {
                $errors['workMode'] = 'Çalışma şekli geçersiz.';
            } else {
                $values['workMode'] = $workMode;
            }
        }

        if (($values['workMode'] ?? '') === 'WORKSHOP'
            && array_key_exists('workshopAddress', $values)
            && $values['workshopAddress'] === '') {
            $errors['workshopAddress'] = 'Atölye çalışması için en az 8 karakterlik atölye adresi girin.';
        }

        // Warranty in months (0 = none); absent = unchanged.
        if (array_key_exists('warrantyMonths', $payload) && $payload['warrantyMonths'] !== null && $payload['warrantyMonths'] !== '') {
            $raw = $payload['warrantyMonths'];
            $isInt = is_int($raw) || (is_string($raw) && ctype_digit($raw)) || (is_float($raw) && floor($raw) === $raw);
            $months = $isInt ? (int)$raw : -1;
            if ($months < 0 || $months > PROFILE_WARRANTY_MAX_MONTHS) {
                $errors['warrantyMonths'] = 'Garanti süresi 0-' . PROFILE_WARRANTY_MAX_MONTHS . ' ay olmalı.';
            } else {
                $values['warrantyMonths'] = $months;
            }
        }
    }

    return ['errors' => $errors, 'values' => $values];
}

/**
 * The `user` object me.php returns (GET and after an update).
 *
 * @param array<string,mixed> $user  users row (id, full_name, role, is_verified_master)
 * @param array<string,mixed> $extra phone, terms_version + pro_social_profiles columns (may be empty)
 * @return array<string,mixed>
 */
function me_user_payload(array $user, array $extra): array
{
    $phone     = (string)($extra['phone'] ?? '');
    $handle    = (string)($extra['handle'] ?? '');
    $profTitle   = trim(str_replace('&amp;', '&', (string)($extra['profession_title'] ?? '')));
    $profMatched = $profTitle !== '' && service_profession_known($profTitle);
    return [
        'id'               => (int)$user['id'],
        'fullName'         => e((string)$user['full_name']),
        'role'             => (string)$user['role'],
        'isVerifiedMaster' => (int)($user['is_verified_master'] ?? 0) === 1,
        'phoneMasked'      => $phone === '' ? null : e(mask_phone_for_owner($phone)),
        'handle'           => $handle !== '' ? '@' . e($handle) : null,
        'professionTitle'  => $profMatched ? $profTitle : e($profTitle),
        'professionMatched' => $profMatched,
        'city'             => e((string)($extra['city'] ?? '')),
        'district'         => e((string)($extra['district'] ?? '')),
        'serviceDistricts' => json_decode($extra['service_districts'] ?? '[]', true) ?: array_values(array_filter([$extra['district'] ?? ''])),
        'hasWorkshopAddress' => !empty($extra['has_workshop_address']),
        'workMode'         => in_array($extra['work_mode'] ?? null, PROFILE_WORK_MODES, true) ? (string)$extra['work_mode'] : 'ONSITE',
        'warrantyMonths'   => (int)($extra['warranty_months'] ?? 0),
        // True until the account accepted the current legal texts version;
        // the app then shows the re-consent sheet (POST action=accept_terms).
        'needsConsent'     => user_needs_consent($extra),
        'termsVersion'     => USTANOMI_TERMS_VERSION,
        // KYC application state (includes/kyc.php); NONE for customers.
        'kycStatus'        => kyc_status_for_app(isset($extra['kyc_status']) ? (string)$extra['kyc_status'] : null),
        'rejectionReason'  => isset($extra['rejection_reason']) && (string)$extra['rejection_reason'] !== ''
            ? e((string)$extra['rejection_reason']) : null,
        'bio'              => isset($extra['bio']) && (string)$extra['bio'] !== '' ? e((string)$extra['bio']) : null,
        'followersCount'   => (int)($extra['followers_count'] ?? 0),
        'followingCount'   => (int)($extra['following_count'] ?? 0),
        'likesCount'       => (int)($extra['likes_count'] ?? 0),
        'postsCount'       => (int)($extra['posts_count'] ?? 0),
        'avatarUrl'        => avatar_public_url(isset($extra['avatar_path']) ? (string)$extra['avatar_path'] : null),
    ];
}

/** +905321234567 -> +90532*****67 (owner's own view). */
function mask_phone_for_owner(string $phone): string
{
    $n = strlen($phone);
    if ($n <= 8) {
        return str_repeat('*', $n);
    }
    return substr($phone, 0, 6) . str_repeat('*', $n - 8) . substr($phone, -2);
}

if (!function_exists('e')) {
    /** HTML-escape fallback for CLI tests (the bootstrap defines the real one). */
    function e(string $value): string
    {
        return htmlspecialchars($value, ENT_QUOTES | ENT_SUBSTITUTE, 'UTF-8');
    }
}
