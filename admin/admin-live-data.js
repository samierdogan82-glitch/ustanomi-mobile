/**
 * Live data for the admin console: maps api/admin/*.php rows (snake_case)
 * to the camelCase shapes the render functions use. Pure functions, so they
 * can be unit-tested in Node without a browser or server.
 */

const num = (v) => (v === null || v === undefined || v === "" ? 0 : Number(v));
const bool = (v) => v === true || v === 1 || v === "1" || v === "true";

export const mapUser = (r) => ({
	id: num(r.id),
	fullName: r.full_name ?? "",
	email: r.email ?? "",
	phone: r.phone ?? "",
	hasPhone:
		r.has_phone !== undefined
			? Boolean(r.has_phone)
			: String(r.phone ?? "") !== "",
	phoneOtpVerified: bool(r.phone_otp_verified),
	role: r.role ?? "",
	verified: bool(r.verified_badge),
	efatura: bool(r.efatura_badge),
	isActive: bool(r.is_active),
	isSuspended: bool(r.is_suspended),
	suspendedReason: r.suspended_reason ?? null,
	// The list endpoint does not return escrow states; the server refuses
	// deletion with 409 when money is still held, and the UI shows that.
	escrowStates: Array.isArray(r.escrow_states) ? r.escrow_states : [],
	deletionRequestedAt: r.deletion_requested_at ?? null,
	createdAt: r.created_at ?? null,
	followers: num(r.followers_count),
	posts: num(r.posts_count),
});

export const mapKyc = (r) => ({
	id: num(r.id),
	userId: num(r.user_id),
	fullName: r.full_name ?? "",
	role: r.role ?? "",
	tckn: r.tckn ?? "",
	vkn: r.vkn ?? null,
	iban: r.iban ?? "",
	checks: r.checks ?? {},
	status: r.status ?? "",
	documentId: r.document_id ?? null,
	createdAt: r.created_at ?? null,
});

export const mapEscrow = (r) => ({
	id: num(r.id),
	requestCode: r.request_code ?? "",
	title: r.title ?? "",
	customerId: num(r.customer_id),
	masterId: r.master_id === null ? null : num(r.master_id),
	totalKurus: num(r.total_kurus),
	releasedMilestones: num(r.released_milestones),
	escrowStatus: r.escrow_status ?? "",
	reviewRequestedAt: r.review_requested_at ?? null,
	amountReview: r.tx_status === "AMOUNT_REVIEW",
	collectedKurus: r.collected_kurus == null ? null : num(r.collected_kurus),
	installmentFeeKurus:
		r.installment_fee_kurus == null ? null : num(r.installment_fee_kurus),
	amountLabel:
		{
			UNDERPAID: "Eksik tahsilat",
			UNEXPLAINED_EXCESS: "Doğrulanamayan fazla",
			JOB_PRICE_CONFLICT: "İş bedeli uyuşmuyor",
			PAYTR_STATUS_INSTALLMENT: "Taksit doğrulandı",
			SIGNED_CALLBACK: "Tutar eşleşti",
			LATE_CALLBACK: "Geç tahsilat",
		}[r.amount_source] ?? null,
	visitLabel:
		{
			CANCELLED: "İptal · tam iade",
			PRO_ABSENT: "Usta gelmedi · tam iade",
			CUSTOMER_ABSENT: "Müşteri bulunamadı",
		}[r.visit_issue] ?? null,
	visitChangedAt: r.visit_changed_at ?? null,
	createdAt: r.created_at ?? null,
});

export const mapApproval = (r) => ({
	id: num(r.id),
	actionType: r.action_type ?? "",
	requestId: num(r.service_request_id),
	amountKurus: num(r.amount_kurus),
	proNetKurus: num(r.pro_net_kurus),
	platformFeeKurus: num(r.platform_fee_kurus),
	customerRefundKurus: num(r.customer_refund_kurus),
	reason: r.reason ?? "",
	status: r.status ?? "",
	requestedBy: r.requested_by ?? "",
	// Not in the list response; the server enforces "no self-approval".
	requestedByAdminId: r.requested_by_admin_id ?? null,
});

