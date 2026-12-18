import assert from "node:assert/strict";
import { describe, it } from "node:test";
import {
	EMPTY_LIVE_DATA,
	LIVE_SOURCES,
	loadLiveData,
	mapAdmin,
	mapAudit,
	mapDeletionRequest,
	mapDispute,
	mapDisputeDecision,
	mapEscrow,
	mapKyc,
	mapLatePayment,
	mapSealedBid,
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
			phone_otp_verified: 1,
			verified_badge: 1,
			efatura_badge: false,
			is_active: "1",
			is_suspended: 0,
			deletion_requested_at: null,
		});
		assert.equal(u.id, 7);
		assert.equal(u.fullName, "Ali Usta");
		assert.equal(u.hasPhone, true);
		assert.equal(u.phoneOtpVerified, true);
		assert.equal(u.verified, true);
		assert.equal(u.efatura, false);
		assert.equal(u.isSuspended, false);
		assert.deepEqual(u.escrowStates, []);
		// Counters come only from the list query; missing means 0.
		assert.equal(u.followers, 0);
		assert.equal(u.posts, 0);
		const c = mapUser({
			id: 8,
			followers_count: "1280",
			posts_count: 34,
			has_phone: false,
			phone: "",
		});
		assert.equal(c.followers, 1280);
		assert.equal(c.posts, 34);
		assert.equal(c.hasPhone, false);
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
		assert.equal(e.reviewRequestedAt, null);
		assert.equal(e.visitLabel, null);
		assert.equal(e.collectedKurus, null);
		const pending = mapEscrow({
			tx_status: "AMOUNT_REVIEW",
			amount_source: "UNEXPLAINED_EXCESS",
			collected_kurus: "50001",
		});
		assert.equal(pending.amountReview, true);
		assert.equal(pending.collectedKurus, 50001);
		assert.equal(pending.amountLabel, "Doğrulanamayan fazla");
		assert.equal(pending.installmentFeeKurus, null);
		assert.equal(
			mapEscrow({ installment_fee_kurus: 0 }).installmentFeeKurus,
			0,
		);
		assert.equal(
			mapEscrow({ visit_issue: "PRO_ABSENT" }).visitLabel,
			"Usta gelmedi · tam iade",
		);
		assert.equal(
			mapEscrow({ review_requested_at: "2026-12-15 10:00:00" })
				.reviewRequestedAt,
			"2026-12-15 10:00:00",
		);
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

	it("maps sealed bids opened on demand", () => {
		const b = mapSealedBid({
			proforma_ref_code: "PRF-1",
			supplier_company_title: "Anadolu OEM",
			grand_total_kurus: "1780000",
			supplier_net_share_kurus: "1566400",
			escrow_pool_fee_kurus: "213600",
			warranty_months: 12,
			delivery_days: "3",
			status: "SUBMITTED",
		});
		assert.equal(b.grandTotalKurus, 1780000);
		assert.equal(b.supplierNetKurus + b.poolFeeKurus, b.grandTotalKurus);
		assert.equal(b.deliveryDays, 3);
	});

	it("maps admin accounts with last sign-in and linked app account", () => {
		const a = mapAdmin({
			id: "3",
			full_name: "Zeynep",
			email: "z@ustanomi.com",
			role: "FINANCE",
			is_active: 1,
			totp_enabled: 1,
			linked_user_id: "42",
			last_login_at: "2026-12-01 08:00:00",
		});
		assert.equal(a.linkedUserId, 42);
		assert.equal(a.lastLoginAt, "2026-12-01 08:00:00");
		assert.equal(a.isActive, true);
		assert.equal(mapAdmin({ id: 4, linked_user_id: null }).linkedUserId, null);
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

	it("carries the case, files, job rate and open approval of a dispute", () => {
		const d = mapDispute({
			id: 4,
			total_kurus: 120000,
			fee_bps: 1500,
			suggestion: { decision: "FULL_REFUND_TO_CUSTOMER" },
			evidence: {
				documents: [
					{
						id: 9,
						doc_category: "DAMAGE_REPORT",
						detected_mime: "image/jpeg",
						created_at: "2026-12-01 10:00:00",
					},
				],
			},
			case: {
				reason_label: "Hasar oluştu",
				description: "Duvar çatladı",
				pro_reply: null,
				disputed_at: "2026-12-01 09:00:00",
			},
			open_approval_id: 77,
		});
		assert.equal(d.feeBps, 1500);
		assert.equal(d.suggestedDecision, "FULL_REFUND_TO_CUSTOMER");
		assert.deepEqual(d.documents, [
			{
				id: 9,
				category: "DAMAGE_REPORT",
				mime: "image/jpeg",
				createdAt: "2026-12-01 10:00:00",
			},
		]);
		assert.equal(d.caseInfo.reasonLabel, "Hasar oluştu");
		assert.equal(d.caseInfo.proReply, null);
		assert.equal(d.openApprovalId, 77);
		const old = mapDispute({ id: 5, total_kurus: 1 });
		assert.equal(old.feeBps, null);
		assert.equal(old.caseInfo, null);
		assert.equal(old.openApprovalId, null);
		assert.deepEqual(old.documents, []);
	});

	it("maps executed dispute decisions for the history table", () => {
		const h = mapDisputeDecision({
			service_request_id: "12",
			total_kurus: "300000",
			suggested_decision: "PARTIAL_SETTLEMENT",
			final_decision: "FULL_REFUND_TO_CUSTOMER",
			customer_refund_kurus: "300000",
			pro_payout_kurus: "0",
			platform_fee_kurus: "0",
			reason: "Kanıt yok",
			decided_by: "Finans",
			created_at: "2026-12-01 12:00:00",
		});
		assert.equal(h.requestId, 12);
		assert.equal(
			h.customerRefundKurus + h.proPayoutKurus + h.platformFeeKurus,
			h.totalKurus,
		);
		assert.equal(h.finalDecision, "FULL_REFUND_TO_CUSTOMER");
		assert.ok(Array.isArray(EMPTY_LIVE_DATA.disputeDecisions));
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

	it("covers all 13 data modules of the console", () => {
		assert.equal(LIVE_SOURCES.length, 13); // escrow and live each fill two keys; + crashes, feed stats
		assert.equal(Object.keys(EMPTY_LIVE_DATA).length, 22);
		assert.deepEqual(EMPTY_LIVE_DATA.openChargebacks, []);
	});
});
