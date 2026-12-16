<?php
declare(strict_types=1);

// Payment state codes belong to the API contract. Review only customer-facing copy.
$root = dirname(__DIR__, 2);
$scanned = 0;
foreach (['api' => 'php', 'includes' => 'php', 'flutter_app/lib' => 'dart', 'legal' => 'html'] as $dir => $ext) {
    $files = new RecursiveIteratorIterator(new RecursiveDirectoryIterator("$root/$dir", FilesystemIterator::SKIP_DOTS));
    foreach ($files as $file) {
        if (!$file->isFile() || $file->getExtension() !== $ext) {
            continue;
        }
        $scanned++;
        $source = file_get_contents($file->getPathname());
        if ($ext === 'php') {
            $source = implode("\n", array_map(
                static fn($token) => is_array($token) && in_array($token[0], [T_CONSTANT_ENCAPSED_STRING, T_ENCAPSED_AND_WHITESPACE], true)
                    ? $token[1] : '',
                token_get_all($source)
            ));
        }
        if (preg_match('/havuz/iu', str_replace('HAVUZ_HESAPTA', '', $source))) {
            throw new RuntimeException('Obsolete payment wording in ' . $file->getFilename());
        }
    }
}
echo "PASS payment wording ($scanned files)\n";

$legal = file_get_contents("$root/flutter_app/lib/features/legal/legal_texts.dart");
$copy = "Ödeme, iş onaylanana kadar PayTR'de bekler.";
foreach (['kullanim-kosullari', 'on-bilgilendirme', 'mesafeli-sozlesme'] as $slug) {
    $html = file_get_contents("$root/legal/$slug.html");
    if (!str_contains($html, $copy) || str_contains($html, 'Ödemen iş onaylanana kadar')) {
        throw new RuntimeException("Incorrect PayTR wording in $slug");
    }
    echo "PASS $slug\n";
}
if (!str_contains(str_replace("\\'", "'", $legal), $copy) || str_contains($legal, 'Ödemen iş onaylanana kadar')) {
    throw new RuntimeException('Incorrect in-app legal wording');
}
echo "PASS in-app legal wording\n";
