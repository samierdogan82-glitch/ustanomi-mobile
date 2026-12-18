<?php
declare(strict_types=1);

/**
 * End-to-end check of story highlights over real HTTP against an isolated
 * LOCAL MySQL database (docs/LOCAL_E2E.md). Not part of tests/php (needs a
 * running server); run by hand:
 *
 *   E2E_BASE=http://127.0.0.1:8090 E2E_PHONES=<4 review phones> E2E_OTP=<code>
 *   DB_NAME=ustanomi_e2e php tests/e2e/story_highlights_http.php
 *
 * The server must run with the same USTANOMI_REVIEW_PHONES/OTP. Refuses to
 * run unless the database is on loopback (3307 or isolated.py disposable profile).
 */

require_once __DIR__ . '/../../includes/pdo-security-bootstrap.php';
load_env_file(getenv('USTANOMI_ENV_FILE') ?: null);

$isolated = getenv('USTANOMI_ENV') === 'test' && getenv('DB_USER') === 'pilot'
    && preg_match('/^ustanomi_e2e_[a-f0-9]{10}$/D', (string)getenv('DB_NAME'));
if (getenv('DB_HOST') !== '127.0.0.1' || (!$isolated && getenv('DB_PORT') !== '3307')
    || !str_starts_with((string)getenv('DB_NAME'), 'ustanomi_e2e')) {
    fwrite(STDERR, "refuse: only the isolated local e2e database\n");
    exit(2);
}
$base   = rtrim((string)getenv('E2E_BASE'), '/');
$phones = array_values(array_filter(array_map('trim', explode(',', (string)getenv('E2E_PHONES')))));
$otp    = (string)getenv('E2E_OTP');
if (!preg_match('#^http://127\.0\.0\.1:\d+$#', $base) || count($phones) < 4 || $otp === '') {
    fwrite(STDERR, "need E2E_BASE (local), 4 E2E_PHONES, E2E_OTP\n");
    exit(2);
}
$pdo = db();

$pass = 0;
$fail = 0;
function check(string $name, bool $ok, string $extra = ''): void
{
    global $pass, $fail;
    $ok ? $pass++ : $fail++;
    echo ($ok ? 'PASS ' : 'FAIL ') . $name . ($ok || $extra === '' ? '' : "  -> $extra") . "\n";
}

/** A browser-like client: own cookie jar and CSRF token. */
final class Client
{
    private string $jar;
    private ?string $csrf = null;
    public int $id = 0;

    public function __construct(private string $base)
    {
        $this->jar = tempnam(getenv('E2E_TMP') ?: sys_get_temp_dir(), 'e2e') ?: throw new RuntimeException('tmp');
    }

    /** @return array{0:int,1:mixed,2:string} status, decoded json, raw body */
    public function req(string $method, string $path, ?array $json = null, ?array $multipart = null): array
    {
        $ch = curl_init($this->base . $path);
        $headers = [];
        if ($this->csrf !== null) {
            $headers[] = 'X-CSRF-Token: ' . $this->csrf;
        }
        if ($json !== null) {
            $headers[] = 'Content-Type: application/json';
            curl_setopt($ch, CURLOPT_POSTFIELDS, json_encode($json));
        } elseif ($multipart !== null) {
            curl_setopt($ch, CURLOPT_POSTFIELDS, $multipart);
        }
        curl_setopt_array($ch, [
            CURLOPT_CUSTOMREQUEST  => $method,
            CURLOPT_RETURNTRANSFER => true,
            CURLOPT_COOKIEJAR      => $this->jar,
            CURLOPT_COOKIEFILE     => $this->jar,
            CURLOPT_HTTPHEADER     => $headers,
            CURLOPT_TIMEOUT        => 30,
        ]);
        $body = (string)curl_exec($ch);
        $code = (int)curl_getinfo($ch, CURLINFO_RESPONSE_CODE);
        curl_close($ch);
        return [$code, json_decode($body, true), $body];
    }

    public function login(string $phone, string $otp): void
    {
        [, $j] = $this->req('GET', '/api/csrf.php');
        $this->csrf = (string)($j['csrf_token'] ?? '');
        [$c1] = $this->req('POST', '/api/send_otp.php', ['phone' => $phone, 'purpose' => 'login']);
        [$c2, $v] = $this->req('POST', '/api/verify_otp.php', [
            'phone' => $phone, 'otp' => $otp, 'ageConfirmed' => true, 'termsVersion' => USTANOMI_TERMS_VERSION,
        ]);
        if ($c1 !== 200 || $c2 !== 200 || empty($v['verified'])) {
            throw new RuntimeException("login failed ($c1/$c2)");
        }
        [, $fresh] = $this->req('GET', '/api/csrf.php');
        $this->csrf = (string)$fresh['csrf_token'];
        [, $me] = $this->req('GET', '/api/me.php');
        $this->id = (int)($me['user']['id'] ?? $me['id'] ?? 0);
        if ($this->id <= 0) {
            throw new RuntimeException('no user id after login');
        }
    }

