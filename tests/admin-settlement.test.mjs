import assert from "node:assert/strict";
import { test } from "node:test";
import { mapBatch, mapPayable } from "../admin/admin-live-data.js";
import {
	financeForm,
	readTl,
	settlementRows,
} from "../admin/admin-settlement.js";

test("TL values stay exact and reject invalid decimal input", () => {
	assert.equal(readTl("2.5"), 250);
	assert.equal(readTl(" 2154,17 "), 215417);
	assert.equal(readTl("0"), 0);
	for (const bad of ["", "1,500.00", "0.005", "1e3", "-1", "12x"])
		assert.throws(() => readTl(bad));
});
test("unknown bank amount cannot be mistaken for the pre-tax share", () => {
	assert.equal(mapPayable({ pro_net_kurus: "220000" }).bankNetKurus, null);
	assert.equal(mapBatch({ bank_net_kurus: "215417" }).bankNetKurus, 215417);
	const rows = settlementRows({
		tax_status: "EXEMPT",
		exemption_reason: "Test",
		rate_bps: 0,
		provider_fee_kurus: 2500,
		platform_fee_kurus: 30000,
		vat_kurus: 41667,
		base_kurus: 208333,
		withheld_kurus: 0,
		bank_net_kurus: 217500,
	});
	assert.ok(
		rows.some(
			([label, value]) => label === "Banka neti" && value === "2.175,00 ₺",
		),
	);
	assert.ok(
		rows.some(
			([label, value]) => label === "İstisna gerekçesi" && value === "Test",
		),
	);
});
test("settlement and card dispute actions follow the bank result and case owner", () => {
	const job = { status: "RELEASED_TO_MASTER" };
	assert.match(financeForm(job, 1), /accountant_ref/);
	assert.match(financeForm({ status: "HELD" }, 1), /open_chargeback/);
	assert.match(financeForm(job, 1), /open_chargeback/);
	job.settlement = {};
	assert.match(financeForm(job, 1), /open_chargeback/);
	job.batch_status = "PAID";
	assert.match(financeForm(job, 1), /open_chargeback/);
	job.chargeback = { status: "OPEN", owner_id: 2 };
	assert.equal(financeForm(job, 1), "");
	assert.match(financeForm(job, 2), /close_chargeback/);
	job.chargeback.status = "DEBITED";
	assert.equal(financeForm(job, 2), "");
});
