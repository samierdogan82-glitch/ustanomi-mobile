import assert from "node:assert/strict";
import fs from "node:fs";
import { describe, it } from "node:test";
import {
	BUSINESS_DECISIONS,
	BUSINESS_STATUS_LABELS,
	buildBusinessDecision,
} from "../admin/admin-domain.js";
import { mapBusiness } from "../admin/admin-live-data.js";

describe("admin: business profiles", () => {
	it("maps api/admin/business.php rows; decisions come from the server", () => {
		const b = mapBusiness({
			user_id: "12",
			legal_name: "Örnek Ltd. Şti.",
			brand_mark: "örnek | MARKA",
			brand_mark_approved: 0,
			categories: ["TEA_BOILER"],
			status: "PENDING",
			version: "3",
			decisions: ["verify", "needs_info", "reject"],
		});
		assert.equal(b.userId, 12);
		assert.equal(b.brandMarkApproved, false);
		assert.equal(b.version, 3);
		assert.deepEqual(b.decisions, ["verify", "needs_info", "reject"]);
	});

	it("builds a decision with the version the admin saw; never a status", () => {
		const row = { userId: 12, version: 3 };
		const ok = buildBusinessDecision(row, "verify");
		assert.deepEqual(ok.body, {
			action: "decide",
			id: 12,
			decision: "verify",
			version: 3,
		});
		assert.equal("status" in ok.body || "verified" in ok.body, false);
		assert.equal(
			buildBusinessDecision(row, "reject", "kısa").error,
			"REASON_REQUIRED",
		);
		assert.equal(
			buildBusinessDecision(row, "reject", "Belgeler okunamıyor.").body.reason,
			"Belgeler okunamıyor.",
		);
		assert.equal(buildBusinessDecision(row, "verified").valid, false);
	});

	it("labels match the server's statuses and decisions", () => {
		const php = fs.readFileSync(
			new URL("../includes/business_profile.php", import.meta.url),
			"utf8",
		);
		for (const s of Object.keys(BUSINESS_STATUS_LABELS))
			assert.ok(php.includes(`'${s}'`), s);
		for (const d of Object.keys(BUSINESS_DECISIONS).filter(
			(d) => !d.endsWith("_brand"),
		))
			assert.ok(php.includes(`'${d}'`), d);
	});

	it("the view escapes server text and is gated by business.view", () => {
		const html = fs.readFileSync(
			new URL("../admin/index.html", import.meta.url),
			"utf8",
		);
		assert.ok(html.includes('data-view="business" data-perm="business.view"'));
		const app = fs.readFileSync(
			new URL("../admin/admin-app.js", import.meta.url),
			"utf8",
		);
		// textContent assignments are safe as they are; HTML templates must esc().
		const view = app
			.slice(app.indexOf("function renderBusiness"))
			.split(/\r?\n/)
			.filter(
				(l, i, all) =>
					!l.includes("textContent") &&
					!(all[i - 1] ?? "").includes("textContent"),
			)
			.join("\n");
		assert.ok(view.includes("esc(r.legalName)"));
		assert.ok(!/\$\{r\.(legalName|brandMark|ownerName)\}/.test(view));
	});
});
