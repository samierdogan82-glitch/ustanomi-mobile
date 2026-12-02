import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
	EMPTY_LIVE_DATA,
	LIVE_SOURCES,
	loadLiveData,
	mapAudit,
	mapDeletionRequest,
	mapDispute,
	mapEscrow,
	mapKyc,
	mapLatePayment,
	mapStream,
	mapUser,
} from "../admin/admin-live-data.js";

describe("admin live data mappers", () => {
	it("maps users.php rows (booleans arrive as true/false or 0/1)", () => {
		const u = mapUser({
			id: "7",
			full_name: "Ali Usta",
			email: "a***@x.com",
			phone: "+90 5** *** ** 12",
			role: "MASTER",
			verified_badge: 1,
			efatura_badge: false,
			is_active: "1",
			is_suspended: 0,
			deletion_requested_at: null,
		});
		assert.equal(u.id, 7);
		assert.equal(u.fullName, "Ali Usta");
		assert.equal(u.verified, true);
		assert.equal(u.efatura, false);
		assert.equal(u.isSuspended, false);
		assert.deepEqual(u.escrowStates, []);
		// Counters come only from the list query; missing means 0.
		assert.equal(u.followers, 0);
		assert.equal(u.posts, 0);
		const c = mapUser({ id: 8, followers_count: "1280", posts_count: 34 });
		assert.equal(c.followers, 1280);
		assert.equal(c.posts, 34);
	});

	it("maps kyc, escrow, streams and audit rows", () => {
		assert.equal(
			mapKyc({ id: 3, full_name: "X", status: "PENDING_REVIEW" }).status,
			"PENDING_REVIEW",
		);
		const e = mapEscrow({
			id: 1,
			request_code: "UST-1",
			total_kurus: 150000,
			released_milestones: 1,
			master_id: null,
		});
		assert.equal(e.totalKurus, 150000);
		assert.equal(e.masterId, null);
		const s = mapStream({
			id: 9,
			stream_code: "LV-9",
			total_gift_coins: "40",
			creator_net_earned_kurus: 1700,
			stream_status: "LIVE",
		});
		assert.equal(s.totalCoins, 40);
		assert.equal(s.status, "LIVE");
		assert.equal(
			mapAudit({ id: 5, admin_role: "FINANCE", ip_address: "1.2.3.4" }).ip,
			"1.2.3.4",
		);
	});

	it("keeps the server's deletion verdict for the KVKK queue", () => {
		const q = mapDeletionRequest({
			id: "8",
			full_name: "Ayşe K.",
			deletion_requested_at: "2026-12-01 09:00:00",
			blocked_by_escrow: true,
			blocked_reason: "UNPAID_EARNINGS_BLOCK_DELETION",
		});
		assert.equal(q.id, 8);
		assert.equal(q.blockedReason, "UNPAID_EARNINGS_BLOCK_DELETION");
		assert.equal(
			mapDeletionRequest({ id: 9, blocked_by_escrow: false }).blockedReason,
			null,
		);
		assert.equal(
			mapDeletionRequest({ id: 10, blocked_by_escrow: 1 }).blockedReason,
			"ACTIVE_ESCROW_BLOCKS_DELETION",
		);
		assert.ok(Array.isArray(EMPTY_LIVE_DATA.deletionQueue));
	});

	it("maps late payments waiting for a refund", () => {
		const p = mapLatePayment({
			id: "7",
			provider: "PAYTR",
			provider_reference: "UST-TX-1",
			amount_cents: "165000",
			late_paid_amount_cents: "171000",
			late_paid_at: "2026-12-01 21:14:00",
			service_request_id: "512",
		});
		assert.equal(p.amountKurus, 171000); // what was actually charged
		assert.equal(p.serviceRequestId, 512);
		assert.equal(
			mapLatePayment({ id: 8, amount_cents: 5000 }).amountKurus,
			5000,
		);
		assert.ok(Array.isArray(EMPTY_LIVE_DATA.latePayments));
	});

	it("turns dispute evidence into the flags the UI reads", () => {
		const d = mapDispute({
			id: 2,
			total_kurus: 90000,
			evidence: {
				wet_signature: true,
				cargo_waybill: false,
				before_photo: true,
				after_photo: true,
			},
		});
		assert.deepEqual(d.evidence, {
			wetSignature: true,
			cargoWaybill: false,
			beforePhoto: true,
			afterPhoto: true,
		});
	});
});

describe("loadLiveData", () => {
	const fakeApi =
		(failing = new Set()) =>
		async (module, opts = {}) => {
			if (failing.has(module)) throw new Error("HTTP 500");
			const action = opts.query?.action;
			if (module === "dashboard")
				return { kpis: { pending_kyc: 2 }, series: [] };
			if (module === "finance")
				return action === "payouts" ? { payable: [] } : { attention: [] };
			if (module === "users") return { rows: [{ id: 1, full_name: "Ayşe" }] };
			return { rows: [] };
		};

	it("loads every permitted module and never falls back to sample data", async () => {
		const { data, errors } = await loadLiveData(
			fakeApi(),
			() => true,
			EMPTY_LIVE_DATA,
		);
		assert.deepEqual(errors, []);
		assert.equal(data.users[0].fullName, "Ayşe");
		assert.equal(data.kpis.pending_kyc, 2);
		for (const key of Object.keys(EMPTY_LIVE_DATA)) assert.ok(key in data, key);
	});

	it("skips modules without permission", async () => {
		const { data } = await loadLiveData(
			fakeApi(),
			(p) => p !== "users.view",
			EMPTY_LIVE_DATA,
		);
		assert.deepEqual(data.users, []);
	});

	it("reports a failing module without blanking the others", async () => {
		const { data, errors } = await loadLiveData(
			fakeApi(new Set(["kyc"])),
			() => true,
			EMPTY_LIVE_DATA,
		);
		assert.equal(errors.length, 1);
		assert.match(errors[0], /kyc\.view/);
		assert.equal(data.users.length, 1);
		assert.deepEqual(data.kyc, []);
	});

	it("covers all 12 data modules of the console", () => {
		assert.equal(LIVE_SOURCES.length, 12); // escrow and live each fill two keys; + crashes
		assert.equal(Object.keys(EMPTY_LIVE_DATA).length, 19); // + finance batches, crashes
	});
});