/** api/admin/users.php deletion_queue row: blocked by the server's own check. */
export const mapDeletionRequest = (r) => ({
	id: num(r.id),
	fullName: r.full_name ?? "",
	deletionRequestedAt: r.deletion_requested_at ?? "",
	blockedReason:
		r.blocked_reason ??
		(bool(r.blocked_by_escrow) ? "ACTIVE_ESCROW_BLOCKS_DELETION" : null),
});

/** api/admin/escrow.php late_payments row: charged after the order closed. */
export const mapLatePayment = (r) => ({
	id: num(r.id),
	provider: r.provider ?? "",
	providerReference: r.provider_reference ?? "",
	amountKurus: num(r.late_paid_amount_cents ?? r.amount_cents),
	paidAt: r.late_paid_at ?? "",
	serviceRequestId: num(r.service_request_id),
	title: r.title ?? "",
	customerId: num(r.customer_id),
});

export const mapDispute = (r) => {
	const e = r.evidence ?? {};
	return {
		id: num(r.id),
		requestCode: r.request_code ?? "",
		title: r.title ?? "",
		totalKurus: num(r.total_kurus),
		evidence: {
			wetSignature: bool(e.wet_signature),
			cargoWaybill: bool(e.cargo_waybill),
			beforePhoto: bool(e.before_photo),
			afterPhoto: bool(e.after_photo),
		},
		documents: (e.documents ?? []).map((d) => ({
			id: num(d.id),
			category: d.doc_category ?? "",
			mime: d.detected_mime ?? "",
			createdAt: d.created_at ?? "",
		})),
		completionPct: r.completion_pct ?? null,
		// Rate the job was sold at (server); null falls back to the default.
		feeBps: r.fee_bps == null ? null : num(r.fee_bps),
		suggestedDecision: r.suggestion?.decision ?? null,
		caseInfo: r.case
			? {
					reasonLabel: r.case.reason_label ?? "",
					description: r.case.description ?? "",
					proReply: r.case.pro_reply ?? null,
					disputedAt: r.case.disputed_at ?? "",
				}
			: null,
		openApprovalId: r.open_approval_id == null ? null : num(r.open_approval_id),
	};
};

export const mapDisputeDecision = (r) => ({
	requestId: num(r.service_request_id),
	totalKurus: num(r.total_kurus),
	suggestedDecision: r.suggested_decision ?? "",
	finalDecision: r.final_decision ?? "",
	customerRefundKurus: num(r.customer_refund_kurus),
	proPayoutKurus: num(r.pro_payout_kurus),
	platformFeeKurus: num(r.platform_fee_kurus),
	reason: r.reason ?? "",
	decidedBy: r.decided_by ?? "",
	createdAt: r.created_at ?? "",
});

export const mapTender = (r) => ({
	id: num(r.id),
	tenderCode: r.tender_code ?? "",
	category: r.tender_category ?? "",
	title: r.title ?? "",
	city: r.city ?? "",
	status: r.status ?? "",
	bids: [], // sealed bids are fetched per tender (tenders.view_sealed)
	bidsCount: num(r.bids_count),
});

/** api/admin/tenders.php?action=bids row (tenders.view_sealed only). */
export const mapSealedBid = (r) => ({
	proformaRefCode: r.proforma_ref_code ?? "",
	supplierCompanyTitle: r.supplier_company_title ?? "",
	partOrigin: r.part_origin_type ?? "",
	partsKurus: num(r.parts_amount_kurus),
	laborKurus: num(r.labor_amount_kurus),
	kdvKurus: num(r.kdv_amount_kurus),
	grandTotalKurus: num(r.grand_total_kurus),
	supplierNetKurus: num(r.supplier_net_share_kurus),
	poolFeeKurus: num(r.escrow_pool_fee_kurus),
	warrantyMonths: num(r.warranty_months),
	deliveryDays: num(r.delivery_days),
	status: r.status ?? "",
	createdAt: r.created_at ?? "",
});