    public function stories(string $action, array $q = []): array
    {
        return $this->req('GET', '/api/stories.php?' . http_build_query(['action' => $action] + $q));
    }

    public function post(array $json): array
    {
        return $this->req('POST', '/api/stories.php', $json);
    }
}

require_once __DIR__ . '/../../includes/consent.php';

$jpeg = (getenv('E2E_TMP') ?: sys_get_temp_dir()) . '/e2e_story.jpg';
$im = imagecreatetruecolor(72, 128);
imagefill($im, 0, 0, imagecolorallocate($im, 240, 160, 32));
imagejpeg($im, $jpeg);

/** @return int new story id */
function publish(Client $c, string $audience, string $jpeg): int
{
    [$code, $j, $raw] = $c->req('POST', '/api/stories.php', null, [
        'action' => 'create', 'audience' => $audience, 'caption' => 'e2e',
        'clientRequestId' => bin2hex(random_bytes(8)),
        'media' => new CURLFile($jpeg, 'image/jpeg', 'a.jpg'),
    ]);
    if ($code !== 201 && $code !== 200) {
        throw new RuntimeException("publish $code " . substr($raw, 0, 200));
    }
    return (int)$j['story']['id'];
}

/** The viewer's copy of A's highlight $hid from the list, or null. */
function listed(Client $c, int $owner, int $hid): ?array
{
    [, $j] = $c->stories('highlights', ['userId' => $owner]);
    foreach ($j['highlights'] ?? [] as $h) {
        if ((int)$h['id'] === $hid) {
            return $h;
        }
    }
    return null;
}

/** Story ids a viewer gets when opening highlight $hid (null = 404). */
function opened(Client $c, int $hid): ?array
{
    [$code, $j] = $c->stories('highlight', ['id' => $hid]);
    if ($code !== 200) {
        return null;
    }
    return array_map(static fn(array $s): int => (int)$s['id'], $j['group']['stories'] ?? []);
}

function media_status(Client $c, int $storyId): int
{
    return $c->req('GET', '/api/story_media.php?id=' . $storyId)[0];
}

[$pa, $pb, $pc, $pd] = $phones;
$A = new Client($base); $A->login($pa, $otp);
$B = new Client($base); $B->login($pb, $otp);
$C = new Client($base); $C->login($pc, $otp);
$D = new Client($base); $D->login($pd, $otp);
$pdo->prepare('UPDATE users SET role = "MASTER" WHERE id = :id')->execute([':id' => $A->id]);
echo "users A={$A->id} B={$B->id} C={$C->id} D={$D->id}\n";

// --- setup: B is a close friend, D is not (yet)
check('A adds B to close friends', $A->post(['action' => 'close_friend', 'userId' => $B->id, 'on' => true])[0] === 200);
$s1 = publish($A, 'PUBLIC', $jpeg);
$s2 = publish($A, 'CLOSE_FRIENDS', $jpeg);
$s3 = publish($A, 'PUBLIC', $jpeg);

// --- persistence + idempotent create
$rid = bin2hex(random_bytes(12));
[$c1, $j1] = $A->post(['action' => 'highlight_create', 'title' => 'Banyo & Mutfak İşleri', 'storyIds' => [$s1, $s2], 'coverStoryId' => $s2, 'clientRequestId' => $rid]);
[$c2, $j2] = $A->post(['action' => 'highlight_create', 'title' => 'Banyo & Mutfak İşleri', 'storyIds' => [$s1, $s2], 'coverStoryId' => $s2, 'clientRequestId' => $rid]);
$h1 = (int)($j1['id'] ?? 0);
check('create 201', $c1 === 201 && $h1 > 0, "$c1");
check('retried create returns the same highlight', $c2 === 200 && (int)$j2['id'] === $h1, "$c2 " . json_encode($j2));
$n = $pdo->prepare('SELECT COUNT(*) FROM story_highlights WHERE owner_user_id = :u');
$n->execute([':u' => $A->id]);
check('one row in MySQL after the retry', (int)$n->fetchColumn() === 1);
[, $j] = $A->post(['action' => 'highlight_create', 'title' => 'Sadece özel', 'storyIds' => [$s2]]);
$h2 = (int)$j['id'];

