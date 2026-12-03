import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";
import {
	isReplaySafeAdminAction,
	sendWithIdempotentRetry,
} from "../admin/admin-domain.js";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const read = (rel) => fs.readFileSync(path.join(root, rel), "utf8");

/** A fetch that never got an answer; adminApi marks these with `network`. */
function networkError() {
	const err = new TypeError("Failed to fetch");
	err.network = true;
	return err;
}

/** Counts key generations and records the key of every attempt. */
function harness(outcomes) {
	const keys = [];
	let made = 0;
	return {
		keys,
		made: () => made,
		newKey: () => `key-${++made}`,
		send: async (key) => {
			keys.push(key);
			const next = outcomes.shift();
			if (next instanceof Error) throw next;
			return next;
		},
	};
}

describe("admin money POSTs: one automatic retry with the same key", () => {
	it("only the three endpoints that replay a key are retried", () => {
		assert.equal(isReplaySafeAdminAction("escrow", "request"), true);
		assert.equal(isReplaySafeAdminAction("disputes", "decide"), true);
		assert.equal(isReplaySafeAdminAction("finance", "payout_create"), true);
		// These execute or change state without looking the key up.
		assert.equal(isReplaySafeAdminAction("escrow", "approve"), false);
		assert.equal(
			isReplaySafeAdminAction("disputes", "approve_decision"),
			false,
		);
		assert.equal(isReplaySafeAdminAction("finance", "payout_approve"), false);
		assert.equal(isReplaySafeAdminAction("finance", "payout_mark_paid"), false);
		assert.equal(isReplaySafeAdminAction("users", "suspend"), false);
		assert.equal(isReplaySafeAdminAction("escrow", undefined), false);
	});

	it("a lost answer is retried once, with the very same key", async () => {
		const h = harness([
			networkError(),
			{ success: true, idempotent_replay: true },
		]);
		const out = await sendWithIdempotentRetry({
			module: "escrow",
			action: "request",
			newKey: h.newKey,
			send: h.send,
		});
		assert.deepEqual(out, { success: true, idempotent_replay: true });
		assert.deepEqual(h.keys, ["key-1", "key-1"]);
		assert.equal(h.made(), 1, "the key is made once per action");
	});

	it("a second lost answer is reported, never a third attempt", async () => {
		const h = harness([networkError(), networkError(), { success: true }]);
		await assert.rejects(
			sendWithIdempotentRetry({
				module: "finance",
				action: "payout_create",
				newKey: h.newKey,
				send: h.send,
			}),
			/Failed to fetch/,
		);
		assert.deepEqual(h.keys, ["key-1", "key-1"]);
	});

	it("an answer from the server (4xx/5xx) is never retried", async () => {
		const h = harness([new Error("APPROVAL_ALREADY_OPEN"), { success: true }]);
		await assert.rejects(
			sendWithIdempotentRetry({
				module: "disputes",
				action: "decide",
				newKey: h.newKey,
				send: h.send,
			}),
			/APPROVAL_ALREADY_OPEN/,
		);
		assert.deepEqual(h.keys, ["key-1"]);
	});

	it("other actions are sent once, even when the answer is lost", async () => {
		const h = harness([networkError(), { success: true }]);
		await assert.rejects(
			sendWithIdempotentRetry({
				module: "escrow",
				action: "approve",
				newKey: h.newKey,
				send: h.send,
			}),
			/Failed to fetch/,
		);
		assert.deepEqual(h.keys, ["key-1"]);
	});

	it("the first answer is returned as is when nothing fails", async () => {
		const h = harness([{ success: true, approval_id: 7 }]);
		const out = await sendWithIdempotentRetry({
			module: "escrow",
			action: "request",
			newKey: h.newKey,
			send: h.send,
		});
		assert.deepEqual(out, { success: true, approval_id: 7 });
		assert.deepEqual(h.keys, ["key-1"]);
	});
});

describe("admin panel wiring", () => {
	const app = read("admin/admin-app.js");

	it("adminApi takes the caller's key and marks lost answers", () => {
		assert.match(app, /"Idempotency-Key": idemKey \?\? crypto\.randomUUID\(\)/);
		assert.match(app, /err\.network = true;/);
	});

	it("performAdminAction sends through the retry helper", () => {
		const fn = app.slice(app.indexOf("async function performAdminAction"));
		const body = fn.slice(0, fn.indexOf("\nfunction "));
		assert.match(body, /sendWithIdempotentRetry\(\{/);
		assert.match(body, /action: body\?\.action/);
		assert.match(body, /idemKey/);
	});

	it("the server replays a repeated key on exactly those three endpoints", () => {
		for (const [file, table] of [
			["api/admin/escrow.php", "admin_dual_approvals"],
			["api/admin/disputes.php", "admin_dual_approvals"],
			["api/admin/finance.php", "payout_batches"],
		]) {
			const php = read(file);
			assert.ok(
				php.includes(`FROM ${table} WHERE idempotency_key = :k LIMIT 1`),
				`${file} looks the key up`,
			);
			assert.ok(
				php.includes("'idempotent_replay' => true"),
				`${file} answers a repeat as a replay`,
			);
		}
	});
});