export const mapStream = (r) => ({
	id: num(r.id),
	streamCode: r.stream_code ?? "",
	streamerId: num(r.streamer_user_id),
	streamerName: r.streamer_name ?? "",
	clusterCode: r.cluster_code ?? "",
	workTitle: r.work_title ?? "",
	city: r.city ?? "",
	viewerCount: num(r.viewer_count),
	totalCoins: num(r.total_gift_coins),
	creatorNetKurus: num(r.creator_net_earned_kurus),
	status: r.stream_status ?? "",
});

export const mapGift = (r) => ({
	receipt: r.receipt_code ?? "",
	sender: num(r.sender_user_id),
	streamer: num(r.streamer_user_id),
	clusterCode: r.cluster_code ?? "",
	giftCode: r.gift_code ?? "",
	qty: num(r.quantity),
	coins: num(r.total_coins),
	grossKurus: num(r.gross_amount_kurus),
	creatorNetKurus: num(r.creator_net_kurus),
	platformFeeKurus: num(r.platform_fee_kurus),
});

export const mapPayable = (r) => ({
	txId: num(r.tx_id),
	jobId: num(r.job_id),
	bankNetKurus: r.bank_net_kurus == null ? null : num(r.bank_net_kurus),
	withheldKurus: r.withheld_kurus == null ? null : num(r.withheld_kurus),
	providerFeeKurus:
		r.provider_fee_kurus == null ? null : num(r.provider_fee_kurus),
	taxStatus: r.tax_status ?? null,
	requestCode: r.request_code ?? "",
	masterId: r.master_id === null ? null : num(r.master_id),
	masterName: r.master_name ?? "",
	grossKurus: num(r.gross_kurus),
	proNetKurus: num(r.pro_net_kurus),
	platformFeeKurus: num(r.platform_fee_kurus),
});

export const mapBatch = (r) => ({
	id: num(r.id),
	batchCode: r.batch_code ?? "",
	status: r.status ?? "",
	itemsCount: num(r.items_count),
	bankNetKurus: r.bank_net_kurus == null ? null : num(r.bank_net_kurus),
	grossKurus: num(r.gross_kurus),
	proNetKurus: num(r.pro_net_kurus),
	platformFeeKurus: num(r.platform_fee_kurus),
	createdAt: r.created_at ?? "",
	createdBy: r.created_by ?? "",
	approvedBy: r.approved_by ?? "",
	paidAt: r.paid_at ?? "",
	bankReference: r.bank_reference ?? "",
});

export const mapEfatura = (r) => ({
	requestCode: r.request_code ?? "",
	amountKurus: num(r.amount_cents),
	status: r.efatura_status ?? "",
	uuid: r.efatura_uuid ?? "",
});

export const mapAudit = (r) => ({
	id: num(r.id),
	createdAt: r.created_at ?? "",
	role: r.admin_role ?? "",
	adminName: r.admin_name ?? "",
	action: r.action ?? "",
	targetType: r.target_type ?? "",
	targetId: r.target_id ?? "",
	reason: r.reason ?? "",
	ip: r.ip_address ?? "",
});

/** null stays null: "no views that day" must not turn into 0. */
const numOrNull = (v) => (v === null || v === undefined ? null : num(v));

export const mapFeedStats = (d) => ({
	summary: {
		rankEnabled: d?.summary?.rankEnabled === true,
		personalEnabled: d?.summary?.personalEnabled === true,
		visiblePosts: numOrNull(d?.summary?.visiblePosts),
		scoredPosts: numOrNull(d?.summary?.scoredPosts),
		lastScoredAt: d?.summary?.lastScoredAt ?? null,
		viewersProfiled: numOrNull(d?.summary?.viewersProfiled),
		personalOff: numOrNull(d?.summary?.personalOff),
		hls: {
			enabled: d?.summary?.hls?.enabled === true,
			ready: numOrNull(d?.summary?.hls?.ready),
			pending: numOrNull(d?.summary?.hls?.pending),
			failed: numOrNull(d?.summary?.hls?.failed),
			notQueued: numOrNull(d?.summary?.hls?.notQueued),
		},
	},
	days: (d?.days ?? []).map((r) => ({
		date: r.date ?? "",
		views: num(r.views),
		watches: num(r.watches),
		completions: num(r.completions),
		likes: num(r.likes),
		saves: num(r.saves),
		comments: num(r.comments),
		follows: num(r.follows),
		profileViews: num(r.profile_views),
		requests: num(r.requests),
		notInterested: num(r.not_interested),
		profileViewsPer1000: numOrNull(r.profile_views_per_1000),
		requestsPer1000: numOrNull(r.requests_per_1000),
		completionPct: numOrNull(r.completion_pct),
	})),
	top: (d?.top ?? []).map((r) => ({
		id: num(r.id),
		title: r.title ?? "",
		handle: r.handle ?? "",
		cluster: r.cluster ?? "",
		score: num(r.score),
		views: num(r.views),
		likes: num(r.likes),
		comments: num(r.comments),
		requests: num(r.requests),
		completionPct: numOrNull(r.completionPct),
		createdAt: r.createdAt ?? "",
	})),
});

