// Writes legal/<slug>.html (repo root = web root) from the app's legal texts
// so the store listing URLs and the in-app pages never diverge.
//
// Run from flutter_app/:  dart run tool/legal/gen_legal_html.dart
import 'dart:io';

import 'package:ustanomi_flutter/features/legal/legal_texts.dart';

String esc(String s) => s
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

String page(LegalDoc d) {
  final StringBuffer b = StringBuffer()
    ..writeln('<!doctype html>')
    ..writeln('<html lang="tr">')
    ..writeln('<head>')
    ..writeln('<meta charset="utf-8">')
    ..writeln(
        '<meta name="viewport" content="width=device-width, initial-scale=1">')
    ..writeln('<title>${esc(d.title)} · Ustanomi</title>')
    ..writeln('<meta name="robots" content="index,follow">')
    ..writeln('<link rel="stylesheet" href="legal.css">')
    ..writeln('</head>')
    ..writeln('<body>')
    ..writeln('<main>')
    ..writeln('<nav><a href="/">Ustanomi</a>');
  for (final LegalDoc o in kLegalDocs) {
    b.writeln(o.slug == d.slug
        ? '<span aria-current="page">${esc(o.title)}</span>'
        : '<a href="${o.slug}.html">${esc(o.title)}</a>');
  }
  b
    ..writeln('</nav>')
    ..writeln('<h1>${esc(d.title)}</h1>')
    ..writeln('<p class="intro">${esc(d.intro)}</p>');
  for (final LegalSection s in d.sections) {
    b.writeln('<h2>${esc(s.heading)}</h2>');
    for (final String p in s.body.split('\n\n')) {
      b.writeln('<p>${esc(p)}</p>');
    }
  }
  b
    ..writeln('<footer>Bu sayfa uygulamadaki metinden üretilir; '
        'değişiklikler <code>flutter_app/lib/features/legal/legal_texts.dart</code> '
        'üzerinden yapılır.</footer>')
    ..writeln('</main>')
    ..writeln('</body>')
    ..writeln('</html>');
  return b.toString();
}

const String css = '''
:root{color-scheme:dark;--bg:#0A0F1D;--surface:#111A2E;--text:#F8FAFC;--muted:#94A3B8;--amber:#F59E0B}
*{box-sizing:border-box}
body{margin:0;background:var(--bg);color:var(--text);font:16px/1.6 system-ui,-apple-system,Segoe UI,Roboto,sans-serif}
main{max-width:760px;margin:0 auto;padding:32px 20px 64px}
nav{display:flex;flex-wrap:wrap;gap:8px 16px;font-size:14px;margin-bottom:24px}
nav a{color:var(--muted);text-decoration:none}
nav a:first-child{color:var(--amber);font-weight:700}
nav a:hover{color:var(--text)}
nav span{color:var(--text);font-weight:600}
h1{font-size:28px;margin:0 0 8px}
h2{font-size:18px;margin:28px 0 6px}
.intro{color:var(--muted)}
footer{margin-top:48px;padding-top:16px;border-top:1px solid #1E2D4A;color:var(--muted);font-size:13px}
code{background:var(--surface);padding:1px 6px;border-radius:6px}
''';

void main(List<String> args) {
  final Directory out = Directory(args.isNotEmpty ? args.first : '../legal');
  out.createSync(recursive: true);
  for (final LegalDoc d in kLegalDocs) {
    File('${out.path}/${d.slug}.html').writeAsStringSync(page(d));
    stdout.writeln('wrote ${out.path}/${d.slug}.html');
  }
  File('${out.path}/legal.css').writeAsStringSync(css);
}
