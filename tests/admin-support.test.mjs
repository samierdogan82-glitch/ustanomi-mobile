import assert from "node:assert/strict";
import test from "node:test";
import { bindSupport } from "../admin/admin-support.js";

test("support is restricted and closing requires an explicit confirmation", async (t) => {
	const list = {
		append: (item) => {
			list.item = item;
		},
	};
	const refresh = {};
	const card = {
		hidden: true,
		querySelector: (key) => (key === "button" ? refresh : list),
	};
	const row = {
		id: "6",
		kind: "REWORK",
		title: "Yeniden işçilik",
		job_id: 17,
		reporter: "Usta",
		warranty: "6 ay",
		terms: "<b>test</b>",
		resolution: "Doğrulandı",
	};
	const calls = [];
	const api = async (module, request) => {
		assert.equal(module, "service_support");
		calls.push(request);
		return { rows: calls.length === 1 ? [row] : [] };
	};
	globalThis.document = {
		getElementById: () => card,
		createElement: () => ({
			append(...nodes) {
				this.children = nodes;
			},
		}),
	};
	globalThis.window = { confirm: () => false };
	t.after(() => {
		delete globalThis.document;
		delete globalThis.window;
	});
	bindSupport({ api, allowed: false });
	bindSupport({ api, preview: true, allowed: true });
	assert.equal(calls.length, 0);
	bindSupport({ api, allowed: true, toast: assert.fail });
	await Promise.resolve();
	assert.equal(card.hidden, false);
	const [, terms, close] = list.item.children;
	assert.equal(terms.textContent, "6 ay · <b>test</b>");
	await close.onclick();
	assert.equal(calls.length, 1);
	window.confirm = () => true;
	await close.onclick();
	assert.deepEqual(calls[1], {
		method: "POST",
		body: { caseId: 6, kind: "REWORK", confirmed: true },
	});
	assert.equal(list.textContent, "Açık başvuru yok.");
});
