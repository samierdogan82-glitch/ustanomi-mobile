import assert from "node:assert/strict";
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
});