$A2 = new Client($base); $A2->login($pa, $otp); // a fresh session = reload / sign in again
$mine = listed($A2, $A->id, $h1);
check('after a new session: title, count, cover kept', $mine !== null && $mine['title'] === 'Banyo & Mutfak İşleri'
    && (int)$mine['count'] === 2 && (int)$mine['coverStoryId'] === $s2, json_encode($mine));
check('title is not HTML-escaped in JSON', ($mine['title'] ?? '') === 'Banyo & Mutfak İşleri');
$row = $pdo->prepare('SELECT owner_user_id, created_at FROM story_highlights WHERE id = :h');
$row->execute([':h' => $h1]);
$r = $row->fetch();
check('owner and created_at stored', (int)$r['owner_user_id'] === $A->id && $r['created_at'] !== null);
check('items link real pro_stories rows', (int)$pdo->query("SELECT COUNT(*) FROM story_highlight_items i JOIN pro_stories s ON s.id = i.story_id WHERE i.highlight_id = $h1")->fetchColumn() === 2);

// --- close friends + outsiders
$b = listed($B, $A->id, $h1);
check('B (close friend) sees 2, private cover', $b !== null && (int)$b['count'] === 2 && (int)$b['coverStoryId'] === $s2 && $b['coverCloseFriends'] === true, json_encode($b));
check('B opens both', opened($B, $h1) === [$s1, $s2], json_encode(opened($B, $h1)));
check('B gets private media', media_status($B, $s2) === 200);

$c = listed($C, $A->id, $h1);
check('C (outsider) sees 1, public fallback cover', $c !== null && (int)$c['count'] === 1 && (int)$c['coverStoryId'] === $s1 && $c['coverCloseFriends'] === false, json_encode($c));
[, , $rawC] = $C->stories('highlights', ['userId' => $A->id]);
[, , $rawCH] = $C->stories('highlight', ['id' => $h1]);
check('C never receives the private story id or its media URL',
    !str_contains($rawC . $rawCH, 'story_media.php?id=' . $s2) && opened($C, $h1) === [$s1]);
check('C: private-only highlight hidden from the list', listed($C, $A->id, $h2) === null);
check('C: private-only highlight is 404 (no title leak)', opened($C, $h2) === null && !str_contains($C->stories('highlight', ['id' => $h2])[2], 'Sadece'));
check('C: private media refused', media_status($C, $s2) === 404);
check('private file not reachable as a static URL', $C->req('GET', '/uploads/stories_private/x.jpg')[0] === 403);

$A->post(['action' => 'close_friend', 'userId' => $D->id, 'on' => true]);
check('D added later: old private story stays hidden', opened($D, $h1) === [$s1] && media_status($D, $s2) === 404);

$A->post(['action' => 'close_friend', 'userId' => $B->id, 'on' => false]);
check('B removed: next request loses the private story', opened($B, $h1) === [$s1] && media_status($B, $s2) === 404);
check('B removed: private-only highlight gone', listed($B, $A->id, $h2) === null);
$A->post(['action' => 'close_friend', 'userId' => $B->id, 'on' => true]);
check('B back on the list: snapshot member sees it again', opened($B, $h1) === [$s1, $s2]);

// --- 24 hours: rows and files stay (no purge job), highlight still plays
$pdo->prepare('UPDATE pro_stories SET expires_at = UTC_TIMESTAMP() - INTERVAL 1 HOUR, created_at = UTC_TIMESTAMP() - INTERVAL 25 HOUR WHERE id IN (:a, :b)')
    ->execute([':a' => $s1, ':b' => $s2]);
[, $feed] = $C->stories('feed');
$inFeed = false;
foreach ($feed['groups'] ?? [] as $g) {
    foreach ($g['stories'] ?? [] as $s) {
        $inFeed = $inFeed || (int)$s['id'] === $s1;
    }
}
check('expired story left the 24h feed', !$inFeed);
check('expired story still plays from the highlight', opened($C, $h1) === [$s1] && opened($B, $h1) === [$s1, $s2]);
$file = $pdo->query("SELECT media_filename FROM pro_stories WHERE id = $s1")->fetchColumn();
check('highlight plays via gate only', $C->req('GET', '/uploads/stories/' . $file)[0] === 403
    && media_status($C, $s1) === 200);
