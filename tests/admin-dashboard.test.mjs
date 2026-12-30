import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import { ADMIN_ROLE_LABELS, buildAdminTodo } from "../admin/admin-domain.js";

const root = path.join(path.dirname(fileURLToPath(import.meta.url)), "..");

const data = {
	disputes: [{ id: 1 }, { id: 2 }],
	dualApprovals: [{ status: "PENDING" }, { status: "EXECUTED" }],
	users: [{ deletionRequestedAt: "2026-12-01 10:00:00" }, {}],
	kyc: [{ status: "PENDING_REVIEW" }, { status: "APPROVED" }],
	moderation: [{ status: "OPEN" }, { status: "OPEN" }, { status: "CLOSED" }],
};

describe("dashboard: what is waiting", () => {
	it("counts only what still needs a decision, money and KVKK first", () => {
		const todo = buildAdminTodo(data);
		assert.deepEqual(
			todo.map((t) => [t.view, t.count, t.urgent]),
			[
				["disputes", 2, true],
				["escrow", 1, true],
				["users", 1, true],
				["kyc", 1, false],
				["moderation", 2, false],
			],
		);
	});

	it("leaves out empty queues and the ones the role cannot open", () => {
		assert.deepEqual(buildAdminTodo({}), []);
		const support = buildAdminTodo(data, (view) => view === "users");
		assert.deepEqual(
			support.map((t) => t.view),
			["users"],
		);
	});

	it("every role has a Turkish label", () => {
		for (const role of ["SUPER_ADMIN", "FINANCE", "MODERATOR", "SUPPORT"])
			assert.ok(ADMIN_ROLE_LABELS[role], role);
	});

	it("the panel wears the brand: navy sidebar, amber primary action", () => {
		const css = fs.readFileSync(path.join(root, "admin/admin.css"), "utf8");
		assert.match(css, /--navy: #0a0f1d;/);
		assert.match(css, /\.sidebar \{\s*background: var\(--navy\);/);
		assert.match(
			css,
			/\.btn-primary \{\s*background: var\(--accent\);\s*border-color: var\(--accent\);\s*color: var\(--accent-ink\);/,
		);
	});
});