export const mapCrash = (r) => ({
	fingerprint: r.fingerprint ?? "",
	kind: r.kind ?? "",
	message: r.message ?? "",
	occurrences: num(r.occurrences),
	versions: r.versions ?? "",
	platforms: r.platforms ?? "",
	users: num(r.users),
	firstSeenAt: r.first_seen_at ?? "",
	lastSeenAt: r.last_seen_at ?? "",
});

export const mapAdmin = (r) => ({
	id: num(r.id),
	fullName: r.full_name ?? "",
	email: r.email ?? "",
	role: r.role ?? "",
	isActive: bool(r.is_active),
	totpEnabled: bool(r.totp_enabled),
	linkedUserId: r.linked_user_id == null ? null : num(r.linked_user_id),
	lastLoginAt: r.last_login_at ?? "",
});

export const mapModeration = (r) => ({
	id: num(r.id),
	targetType: r.target_type ?? "",
	targetId: num(r.target_id),
	targetTitle: r.target_title ?? "",
	targetState: r.target_state ?? "",
	videoUrl: r.target_video_url ?? "",
	reasonCode: r.reason_code ?? "",
	details: r.details ?? "",
	reporterName: r.reporter_name ?? "",
	status: r.status ?? "",
	createdAt: r.created_at ?? null,
});

/**
 * Which state.data keys each module fills, the permission it needs and how
 * to fetch + map it. `api(module, {query})` is the console's fetch helper.
 */
