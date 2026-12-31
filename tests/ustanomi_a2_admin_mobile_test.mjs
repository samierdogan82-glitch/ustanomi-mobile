import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const loginHtml = fs.readFileSync(path.join(root, "admin/login.html"), "utf8");
const indexHtml = fs.readFileSync(path.join(root, "admin/index.html"), "utf8");
const css = fs.readFileSync(path.join(root, "admin/admin.css"), "utf8");

describe("A2 admin mobile/viewport hardening and accessibility contracts", () => {
	it("enables viewport-fit=cover, skip links, and landmark/dialog labeling", () => {
		for (const [name, html] of [
			["admin/login.html", loginHtml],
			["admin/index.html", indexHtml],
		]) {
			assert.match(
				html,
				/<meta\s+name="viewport"\s+content="[^"]*viewport-fit=cover[^"]*"/,
				`${name} missing viewport-fit=cover`,
			);
			assert.equal(
				html.includes('class="skip-link"'),
				true,
				`${name} missing skip-link`,
			);
		}
		assert.equal(indexHtml.includes('id="main-content"'), true);
		assert.equal(indexHtml.includes('aria-labelledby="modal-title"'), true);
		assert.equal(indexHtml.includes('aria-label="Ad veya e-posta ara"'), true);
		assert.equal(
			indexHtml.includes('id="paytr-report-day" class="input"'),
			true,
		);
		assert.equal(loginHtml.includes('id="login-main"'), true);
		assert.equal(loginHtml.includes('autocomplete="one-time-code"'), true);
	});

	it("preserves admin login API contract untouched", () => {
		assert.equal(loginHtml.includes("../api/admin/auth.php"), true);
		assert.match(loginHtml, /action:\s*"login"/);
		assert.match(loginHtml, /action:\s*"totp"/);
	});

	it("replaces vh with dvh, enforces 16px inputs, safe-area insets, 44px targets, focus rings, and reduced motion", () => {
		assert.equal(
			/\b\d+vh\b/.test(css),
			false,
			"legacy vh units must not remain in admin.css",
		);
		assert.equal(css.includes("100dvh"), true);
		assert.equal(css.includes("88dvh"), true);
		assert.equal(css.includes("92dvh"), true);
		assert.equal(css.includes("env(safe-area-inset-top)"), true);
		assert.equal(css.includes("env(safe-area-inset-bottom)"), true);
		assert.equal(css.includes("touch-action: manipulation"), true);
		assert.equal(css.includes("min-height: 44px"), true);
		assert.match(
			css,
			/input,\s*select,\s*textarea\s*\{[^}]*font-size:\s*16px;/,
		);
		assert.equal(css.includes(":focus-visible"), true);
		assert.equal(css.includes("@media (prefers-reduced-motion: reduce)"), true);
		assert.equal(css.includes("--navy: #0a0f1d;"), true);
		assert.equal(css.includes("--accent: #f59e0b;"), true);
	});
});
