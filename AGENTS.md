<!-- sovereign-v13-managed -->
# ustanomi-mobile — Native Project Constitution (Sovereign Core v13.0)

- **Stack:** Capacitor
- **Verify Command:** `biome check .`
- **Token Protocol (Zero-Waste):**
  1. Never read `node_modules/`, `vendor/`, `dist/`, `.next/`, `*.lock`, or minified assets.
  2. Before reading any source file >300 lines, call `antigravity-core` `core_code_skeleton` (L2) + `core_impact_radar`, then read only exact `StartLine`–`EndLine` (L0).
  3. Reuse `_mit-kit/CATALOG.md` templates and `core_blueprint_synth` before writing boilerplate; offload repetitive DTO/mock/test/log-summary tasks to `core_local_worker` (Ollama :11434).
- **UST-150 Bağlayıcı Tasarım & Marka Kaynağı (`Ustanomi\USTANOMI_GPT6.3_GELISTIRME`):**
  - Mobil ve web ekranları için `../Ustanomi/USTANOMI_GPT6.3_GELISTIRME/Ustanomi_150_Ekran/Ekran_Dizini.txt` ve `001–150` PNG'leri (yalnız aktif görevdeki ekranlar sırayla okunarak; görsellerdeki cihaz çerçevesi ve sunum notları hariç) bağlayıcıdır. Kendi tasarımını, genel UI kitini veya eski karanlık temayı dayatma.
  - Logo ve uygulama simgesi için yalnız `../Ustanomi/USTANOMI_GPT6.3_GELISTIRME/Ustanomi_Marka/MARKA.md`, `ustanomi-logo.svg`, `ustanomi-logo-acik.svg` ve `ustanomi-simge-aday.svg` kullanılır; eski çatı/oynat simgesi yasaktır.
  - Referans klasörünü (`Ustanomi\USTANOMI_GPT6.3_GELISTIRME`) değiştirme; canlı yayın, sunucu değişikliği, push, anahtar, ödeme ve mevcut API/pilot sınırlarını aşma yasaktır.
- **Engineering & Security Invariants:**
  - Strict types (no `any` / `@ts-ignore`), minimal surgical edits, scope-locked to the request.
  - Enforce input validation (Zod/PDO prepared statements), RBAC/`tenantId` row isolation, CSRF/Anti-IDOR, KVKK log redaction, UTF-8 without BOM for PHP, and zero hardcoded secrets.
  - Run verify gate before claiming done; record root causes in `~/.antigravity/lessons.md` and `core_episodic_memory`.
