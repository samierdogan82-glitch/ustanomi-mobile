import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");
const app = fs.readFileSync(path.join(root, "admin/admin-app.js"), "utf8");
const domain = fs.readFileSync(
	path.join(root, "admin/admin-domain.js"),
	"utf8",
);

describe("admin-app.js imports", () => {
	it("parses as a module (no duplicate declarations)", () => {
		// Regression: two branches each added ADMIN_ROLE_LABELS (one imported,
		// one local); git merged them cleanly and the panel stopped loading.
		const r = spawnSync(
			process.execPath,
			["--input-type=module", "--check"],
			{ input: app, encoding: "utf8" },
		);
		assert.equal(r.status, 0, r.stderr);
	});

	it("imports every admin-domain function it calls", () => {
		// Regression: resolveModerationDecision was called but never imported,
		// so every moderation decision threw a ReferenceError in the browser.
		const exported = [...domain.matchAll(/^export function (\w+)/gm)].map(
			(m) => m[1],
		);
		const importBlock =
			app.match(/import\s*\{([^}]*)\}\s*from\s*"\.\/admin-domain\.js"/)?.[1] ??
			"";
		const imported = new Set(importBlock.split(",").map((s) => s.trim()));
		const missing = exported.filter(
			(name) => new RegExp(`\\b${name}\\(`).test(app) && !imported.has(name),
		);
		assert.deepEqual(missing, []);
	});

	it("moderation decisions go through the admin API outside preview", () => {
		assert.match(app, /adminApi\("moderation", \{\s*method: "POST"/);
		assert.match(app, /"X-Admin-CSRF": state\.csrf/);
	});
	it("sealed bids are loaded per tender, only with tenders.view_sealed", () => {
		// Regression: bids were never requested, so every tender looked empty.
		assert.match(
			app,
			/adminApi\("tenders", \{\s*query: \{ action: "bids", tender_id: t\.id \}/,
		);
		assert.match(
			app,
			/async function openSealedBids\(t\) \{\s*if \(!hasPerm\("tenders\.view_sealed"\)\)/,
		);
	});

	it("the admins page can create, change role, (de)activate and reset 2FA", () => {
		// Regression: "Yeni Yönetici Ekle" had no handler at all.
		assert.match(
			app,
			/getElementById\("new-admin-btn"\)\s*\.addEventListener\("click", openNewAdmin\)/,
		);
		for (const action of [
			"create",
			"set_role",
			"deactivate",
			"activate",
			"reset_totp",
		]) {
			assert.match(app, new RegExp(`"${action}"`), action);
		}
		// Every change asks for a reason (the server requires one too).
		assert.match(
			app,
			/async function adminsAction\(body, reasonTitle\) \{\s*const reason = await askReason\(reasonTitle\);/,
		);
		// The TOTP secret is shown once, never kept in state.
		assert.doesNotMatch(app, /state\.[a-zA-Z.]*otpauth/);
	});
});
