<?php
declare(strict_types=1);

/**
 * Mask Turkish phone numbers in user-generated text (comments, reviews, bids).
 * Captures `+90`, `0090`, `0(5xx)`, contiguous `05xxxxxxxxx`, spaced/dashed `5xx xxx xx xx`,
 * and Turkish landlines (`02xx`/`03xx`/`04xx`/`0850`) without corrupting dates or prices.
 */
function mask_phone_numbers(string $text): string {
    if ($text === '') {
        return '';
    }
    $pattern = '/(?<!\d)(?:\+?90[\s.\-()]*|(?<!\d)00\s*90[\s.\-()]*|0[\s.\-()]*)?(?:(?<mob>5\d{2})|(?<land>(?:2\d{2}|3\d{2}|4\d{2}|850)))[\s.\-()]*(?<mid>\d{3})[\s.\-]*(?<t1>\d{2})[\s.\-]*(?<t2>\d{2})(?!\d)/u';
    return preg_replace_callback($pattern, static function (array $m): string {
        $full = $m[0];
        $area = $m['mob'] !== '' ? $m['mob'] : $m['land'];
        // Bare landline without +90 / 0090 / leading 0 is only masked if explicitly prefixed;
        // bare 5xx xxx xx xx is always a Turkish GSM number.
        if ($m['mob'] === '' && !preg_match('/^(?:\+|0|90)/u', ltrim($full))) {
            return $full;
        }
        return '0' . $area . $m['mid'] . '****';
    }, $text) ?? '';
}