check('expired private media served only to the member', media_status($B, $s2) === 200 && media_status($C, $s2) === 404);
[, $arch] = $A->stories('archive');
$expired = array_column(array_filter($arch['stories'] ?? [], static fn($s) => (int)$s['id'] === $s1), 'expired');
check('archive lists the expired story as expired', $expired === [true]);

// --- ownership on the server
check('C cannot rename', $C->post(['action' => 'highlight_update', 'id' => $h1, 'title' => 'x'])[0] === 404);
check('C cannot add/remove', $C->post(['action' => 'highlight_items', 'id' => $h1, 'remove' => [$s1]])[0] === 404);
check('C cannot delete', $C->post(['action' => 'highlight_delete', 'id' => $h1])[0] === 404);
check('C cannot put A\'s story in a highlight', $C->post(['action' => 'highlight_create', 'title' => 'x', 'storyIds' => [$s1]])[0] === 404);
check('A cannot add a story that is not his', $A->post(['action' => 'highlight_items', 'id' => $h1, 'add' => [999999]])[0] === 200
    && opened($A, $h1) === [$s1, $s2]);
check('foreign cover refused', $A->post(['action' => 'highlight_update', 'id' => $h1, 'coverStoryId' => $s3])[0] === 400);

// --- items: duplicate add, remove from one highlight only
$A->post(['action' => 'highlight_items', 'id' => $h1, 'add' => [$s3]]);
$A->post(['action' => 'highlight_items', 'id' => $h1, 'add' => [$s3]]);
check('duplicate add stored once', (int)$pdo->query("SELECT COUNT(*) FROM story_highlight_items WHERE highlight_id = $h1 AND story_id = $s3")->fetchColumn() === 1);
$A->post(['action' => 'highlight_items', 'id' => $h2, 'add' => [$s3]]);
$A->post(['action' => 'highlight_items', 'id' => $h1, 'remove' => [$s3]]);
check('remove from one highlight leaves the other', in_array($s3, opened($A, $h2) ?? [], true) && !in_array($s3, opened($A, $h1) ?? [], true));
check('removed story still exists', (string)$pdo->query("SELECT moderation_state FROM pro_stories WHERE id = $s3")->fetchColumn() === 'VISIBLE');
$A->post(['action' => 'highlight_update', 'id' => $h1, 'title' => 'Mutfak']);
check('rename persists', listed($A2, $A->id, $h1)['title'] === 'Mutfak');

// --- story deleted
check('A deletes the private story', $A->post(['action' => 'delete', 'storyId' => $s2])[0] === 200);
check('deleted story gone from the highlight (owner too)', opened($A, $h1) === [$s1] && opened($B, $h1) === [$s1]);
check('deleted story media refused (member and owner)', media_status($B, $s2) === 404 && media_status($A, $s2) === 404);
check('cover falls back to a visible story', (int)listed($B, $A->id, $h1)['coverStoryId'] === $s1);

// --- delete the highlight: stories stay
$A->post(['action' => 'highlight_delete', 'id' => $h2]);
check('deleted highlight is 404', opened($A, $h2) === null);
check('its stories stay', (string)$pdo->query("SELECT moderation_state FROM pro_stories WHERE id = $s3")->fetchColumn() === 'VISIBLE');

// --- block
$C->req('POST', '/api/social.php', ['action' => 'block', 'targetId' => $A->id]);
[, $j] = $C->stories('highlights', ['userId' => $A->id]);
check('blocked: no highlights either way', ($j['highlights'] ?? null) === [] && opened($C, $h1) === null);

// --- account deletion
// D (no longer needed above) becomes the account to delete: keeps logins under the
// send_otp limit of 5 per IP in 5 minutes.
$E = $D;
$pdo->prepare('UPDATE users SET role = "MASTER" WHERE id = :id')->execute([':id' => $E->id]);
$se = publish($E, 'PUBLIC', $jpeg);
[, $j] = $E->post(['action' => 'highlight_create', 'title' => 'Silinecek', 'storyIds' => [$se]]);
$he = (int)$j['id'];
[$dc, , $draw] = $E->req('POST', '/api/delete_account.php', []);
check('account deletion succeeds', $dc === 200, "$dc " . substr($draw, 0, 160));
check('their highlights are removed', (int)$pdo->query("SELECT COUNT(*) FROM story_highlights WHERE owner_user_id = {$E->id}")->fetchColumn() === 0);
check('nobody can open it', opened($B, $he) === null);

echo "\n$pass passed, $fail failed\n";
exit($fail === 0 ? 0 : 1);