export const LIVE_SOURCES = [
	{
		perm: "dashboard.view",
		load: async (api) => {
			const d = await api("dashboard");
			return { kpis: d.kpis ?? {}, series: d.series ?? [] };
		},
	},
	{
		perm: "users.view",
		load: async (api) => {
			const [list, queue] = await Promise.all([
				api("users", { query: { action: "list" } }),
				api("users", { query: { action: "deletion_queue" } }),
			]);
			return {
				users: (list.rows ?? []).map(mapUser),
				deletionQueue: (queue.rows ?? []).map(mapDeletionRequest),
			};
		},
	},
	{
		perm: "kyc.view",
		load: async (api) => ({
			kyc: ((await api("kyc", { query: { action: "list" } })).rows ?? []).map(
				mapKyc,
			),
		}),
	},
	{
		perm: "escrow.view",
		load: async (api) => {
			const [list, approvals, late] = await Promise.all([
				api("escrow", { query: { action: "list" } }),
				api("escrow", { query: { action: "approvals" } }),
				api("escrow", { query: { action: "late_payments" } }),
			]);
			return {
				escrow: (list.rows ?? []).map(mapEscrow),
				dualApprovals: (approvals.rows ?? []).map(mapApproval),
				latePayments: (late.rows ?? []).map(mapLatePayment),
			};
		},
	},
	{
		perm: "disputes.view",
		load: async (api) => {
			const [list, decisions] = await Promise.all([
				api("disputes", { query: { action: "list" } }),
				api("disputes", { query: { action: "decisions" } }),
			]);
			return {
				disputes: (list.rows ?? []).map(mapDispute),
				disputeDecisions: (decisions.rows ?? []).map(mapDisputeDecision),
			};
		},
	},
	{
		perm: "tenders.view",
		load: async (api) => ({
			tenders: (
				(await api("tenders", { query: { action: "list" } })).rows ?? []
			).map(mapTender),
		}),
	},
	{
		perm: "live.view",
		load: async (api) => {
			const [streams, gifts] = await Promise.all([
				api("live", { query: { action: "streams" } }),
				api("live", { query: { action: "gifts" } }),
			]);
			return {
				streams: (streams.rows ?? []).map(mapStream),
				gifts: (gifts.rows ?? []).map(mapGift),
			};
		},
	},
	{
		perm: "moderation.view",
		load: async (api) => ({
			moderation: (
				(await api("moderation", { query: { action: "list", status: "OPEN" } }))
					.rows ?? []
			).map(mapModeration),
		}),
	},
	{
		perm: "finance.view",
		load: async (api) => {
			const [payouts, efatura] = await Promise.all([
				api("finance", { query: { action: "payouts" } }),
				api("finance", { query: { action: "efatura" } }),
			]);
			return {
				payable: (payouts.payable ?? []).map(mapPayable),
				openChargebacks: payouts.open_chargebacks ?? [],
				batches: (payouts.batches ?? []).map(mapBatch),
				efatura: (efatura.attention ?? []).map(mapEfatura),
			};
		},
	},
	{
		perm: "audit.view",
		load: async (api) => ({
			audit: (
				(await api("audit", { query: { action: "list" } })).rows ?? []
			).map(mapAudit),
		}),
	},
	{
		perm: "dashboard.view",
		load: async (api) => ({
			feedStats: mapFeedStats(
				await api("feed_stats", { query: { action: "overview" } }),
			),
		}),
	},
	{
		perm: "errors.view",
		load: async (api) => ({
			crashes: (
				(await api("crashes", { query: { action: "list" } })).rows ?? []
			).map(mapCrash),
		}),
	},
	{
		perm: "admins.manage",
		load: async (api) => ({
			admins: (
				(await api("admins", { query: { action: "list" } })).rows ?? []
			).map(mapAdmin),
		}),
	},
];

/**
 * Loads every module the admin may see, in parallel. A failing module keeps
 * its previous data and is reported in `errors`, so one broken endpoint does
 * not blank the whole console. Modules without permission become empty.
 */
export async function loadLiveData(api, canView, emptyData) {
	const data = {};
	const errors = [];
	await Promise.all(
		LIVE_SOURCES.map(async (src) => {
			if (!canView(src.perm)) return;
			try {
				Object.assign(data, await src.load(api));
			} catch (err) {
				errors.push(`${src.perm}: ${err.message}`);
			}
		}),
	);
	return { data: { ...emptyData, ...data }, errors };
}

/** Same keys as the preview data, all empty: nothing fake leaks into live mode. */
export const EMPTY_LIVE_DATA = Object.freeze({
	kpis: {},
	series: [],
	users: [],
	deletionQueue: [],
	kyc: [],
	escrow: [],
	dualApprovals: [],
	latePayments: [],
	disputes: [],
	disputeDecisions: [],
	tenders: [],
	streams: [],
	gifts: [],
	moderation: [],
	payable: [],
	openChargebacks: [],
	batches: [],
	efatura: [],
	audit: [],
	crashes: [],
	feedStats: mapFeedStats({}),
	admins: [],
});

/** api/admin/business.php satırı. Durum ve karar listesi sunucudan gelir. */
export const mapBusiness = (r) => ({
	userId: num(r.user_id),
	legalName: r.legal_name ?? "",
	brandMark: r.brand_mark ?? "",
	brandMarkApproved: bool(r.brand_mark_approved),
	categories: Array.isArray(r.categories) ? r.categories : [],
	serviceArea: r.service_area ?? "",
	websiteUrl: r.website_url ?? null,
	status: r.status ?? "",
	reviewNote: r.review_note ?? null,
	reviewedAt: r.reviewed_at ?? null,
	reviewerName: r.reviewer_name ?? null,
	createdAt: r.created_at ?? null,
	updatedAt: r.updated_at ?? null,
	version: num(r.version),
	ownerName: r.owner_name ?? "",
	ownerHandle: r.owner_handle ?? null,
	decisions: Array.isArray(r.decisions) ? r.decisions : [],
});
