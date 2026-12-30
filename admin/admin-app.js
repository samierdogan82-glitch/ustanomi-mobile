import {
	getProfessionGiftCatalog,
	UNIVERSAL_PROFESSION_CLUSTERS,
} from "../www/capacitor-bridge.js";
import {
	ADMIN_ROLE_LABELS,
	aggregateGiftSplit,
	BUSINESS_DECISIONS,
	BUSINESS_STATUS_LABELS,
	buildAdminTodo,
	buildBusinessDecision,
	buildDisputeSettlement,
	buildEscrowApprovalRequest,
	csvSafeCell,
	detectGiftCycles,
	evaluateAdminPermission,
	evaluateDualApproval,
	evaluateUserDeletion,
	filterUsers,
	formatTl,
	maskEmail,
	maskIban,
	maskPhone,
	maskTckn,
	milestonesKurus,
	resolveModerationDecision,
	sendWithIdempotentRetry,
	splitKurus,
	suggestDisputeDecision,
	validateKycDecision,
	validateSettingChange,
} from "./admin-domain.js";
import {
	EMPTY_LIVE_DATA,
	loadLiveData,
	mapBusiness,
	mapSealedBid,
} from "./admin-live-data.js";
import { bindFinanceJob, readTl } from "./admin-settlement.js";
import { bindSupport } from "./admin-support.js";

const POLICY = await fetch("../includes/admin-rbac-policy.json").then((r) =>
	r.json(),
);
const params = new URLSearchParams(window.location.search);
const isPreview = params.get("preview") === "1";

const state = {
	admin: {
		id: 1,
		full_name: "Sami Erdoğan",
		role: params.get("role") || "SUPER_ADMIN",
		linked_user_id: null,
	},
	csrf: "",
	tables: {},
	charts: {},
	data: createPreviewData(),
};

function createPreviewData() {
	return {
		kpis: {
			revenue_today_kurus: 18450000,
			revenue_week_kurus: 112400000,
			held_in_pool_kurus: 46800000,
			released_to_pro_kurus: 58200000,
			platform_revenue_kurus: 8420000,
			active_live_streams: 4,
			open_urgent_jobs: 11,
			pending_kyc: 3,
			open_disputes: 2,
			pending_dual_approvals: 1,
		},
		series: [
			{ day: "2026-11-20", gross_kurus: 12100000 },
			{ day: "2026-11-21", gross_kurus: 14500000 },
			{ day: "2026-11-22", gross_kurus: 13800000 },
			{ day: "2026-11-23", gross_kurus: 16200000 },
			{ day: "2026-11-24", gross_kurus: 19400000 },
			{ day: "2026-11-25", gross_kurus: 17950000 },
			{ day: "2026-11-26", gross_kurus: 18450000 },
		],
		users: [
			{
				id: 101,
				fullName: "Selim Karaca",
				email: "selim@ustanomi.com",
				phone: "05321112233",
				role: "MASTER",
				verified: true,
				efatura: true,
				isActive: true,
				isSuspended: false,
				escrowStates: ["CUSTOMER_APPROVED_RELEASED"],
				deletionRequestedAt: null,
				followers: 1280,
				posts: 34,
			},
			{
				id: 102,
				fullName: "Maslak Bimmer Servis",
				email: "servis@maslak.com",
				phone: "05334445566",
				role: "MASTER",
				verified: true,
				efatura: true,
				isActive: true,
				isSuspended: false,
				escrowStates: ["WORK_IN_PROGRESS"],
				deletionRequestedAt: "2026-11-25 10:15:00",
			},
			{
				id: 103,
				fullName: "Ahmet Yılmaz",
				email: "ahmet@mail.com",
				phone: "05427778899",
				role: "CUSTOMER",
				verified: false,
				efatura: false,
				isActive: true,
				isSuspended: false,
				escrowStates: ["CUSTOMER_APPROVED_RELEASED"],
				deletionRequestedAt: "2026-11-25 14:20:00",
			},
			{
				id: 104,
				fullName: "Kaan Oto Kurtarma",
				email: "kaan@oto.com",
				phone: "05559990011",
				role: "MASTER",
				verified: true,
				efatura: false,
				isActive: true,
				isSuspended: true,
				escrowStates: [],
				deletionRequestedAt: null,
			},
		],
		kyc: [
			{
				id: 11,
				userId: 205,
				fullName: "Burak Demir",
				role: "MASTER",
				tckn: "10000000146",
				vkn: "1234567890",
				iban: "TR330006100519786457841326",
				checks: { tckn: true, vkn: true, iban: true },
				status: "PENDING_REVIEW",
				createdAt: "2026-11-25 18:10:00",
			},
			{
				id: 12,
				userId: 206,
				fullName: "Elif Aydın",
				role: "MASTER",
				tckn: "10000000146",
				vkn: null,
				iban: "TR330006100519786457841326",
				checks: { tckn: true, vkn: false, iban: true },
				status: "PENDING_REVIEW",
				createdAt: "2026-11-25 19:40:00",
			},
		],
		escrow: [
			{
				id: 501,
				requestCode: "UST-2026-501",
				title: "2021 BMW 320i Triger Seti",
				customerId: 103,
				masterId: 102,
				totalKurus: 1900000,
				releasedMilestones: 2,
				escrowStatus: "WORK_IN_PROGRESS",
				createdAt: "2026-11-24 11:00:00",
			},
			{
				id: 502,
				requestCode: "UST-2026-502",
				title: "Kadıköy Termal Su Kaçağı Tespiti",
				customerId: 103,
				masterId: 101,
				totalKurus: 85000,
				releasedMilestones: 3,
				escrowStatus: "CUSTOMER_APPROVED_RELEASED",
				createdAt: "2026-11-23 09:30:00",
			},
			{
				id: 503,
				requestCode: "UST-2026-503",
				title: "Ataşehir Klima Kompresör Revizyonu",
				customerId: 103,
				masterId: 104,
				totalKurus: 450000,
				releasedMilestones: 1,
				escrowStatus: "DISPUTED",
				createdAt: "2026-11-22 15:00:00",
			},
		],
		latePayments: [
			{
				id: 77,
				provider: "PAYTR",
				providerReference: "UST-TX-20261201-9F3A1B2C",
				amountKurus: 165000,
				paidAt: "2026-12-01 21:14:00",
				serviceRequestId: 512,
				title: "Kadıköy Kombi Bakımı",
				customerId: 103,
			},
		],
		dualApprovals: [
			{
				id: 71,
				actionType: "ESCROW_RELEASE",
				requestId: 501,
				amountKurus: 1900000,
				proNetKurus: 1672000,
				platformFeeKurus: 228000,
				customerRefundKurus: 0,
				reason: "Müşteri SMS onayı alındı, manuel serbest bırakma",
				status: "PENDING",
				requestedByAdminId: 2,
				requestedBy: "Zeynep Finans",
			},
		],
		disputes: [
			{
				id: 503,
				requestCode: "UST-2026-503",
				title: "Ataşehir Klima Kompresör Revizyonu",
				totalKurus: 450000,
				evidence: {
					wetSignature: false,
					cargoWaybill: true,
					beforePhoto: true,
					afterPhoto: false,
				},
				completionPct: 50,
				caseInfo: {
					reasonLabel: "İş tamamlanmadı",
					description:
						"Kompresör değişti ama gaz dolumu yapılmadı, klima soğutmuyor.",
					proReply:
						"Gaz dolumu için parça bekleniyordu, müşteriye bilgi verildi.",
					disputedAt: "2026-11-29 18:40:00",
				},
				documents: [
					{
						id: 1,
						category: "CARGO_WAYBILL",
						createdAt: "2026-11-27 10:02:00",
					},
					{ id: 2, category: "BEFORE_PHOTO", createdAt: "2026-11-27 10:05:00" },
					{
						id: 3,
						category: "DAMAGE_REPORT",
						createdAt: "2026-11-29 18:41:00",
					},
				],
			},
			{
				id: 504,
				requestCode: "UST-2026-504",
				title: "Beşiktaş 4K Drone Çekimi",
				totalKurus: 280000,
				evidence: {
					wetSignature: true,
					cargoWaybill: false,
					beforePhoto: true,
					afterPhoto: true,
				},
				completionPct: 100,
			},
		],
		disputeDecisions: [
			{
				requestId: 488,
				totalKurus: 300000,
				suggestedDecision: "PARTIAL_SETTLEMENT",
				finalDecision: "PARTIAL_SETTLEMENT",
				customerRefundKurus: 120000,
				proPayoutKurus: 158400,
				platformFeeKurus: 21600,
				reason: "Fotoğraflara göre işin %60'ı tamamlanmış.",
				decidedBy: "Finans Yöneticisi",
				createdAt: "2026-11-28 15:12:00",
			},
		],
		tenders: [
			{
				id: 901,
				tenderCode: "TND-901",
				category: "AUTO_REPAIR_PARTS",
				title: "BMW F30 Orijinal OEM Triger & Devirdaim",
				city: "Maslak",
				status: "OPEN_FOR_SEALED_BIDS",
				bids: [
					{
						proformaRefCode: "PRF-2026-901A",
						supplierCompanyTitle: "Maslak Bimmer Özel Servis Ltd.",
						grandTotalKurus: 1900000,
						supplierNetKurus: 1672000,
						warrantyMonths: 12,
					},
					{
						proformaRefCode: "PRF-2026-901B",
						supplierCompanyTitle: "Anadolu OEM Parça A.Ş.",
						grandTotalKurus: 1780000,
						supplierNetKurus: 1566400,
						warrantyMonths: 24,
					},
				],
			},
		],
		streams: [
			{
				id: 301,
				streamCode: "LIVE-301",
				streamerId: 102,
				streamerName: "Maslak Bimmer Servis",
				clusterCode: "AUTO_LOGISTICS",
				workTitle: "BMW F30 N20 Triger & Sente Ayarı",
				city: "Maslak",
				viewerCount: 418,
				totalCoins: 3400,
				creatorNetKurus: 144500,
				status: "LIVE",
			},
			{
				id: 302,
				streamCode: "LIVE-302",
				streamerId: 101,
				streamerName: "Selim Karaca",
				clusterCode: "HOME_TECH",
				workTitle: "Kırmadan Termal Su Kaçağı Tespiti",
				city: "Kadıköy",
				viewerCount: 276,
				totalCoins: 1950,
				creatorNetKurus: 82875,
				status: "LIVE",
			},
		],
		gifts: [
			{
				receipt: "GFT-301-1",
				sender: 101,
				streamer: 102,
				clusterCode: "AUTO_LOGISTICS",
				giftCode: "GOLDEN_PISTON",
				qty: 1,
				coins: 1000,
				grossKurus: 50000,
				creatorNetKurus: 42500,
				platformFeeKurus: 7500,
			},
			{
				receipt: "GFT-302-1",
				sender: 102,
				streamer: 101,
				clusterCode: "HOME_TECH",
				giftCode: "THERMAL_LENS",
				qty: 2,
				coins: 400,
				grossKurus: 20000,
				creatorNetKurus: 17000,
				platformFeeKurus: 3000,
			},
		],
		moderation: [
			{
				id: 81,
				targetType: "TALENT_POST",
				targetId: 201,
				reasonCode: "OFF_PLATFORM_PAYMENT",
				details: "Açıklamada harici IBAN paylaşıldı.",
				reporterName: "Mehmet K.",
				status: "OPEN",
			},
			{
				id: 82,
				targetType: "DM_MESSAGE",
				targetId: 412,
				reasonCode: "SPAM",
				details: "Tekrarlayan reklam mesajı.",
				reporterName: "Elif S.",
				status: "OPEN",
			},
		],
		payable: [
			{
				txId: 801,
				requestCode: "UST-2026-502",
				masterId: 101,
				masterName: "Selim Karaca",
				grossKurus: 85000,
				proNetKurus: 74800,
				platformFeeKurus: 10200,
			},
		],
		crashes: [
			{
				fingerprint: "a".repeat(64),
				kind: "flutter",
				message:
					"RangeError (index): Invalid value: Not in inclusive range 0..3: 7",
				occurrences: 42,
				versions: "1.4.0+12, 1.4.1+13",
				platforms: "android, ios",
				users: 17,
				firstSeenAt: "2026-11-28 08:12",
				lastSeenAt: "2026-12-01 09:40",
			},
			{
				fingerprint: "b".repeat(64),
				kind: "zone",
				message: "SocketException: Failed host lookup: '<secret>'",
				occurrences: 5,
				versions: "1.4.1+13",
				platforms: "android",
				users: 4,
				firstSeenAt: "2026-11-30 21:05",
				lastSeenAt: "2026-12-01 07:58",
			},
		],
		feedStats: {
			summary: {
				rankEnabled: true,
				personalEnabled: false,
				visiblePosts: 128,
				scoredPosts: 128,
				lastScoredAt: "2026-12-03 09:40",
				viewersProfiled: 0,
				personalOff: 3,
				hls: { enabled: true, ready: 96, pending: 4, failed: 1, notQueued: 27 },
			},
			days: [
				{
					date: "2026-12-03",
					views: 4210,
					watches: 2950,
					completions: 910,
					likes: 388,
					saves: 96,
					comments: 54,
					follows: 41,
					profileViews: 512,
					requests: 19,
					notInterested: 7,
					profileViewsPer1000: 121.6,
					requestsPer1000: 4.5,
					completionPct: 30.8,
				},
				{
					date: "2026-12-02",
					views: 3980,
					watches: 2710,
					completions: 760,
					likes: 351,
					saves: 80,
					comments: 47,
					follows: 33,
					profileViews: 430,
					requests: 14,
					notInterested: 5,
					profileViewsPer1000: 108.0,
					requestsPer1000: 3.5,
					completionPct: 28.0,
				},
			],
			top: [
				{
					id: 812,
					title: "Sigorta panosu yenileme",
					handle: "@mehmet.elektrik",
					cluster: "HOME_TECH",
					score: 214.6,
					views: 1840,
					likes: 210,
					comments: 31,
					requests: 9,
					completionPct: 41.2,
					createdAt: "2026-12-02 18:05",
				},
			],
		},
		batches: [
			{
				id: 3,
				batchCode: "PAY-20261201-A1B2C3",
				status: "PENDING_APPROVAL",
				itemsCount: 2,
				grossKurus: 150000,
				proNetKurus: 132000,
				platformFeeKurus: 18000,
				createdAt: "2026-12-01 09:10",
				createdBy: "Finans A",
				approvedBy: "",
				paidAt: "",
				bankReference: "",
			},
			{
				id: 2,
				batchCode: "PAY-20261130-D4E5F6",
				status: "APPROVED",
				itemsCount: 3,
				grossKurus: 240000,
				proNetKurus: 211200,
				platformFeeKurus: 28800,
				createdAt: "2026-11-30 10:00",
				createdBy: "Finans A",
				approvedBy: "Finans B",
				paidAt: "",
				bankReference: "",
			},
			{
				id: 1,
				batchCode: "PAY-20261128-778899",
				status: "PAID",
				itemsCount: 1,
				grossKurus: 100000,
				proNetKurus: 88000,
				platformFeeKurus: 12000,
				createdAt: "2026-11-28 11:00",
				createdBy: "Finans A",
				approvedBy: "Finans B",
				paidAt: "2026-11-29 09:30",
				bankReference: "EFT-2026-0001",
			},
		],
		efatura: [
			{
				requestCode: "UST-2026-502",
				amountKurus: 85000,
				status: "ISSUED",
				uuid: "e7f3a120-9a14-4d12-8b31-101010101010",
			},
			{
				requestCode: "UST-2026-498",
				amountKurus: 240000,
				status: "FAILED",
				uuid: "-",
			},
		],
		audit: [
			{
				id: 1,
				createdAt: "2026-11-26 00:05:00",
				role: "SUPER_ADMIN",
				adminName: "Sami Erdoğan",
				action: "SETTING_VERSION_CREATED",
				targetType: "SETTING",
				targetId: "escrow_platform_fee_bps",
				reason: "Başlangıç komisyon sürümü",
				ip: "127.0.0.1",
			},
			{
				id: 2,
				createdAt: "2026-11-26 00:12:00",
				role: "FINANCE",
				adminName: "Zeynep Finans",
				action: "ESCROW_RELEASE_REQUESTED",
				targetType: "ESCROW",
				targetId: "501",
				reason: "Müşteri SMS onayı alındı",
				ip: "127.0.0.1",
			},
		],
		admins: [
			{
				id: 1,
				fullName: "Sami Erdoğan",
				email: "sami@ustanomi.com",
				role: "SUPER_ADMIN",
				isActive: true,
				totpEnabled: true,
			},
			{
				id: 2,
				fullName: "Zeynep Finans",
				email: "finans@ustanomi.com",
				role: "FINANCE",
				isActive: true,
				totpEnabled: true,
			},
			{
				id: 3,
				fullName: "Emre Moderatör",
				email: "mod@ustanomi.com",
				role: "MODERATOR",
				isActive: true,
				totpEnabled: true,
			},
			{
				id: 4,
				fullName: "Deniz Destek",
				email: "destek@ustanomi.com",
				role: "SUPPORT",
				isActive: true,
				totpEnabled: true,
			},
		],
	};
}

function toast(msg) {
	const el = document.createElement("div");
	el.className = "toast-msg";
	el.textContent = msg;
	document.getElementById("toast-box").appendChild(el);
	setTimeout(() => el.remove(), 2600);
}

function hasPerm(perm) {
	return evaluateAdminPermission(POLICY, state.admin.role, perm).allowed;
}

function esc(s) {
	return String(s ?? "").replace(
		/[&<>"']/g,
		(c) =>
			({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[
				c
			],
	);
}

function openModal(title, html, onMount) {
	document.getElementById("modal-title").textContent = title;
	const body = document.getElementById("modal-body");
	body.innerHTML = html;
	document.getElementById("admin-modal").classList.add("open");
	if (onMount) onMount(body);
}

function closeModal() {
	document.getElementById("admin-modal").classList.remove("open");
}
document
	.getElementById("modal-close-btn")
	.addEventListener("click", closeModal);

async function bootstrapAuth() {
	if (isPreview) return true;
	try {
		const res = await fetch("../api/admin/auth.php?action=me");
		const data = await res.json();
		if (!res.ok || !data.success) {
			window.location.replace("login.html");
			return false;
		}
		state.admin = data.admin;
		state.csrf = data.csrf;
		return true;
	} catch {
		return isPreview;
	}
}

function applyRbacToNav() {
	document.getElementById("admin-role-pill").textContent =
		ADMIN_ROLE_LABELS[state.admin.role] ?? state.admin.role;
	document.getElementById("admin-name-label").textContent =
		state.admin.full_name;
	document.querySelectorAll(".nav-item[data-perm]").forEach((btn) => {
		btn.style.display = hasPerm(btn.dataset.perm) ? "flex" : "none";
	});
}

function switchView(viewId) {
	document.querySelectorAll(".nav-item").forEach((b) => {
		b.classList.toggle("active", b.dataset.view === viewId);
	});
	document.querySelectorAll(".view-pane").forEach((p) => {
		p.classList.toggle("active", p.id === `view-${viewId}`);
	});
	const activeBtn = document.querySelector(
		`.nav-item[data-view="${viewId}"] span`,
	);
	if (activeBtn)
		document.getElementById("topbar-title").textContent = activeBtn.textContent;
}

document.querySelectorAll(".nav-item[data-view]").forEach((btn) => {
	btn.addEventListener("click", () => switchView(btn.dataset.view));
});

function renderDashboard() {
	const k = state.data.kpis;
	const cards = [
		["Günlük Ciro", formatTl(k.revenue_today_kurus), "Son 24 saat"],
		["Haftalık Ciro", formatTl(k.revenue_week_kurus), "Son 7 gün"],
		["Havuzda Bekleyen", formatTl(k.held_in_pool_kurus), "Güvenli emanet"],
		// G9: bu KPI onaylanan (APPROVED) ve ödenen (PAID) paketleri birlikte
		// sayıyor; yalnızca bankaya ödenen tutar Finans > Ödeme Paketleri
		// özetinde ("Ödenen") ayrı gösterilir (payout_mark_paid).
		[
			"Onaylanan Ödeme",
			formatTl(k.released_to_pro_kurus),
			"Net hak ediş (onaylı)",
		],
		[
			"Platform Geliri",
			formatTl(k.platform_revenue_kurus),
			"Havuz + hediye payı",
		],
		["Aktif Canlı Yayın", String(k.active_live_streams), "İş başında yayınlar"],
		["Açık Acil İş", String(k.open_urgent_jobs), "30 dk nöbetçi radar"],
		[
			"Bekleyen KYC / İhtilaf",
			`${k.pending_kyc} / ${k.open_disputes}`,
			"İnceleme kuyruğu",
		],
	];
	document.getElementById("dashboard-kpi-grid").innerHTML = cards
		.map(
			([lbl, val, sub]) =>
				`<div class="card"><div class="kpi-label">${esc(lbl)}</div><div class="kpi-value">${esc(val)}</div><div class="kpi-sub">${esc(sub)}</div></div>`,
		)
		.join("");

	// What needs a decision now; each row opens its queue.
	const todo = buildAdminTodo(state.data, (view) => {
		const nav = document.querySelector(`.nav-item[data-view="${view}"]`);
		return Boolean(nav) && nav.style.display !== "none";
	});
	const todoEl = document.getElementById("dashboard-todo");
	todoEl.innerHTML = todo.length
		? todo
				.map(
					(t) =>
						`<button type="button" class="todo-item${t.urgent ? " urgent" : ""}" data-go="${esc(t.view)}"><span class="todo-count">${t.count}</span><span class="todo-text">${esc(t.label)}<span class="todo-hint">${esc(t.hint)}</span></span><span aria-hidden="true">›</span></button>`,
				)
				.join("")
		: '<p class="todo-empty">Bekleyen iş yok. Tüm kuyruklar temiz.</p>';
	for (const btn of todoEl.querySelectorAll("[data-go]"))
		btn.addEventListener("click", () => switchView(btn.dataset.go));
	document.getElementById("dashboard-todo-total").textContent = todo.length
		? `${todo.reduce((n, t) => n + t.count, 0)} kayıt`
		: "Temiz";

	document.getElementById("badge-kyc").textContent = String(
		state.data.kyc.filter((x) => x.status === "PENDING_REVIEW").length,
	);
	document.getElementById("badge-mod").textContent = String(
		state.data.moderation.filter((x) => x.status === "OPEN").length,
	);
	document.getElementById("badge-dual").textContent = String(
		state.data.dualApprovals.filter((x) => x.status === "PENDING").length,
	);
	document.getElementById("badge-dispute").textContent = String(
		state.data.disputes.length,
	);
	document.getElementById("badge-live").textContent = String(
		state.data.streams.filter((x) => x.status === "LIVE").length,
	);

	if (window.Chart) {
		state.charts.rev?.destroy();
		state.charts.rev = new window.Chart(
			document.getElementById("chart-revenue"),
			{
				type: "bar",
				data: {
					labels: state.data.series.map((s) => s.day.slice(5)),
					datasets: [
						{
							label: "Ciro (₺)",
							data: state.data.series.map((s) => s.gross_kurus / 100),
							backgroundColor: "#F59E0B",
							hoverBackgroundColor: "#B45309",
							borderRadius: 6,
						},
					],
				},
				options: {
					responsive: true,
					maintainAspectRatio: false,
					plugins: {
						legend: { display: false },
						tooltip: {
							callbacks: {
								label: (ctx) => formatTl(Math.round(ctx.parsed.y * 100)),
							},
						},
					},
					scales: {
						x: { grid: { display: false } },
						y: {
							grid: { color: "#efefef" },
							ticks: {
								callback: (v) => `${Number(v).toLocaleString("tr-TR")} ₺`,
							},
						},
					},
				},
			},
		);
	}

	// Gift split by profession cluster: labelled bars instead of a doughnut
	// (exact amounts readable, no colour-only legend, nothing to clip).
	const split = aggregateGiftSplit(state.data.gifts);
	const giftTotal = split.reduce((n, r) => n + r.grossKurus, 0);
	document.getElementById("gift-split-list").innerHTML = split.length
		? split
				.map((r) => {
					const pct = giftTotal > 0 ? (r.grossKurus / giftTotal) * 100 : 0;
					const title =
						UNIVERSAL_PROFESSION_CLUSTERS.find((c) => c.code === r.clusterCode)
							?.titleTr ?? r.clusterCode;
					return `<div class="share-row"><span>${esc(title)}</span><span class="share-amount">${formatTl(r.grossKurus)} · %${Math.round(pct)}</span><div class="share-track" role="img" aria-label="${esc(title)}: yüzde ${Math.round(pct)}"><div class="share-fill" style="width:${pct.toFixed(1)}%"></div></div></div>`;
				})
				.join("")
		: '<p class="todo-empty">Bu dönemde hediye gönderilmedi.</p>';
}

function makeTable(elId, data, columns, extra = {}) {
	if (!window.Tabulator) return null;
	if (state.tables[elId]) {
		state.tables[elId].replaceData(data);
		return state.tables[elId];
	}
	state.tables[elId] = new window.Tabulator(`#${elId}`, {
		data,
		layout: "fitColumns",
		pagination: true,
		paginationSize: 10,
		columns,
		...extra,
	});
	return state.tables[elId];
}

function renderUsers() {
	const filtered = filterUsers(state.data.users, {
		q: document.getElementById("user-search-input").value,
		role: document.getElementById("user-role-filter").value,
		status: document.getElementById("user-status-filter").value,
	});
	const rows = filtered.map((u) => ({
		...u,
		maskedEmail: maskEmail(u.email),
		maskedPhone: maskPhone(u.phone),
	}));
	makeTable("table-users", rows, [
		{ title: "ID", field: "id", width: 64 },
		{ title: "Ad Soyad", field: "fullName", minWidth: 140 },
		{ title: "E-posta (Maskeli)", field: "maskedEmail" },
		{ title: "Telefon (Maskeli)", field: "maskedPhone" },
		{ title: "Rol", field: "role", width: 95 },
		{
			title: "Takipçi",
			field: "followers",
			width: 90,
			hozAlign: "right",
			formatter: (c) => String(c.getValue() ?? 0),
		},
		{
			title: "Gönderi",
			field: "posts",
			width: 90,
			hozAlign: "right",
			formatter: (c) => String(c.getValue() ?? 0),
		},
		{
			title: "Rozetler",
			field: "verified",
			formatter: (c) => {
				const d = c.getRow().getData();
				return `${d.verified ? '<span class="pill blue">Onaylı</span> ' : ""}${d.efatura ? '<span class="pill ok">e-Fatura</span>' : ""}`;
			},
		},
		{
			title: "Durum",
			field: "isSuspended",
			width: 95,
			formatter: (c) =>
				c.getValue()
					? '<span class="pill danger">Askıda</span>'
					: '<span class="pill ok">Aktif</span>',
		},
		{
			title: "İşlem",
			headerSort: false,
			width: 170,
			formatter: () =>
				`<button class="btn btn-sm" data-act="detail">Detay</button> <button class="btn btn-sm" data-act="suspend">Askı</button>`,
			cellClick: (e, cell) => {
				const row = cell.getRow().getData();
				if (e.target.dataset.act === "suspend") {
					if (!hasPerm("users.suspend"))
						return toast("Bu işlem için yetkiniz yok (403).");
					performAdminAction({
						module: "users",
						body: {
							action: row.isSuspended ? "unsuspend" : "suspend",
							user_id: row.id,
						},
						reasonTitle: `${row.fullName}: ${row.isSuspended ? "askıyı kaldır" : "askıya al"}`,
						preview: () => {
							const u = state.data.users.find((x) => x.id === row.id);
							u.isSuspended = !u.isSuspended;
						},
						success: `${row.fullName} durumu güncellendi.`,
					});
				} else if (e.target.dataset.act === "detail") {
					openModal(
						row.fullName,
						`
						<p><b>E-posta:</b> ${esc(row.maskedEmail)} · <b>Tel:</b> ${esc(row.maskedPhone)}</p>
						<p><b>SMS OTP Onayı:</b> ${!row.hasPhone ? "Telefon yok" : row.phoneOtpVerified ? "Doğrulandı" : "İnceleme gerekli"}</p>
						<p><b>Havuz Durumları:</b> ${esc(row.escrowStates.join(", ") || "Yok")}</p>
						${
							hasPerm("users.phone_review") &&
							row.hasPhone &&
							!row.isSuspended &&
							(!row.phoneOtpVerified || !row.isActive)
								? `<hr><p class="muted">Telefon doğrulama incelemesi (PHONE_REVIEW_REQUIRED): sahiplik doğrulandıktan sonra onaylayın veya numarayı hesaptan serbest bırakın.</p>
						<div class="row" style="gap:8px;flex-wrap:wrap;margin-bottom:10px">
							${
								row.isActive && !row.phoneOtpVerified
									? `<button type="button" class="btn btn-sm" id="m-phone-verify">Numarayı hesaba onayla (OTP)</button>`
									: ""
							}
							<button type="button" class="btn btn-sm btn-danger" id="m-phone-release">Numarayı hesaptan serbest bırak</button>
						</div>`
								: ""
						}
						<div class="field"><label>Yönetici Notu</label><input id="m-user-note" class="input" placeholder="Not yazın..."></div>
						<button type="button" class="btn btn-primary" id="m-save-note">Notu Kaydet</button>
						${
							hasPerm("users.delete") && !row.deletionRequestedAt
								? `<hr><p class="muted">Uygulama dışından (e-posta, dilekçe, KEP) gelen KVKK silme başvurusunu kaydeder; hesap KVKK kuyruğuna girer; anonimleştirme oradan ayrı bir adımdır.</p>
						<button type="button" class="btn btn-sm" id="m-record-deletion">KVKK silme talebini kaydet</button>`
								: ""
						}
					`,
						(b) => {
							b.querySelector("#m-phone-verify")?.addEventListener(
								"click",
								() => {
									closeModal();
									performAdminAction({
										module: "users",
										body: {
											action: "resolve_phone_review",
											user_id: row.id,
											resolution: "verify_owner",
										},
										reasonTitle: `${row.fullName}: SMS sahiplik doğrulama kanıtı (destek/arama)`,
										preview: () => {
											const u = state.data.users.find((x) => x.id === row.id);
											if (u) u.phoneOtpVerified = true;
										},
										success: "Numara hesaba OTP doğrulamalı olarak onaylandı.",
									});
								},
							);
							b.querySelector("#m-phone-release")?.addEventListener(
								"click",
								() => {
									closeModal();
									performAdminAction({
										module: "users",
										body: {
											action: "resolve_phone_review",
											user_id: row.id,
											resolution: "release_phone",
										},
										reasonTitle: `${row.fullName}: doğrulanmamış telefon kaydını serbest bırakma gerekçesi`,
										preview: () => {
											const u = state.data.users.find((x) => x.id === row.id);
											if (u) {
												u.phone = "";
												u.phoneOtpVerified = false;
											}
										},
										success: "Numara hesaptan serbest bırakıldı.",
									});
								},
							);
							b.querySelector("#m-record-deletion")?.addEventListener(
								"click",
								() => {
									closeModal();
									performAdminAction({
										module: "users",
										body: {
											action: "record_deletion_request",
											user_id: row.id,
										},
										reasonTitle: `${row.fullName}: başvuru kanalı ve referansı (ör. e-posta tarihi, KEP no)`,
										preview: () => {
											const u = state.data.users.find((x) => x.id === row.id);
											u.deletionRequestedAt = new Date()
												.toISOString()
												.slice(0, 19)
												.replace("T", " ");
										},
										success: "Silme talebi kaydedildi; KVKK kuyruğunda.",
									});
								},
							);
							b.querySelector("#m-save-note").addEventListener("click", () => {
								const note = b.querySelector("#m-user-note").value.trim();
								if (note.length < 3) return toast("Not boş olamaz.");
								closeModal();
								performAdminAction({
									module: "users",
									body: { action: "note", user_id: row.id, note },
									success: "Not kaydedildi (KVKK maskeli).",
								});
							});
						},
					);
				}
			},
		},
	]);

	// Live: the server's queue (its own escrow + unpaid-earnings check).
	// Preview: derived from the sample users.
	const delRows = isPreview
		? state.data.users
				.filter((u) => u.deletionRequestedAt)
				.map((u) => ({
					...u,
					blockedReason: evaluateUserDeletion(u.escrowStates).allowed
						? null
						: "ACTIVE_ESCROW_BLOCKS_DELETION",
				}))
		: (state.data.deletionQueue ?? []);
	const BLOCK_LABELS = {
		ACTIVE_ESCROW_BLOCKS_DELETION: "Engelli (havuzda para var)",
		UNPAID_EARNINGS_BLOCK_DELETION: "Engelli (ödenmemiş hak ediş)",
	};
	makeTable("table-deletion-queue", delRows, [
		{ title: "ID", field: "id", width: 64 },
		{ title: "Ad Soyad", field: "fullName" },
		{ title: "Talep Tarihi", field: "deletionRequestedAt" },
		{
			title: "Silme Kontrolü",
			field: "blockedReason",
			formatter: (c) =>
				c.getValue()
					? `<span class="pill danger">${esc(BLOCK_LABELS[c.getValue()] ?? c.getValue())}</span>`
					: '<span class="pill ok">Silinebilir</span>',
		},
		{
			title: "KVKK İşlem",
			headerSort: false,
			formatter: (c) =>
				c.getRow().getData().blockedReason
					? '<span class="pill">Beklemede</span>'
					: '<button class="btn btn-sm btn-danger">Anonimleştir</button>',
			cellClick: (_e, cell) => {
				const row = cell.getRow().getData();
				if (row.blockedReason)
					return toast(
						`${BLOCK_LABELS[row.blockedReason] ?? "Engelli"}: önce süreç tamamlanmalı (409).`,
					);
				if (!hasPerm("users.delete"))
					return toast("Yalnızca SUPER_ADMIN hesap silebilir (403).");
				performAdminAction({
					module: "users",
					body: { action: "process_deletion", user_id: row.id },
					reasonTitle: `${row.fullName}: KVKK anonimleştirme (GERİ ALINAMAZ: içerik, dosyalar ve oturumlar silinir)`,
					preview: () => {
						state.data.users = state.data.users.filter((u) => u.id !== row.id);
					},
					success: "Hesap KVKK uyumlu anonimleştirildi.",
				});
			},
		},
	]);
}

function renderKyc() {
	const rows = state.data.kyc.map((k) => ({
		...k,
		tcknMasked: maskTckn(k.tckn),
		ibanMasked: maskIban(k.iban),
	}));
	makeTable("table-kyc", rows, [
		{ title: "ID", field: "id", width: 64 },
		{ title: "Ad Soyad", field: "fullName" },
		{ title: "TCKN (Maskeli)", field: "tcknMasked" },
		{ title: "IBAN (Maskeli)", field: "ibanMasked" },
		{ title: "Durum", field: "status", width: 130 },
		{
			title: "Karar",
			headerSort: false,
			width: 170,
			formatter: () =>
				'<button class="btn btn-sm btn-ok" data-k="approve">Onayla</button> <button class="btn btn-sm btn-danger" data-k="reject">Reddet</button>',
			cellClick: (e, cell) => {
				if (!hasPerm("kyc.decide"))
					return toast("KYC kararı için yetkiniz yok (403).");
				const row = cell.getRow().getData();
				const decision = e.target.dataset.k;
				if (!decision) return;
				const target = state.data.kyc.find((x) => x.id === row.id);
				performAdminAction({
					module: "kyc",
					body: { action: "decide", kyc_id: row.id, decision },
					// The server requires a reason only for rejections.
					reasonTitle:
						decision === "reject" ? `KYC #${row.id}: reddetme gerekçesi` : "",
					preview: (reason) => {
						const check = validateKycDecision({
							currentStatus: target.status,
							decision,
							reason,
						});
						if (check.valid) target.status = check.nextStatus;
					},
					success: `KYC #${row.id}: ${decision === "reject" ? "reddedildi" : "onaylandı"}`,
				});
			},
		},
	]);
}

function renderEscrow() {
	const rows = state.data.escrow.map((r) => {
		const s = splitKurus(r.totalKurus, 1200);
		const ms = milestonesKurus(r.totalKurus);
		return {
			...r,
			reviewLabel:
				r.visitLabel ?? (r.reviewRequestedAt ? "İnceleme bekliyor" : "—"),
			collectionLabel: r.amountReview
				? `İncele · ${r.amountLabel ?? "Tahsilat farkı"}`
				: (r.amountLabel ?? "—"),
			collectedFmt: r.collectedKurus == null ? "—" : formatTl(r.collectedKurus),
			installmentFmt:
				r.installmentFeeKurus == null ? "—" : formatTl(r.installmentFeeKurus),
			totalFmt: formatTl(r.totalKurus),
			proNetFmt: formatTl(s.netKurus),
			milestonesFmt: `${r.releasedMilestones}/3 (${ms.map(formatTl).join(" / ")})`,
		};
	});
	makeTable("table-escrow", rows, [
		{ title: "İş no", field: "id", width: 82 },
		{ title: "Kod", field: "requestCode", width: 130 },
		{ title: "İş Başlığı", field: "title", minWidth: 160 },
		{ title: "İş bedeli", field: "totalFmt", width: 110 },
		{ title: "Tahsilat", field: "collectedFmt", width: 115 },
		{ title: "Taksit farkı", field: "installmentFmt", width: 115 },
		{ title: "Tutar kontrolü", field: "collectionLabel", width: 240 },
		{ title: "Usta payı (%88)", field: "proNetFmt", width: 140 },
		{ title: "Etap (%30/%40/%30)", field: "milestonesFmt", minWidth: 180 },
		{ title: "Durum", field: "escrowStatus", width: 230, tooltip: true },
		{ title: "Randevu / teslim", field: "reviewLabel", width: 205 },
		{ title: "Randevu işlemi (UTC)", field: "visitChangedAt", width: 175 },
		{
			title: "Çift İmza Talebi",
			headerSort: false,
			width: 230,
			formatter: (cell) => {
				const { escrowStatus, amountReview } = cell.getRow().getData();
				if (amountReview)
					return '<button class="btn btn-sm" data-e="AMOUNT_ACCEPT">Tutarı kabul et</button> <button class="btn btn-sm" data-e="AMOUNT_REFUND">Tam iade</button>';
				const refund =
					'<button class="btn btn-sm" data-e="ESCROW_REFUND">İade</button>';
				if (escrowStatus === "FUNDS_HELD_IN_POOL") return refund;
				if (escrowStatus !== "WORK_IN_PROGRESS") return "—";
				return `<button class="btn btn-sm" data-e="ESCROW_RELEASE">Çöz</button> ${refund}`;
			},
			cellClick: (e, cell) => {
				if (!hasPerm("escrow.request"))
					return toast("Yalnızca FINANCE manuel havuz talebi açabilir (403).");
				const row = cell.getRow().getData();
				const type = e.target.dataset.e;
				if (!type) return;
				performAdminAction({
					module: "escrow",
					body: { action: "request", type, service_request_id: row.id },
					reasonTitle: [
						row.requestCode,
						type === "AMOUNT_ACCEPT"
							? "Tahsilatı kabul et"
							: type === "ESCROW_RELEASE"
								? "Havuzu çöz"
								: "İade et",
						row.amountReview ? row.collectedFmt : row.totalFmt,
					].join(" · "),
					preview: (reason) => {
						const calc = buildEscrowApprovalRequest(
							type === "AMOUNT_ACCEPT"
								? "ESCROW_RELEASE"
								: type === "AMOUNT_REFUND"
									? "ESCROW_REFUND"
									: type,
							row.amountReview ? row.collectedKurus : row.totalKurus,
							1200,
						);
						state.data.dualApprovals.push({
							id: Date.now(),
							actionType: type,
							requestId: row.id,
							...calc,
							reason,
							status: "PENDING",
							requestedByAdminId: state.admin.id,
							requestedBy: state.admin.full_name,
						});
					},
					success: "Çift imza onay kuyruğuna eklendi.",
				});
			},
		},
	]);

	makeTable(
		"table-dual-approvals",
		state.data.dualApprovals.map((d) => ({
			...d,
			amountFmt: formatTl(d.amountKurus),
		})),
		[
			{ title: "Tür", field: "actionType", width: 150 },
			{ title: "Talep ID", field: "requestId", width: 90 },
			{ title: "Tutar", field: "amountFmt", width: 110 },
			{ title: "Talep Eden", field: "requestedBy", width: 130 },
			{ title: "Gerekçe", field: "reason", minWidth: 180 },
			{ title: "Durum", field: "status", width: 100 },
			{
				title: "2. Onay",
				headerSort: false,
				width: 120,
				formatter: (cell) =>
					cell.getRow().getData().status === "EXECUTING"
						? '<button class="btn btn-sm btn-primary">Kurtar</button>'
						: '<button class="btn btn-sm btn-primary">Onayla</button>',
				cellClick: (_e, cell) => {
					const row = cell.getRow().getData();
					const gate = evaluateDualApproval(POLICY, {
						requestedByAdminId: row.requestedByAdminId,
						approver: state.admin,
					});
					if (!gate.allowed) return toast(`Engellendi: ${gate.error} (403)`);
					performAdminAction({
						module: "escrow",
						body: {
							action: "approve",
							approval_id: row.id,
							decision: row.status === "EXECUTING" ? "recover" : "execute",
						},
						reasonTitle: `Çift imza #${row.id}: ikinci onay`,
						preview: () => {
							const t = state.data.dualApprovals.find((d) => d.id === row.id);
							t.status = "EXECUTED";
						},
						success: "Çift imza tamamlandı ve havuz güncellendi.",
					});
				},
			},
		],
	);
}

const DISPUTE_DECISION_LABELS = {
	RELEASE_FULL_TO_PRO: "Tamamı ustaya",
	PARTIAL_SETTLEMENT: "Kısmi uzlaşma",
	FULL_REFUND_TO_CUSTOMER: "Tamamı müşteriye iade",
};

const DOC_CATEGORY_LABELS = {
	DAMAGE_REPORT: "Hasar fotoğrafı",
	SITE_PHOTO: "Alan fotoğrafı",
	BEFORE_PHOTO: "Öncesi fotoğrafı",
	AFTER_PHOTO: "Sonrası fotoğrafı",
	WET_SIGNATURE: "Islak imzalı tutanak",
	CARGO_WAYBILL: "Kargo irsaliyesi",
};

/** The job's own rate when the server sent it; 1200 bps only in preview. */
const disputeFeeBps = (d) => d.feeBps ?? 1200;

/** Money a closed order still received (late 3DS success): refund and record it. */
function renderLatePayments() {
	const canRecord = hasPerm("escrow.request");
	const rows = (state.data.latePayments ?? []).map((p) => ({
		...p,
		amountFmt: formatTl(p.amountKurus),
	}));
	makeTable("table-late-payments", rows, [
		{ title: "Tarih", field: "paidAt", width: 150 },
		{ title: "İş #", field: "serviceRequestId", width: 70 },
		{ title: "İş", field: "title", minWidth: 160 },
		{ title: "Sağlayıcı ref.", field: "providerReference", width: 170 },
		{ title: "Tutar", field: "amountFmt", width: 110 },
		{
			title: "İşlem",
			headerSort: false,
			width: 150,
			formatter: () =>
				canRecord
					? '<button class="btn btn-sm btn-primary">İade edildi</button>'
					: '<span class="muted">FINANCE kaydeder</span>',
			cellClick: (_e, cell) => {
				if (!canRecord) return;
				const p = cell.getRow().getData();
				openModal(
					`${p.providerReference}: iadeyi kaydet`,
					`<p>${esc(p.title)} · <strong>${formatTl(p.amountKurus)}</strong></p>
					<p class="muted">Önce sağlayıcı panelinden (PayTR) bu ödemenin tamamını iade edin. Buradan para gönderilmez; yalnız kayıt tutulur.</p>
					<div class="field"><label>Sağlayıcının iade numarası</label>
					<input id="m-late-ref" class="input" autocomplete="off"></div>
					<button type="button" class="btn btn-primary" id="m-late-ok">Devam</button>`,
					(body) => {
						body.querySelector("#m-late-ok").addEventListener("click", () => {
							const ref = body.querySelector("#m-late-ref").value.trim();
							if (!/^[A-Za-z0-9_\-.:/]{4,120}$/.test(ref))
								return toast("İade numarası 4-120 karakter olmalı.");
							closeModal();
							performAdminAction({
								module: "escrow",
								body: {
									action: "mark_late_refunded",
									transaction_id: p.id,
									refund_reference: ref,
								},
								reasonTitle: `${p.providerReference}: ${formatTl(p.amountKurus)} iade edildi`,
								preview: () => {
									state.data.latePayments = state.data.latePayments.filter(
										(x) => x.id !== p.id,
									);
								},
								success: "İade kaydedildi.",
							});
						});
					},
				);
			},
		},
	]);
}

function renderDisputes() {
	const rows = state.data.disputes.map((d) => {
		const suggested =
			d.suggestedDecision ??
			suggestDisputeDecision(
				d.totalKurus,
				d.evidence,
				d.completionPct,
				disputeFeeBps(d),
			).decision;
		return {
			...d,
			totalFmt: formatTl(d.totalKurus),
			evidenceFmt:
				[
					d.evidence.wetSignature ? "Islak İmza" : null,
					d.evidence.cargoWaybill ? "Kargo" : null,
					d.evidence.beforePhoto && d.evidence.afterPhoto
						? "Öncesi/Sonrası Foto"
						: null,
				]
					.filter(Boolean)
					.join(", ") || "Yetersiz",
			suggestedDecision: suggested,
			suggestedLabel: DISPUTE_DECISION_LABELS[suggested] ?? suggested,
		};
	});
	makeTable("table-disputes", rows, [
		{ title: "Kod", field: "requestCode", width: 130 },
		{ title: "İş", field: "title", minWidth: 160 },
		{ title: "Tutar", field: "totalFmt", width: 110 },
		{ title: "Kanıtlar", field: "evidenceFmt", minWidth: 160 },
		{ title: "Sistem Önerisi", field: "suggestedLabel", width: 175 },
		{
			title: "Nihai Karar",
			headerSort: false,
			width: 130,
			formatter: (c) =>
				c.getRow().getData().openApprovalId
					? '<span class="pill">Onay bekliyor</span>'
					: '<button class="btn btn-sm btn-primary">İncele ve karar ver</button>',
			cellClick: (_e, cell) => {
				const row = cell.getRow().getData();
				if (row.openApprovalId)
					return toast(
						"Bu iş için ikinci FINANCE onayı bekleyen bir karar var (Escrow > Çift imza).",
					);
				openDisputeDecision(row.id);
			},
		},
	]);
	renderDisputeDecisions();
}

/**
 * Dispute review: the case, the evidence files, the system suggestion and a
 * decision the admin chooses. The split shown is a preview with the job's
 * rate; the server recomputes it and opens a four-eyes approval.
 */
function openDisputeDecision(id) {
	const d = state.data.disputes.find((x) => x.id === id);
	if (!d) return;
	const canDecide = hasPerm("disputes.decide");
	const feeBps = disputeFeeBps(d);
	const suggested =
		d.suggestedDecision ??
		suggestDisputeDecision(d.totalKurus, d.evidence, d.completionPct, feeBps)
			.decision;
	const c = d.caseInfo;
	const caseHtml = c
		? `<p><strong>Müşterinin itirazı:</strong> ${esc(c.reasonLabel)}${c.disputedAt ? ` · ${esc(c.disputedAt)}` : ""}</p>
		<p style="white-space:pre-wrap">${esc(c.description)}</p>
		<p><strong>Ustanın yanıtı:</strong> ${c.proReply ? `<span style="white-space:pre-wrap">${esc(c.proReply)}</span>` : '<span class="muted">Henüz yanıt yok.</span>'}</p>`
		: '<p class="muted">İtiraz kaydı bulunamadı (eski kayıt).</p>';
	const docs = d.documents ?? [];
	const docsHtml = docs.length
		? `<ul>${docs
				.map(
					(doc) =>
						`<li>${
							isPreview
								? esc(DOC_CATEGORY_LABELS[doc.category] ?? doc.category)
								: `<a href="../api/admin/disputes.php?action=document&amp;id=${doc.id}" target="_blank" rel="noopener">${esc(DOC_CATEGORY_LABELS[doc.category] ?? doc.category)}</a>`
						} <span class="muted">${esc(doc.createdAt)}</span></li>`,
				)
				.join("")}</ul>`
		: '<p class="muted">Yüklenmiş kanıt dosyası yok.</p>';
	const options = Object.entries(DISPUTE_DECISION_LABELS)
		.map(
			([value, label]) =>
				`<label style="display:block;margin:4px 0"><input type="radio" name="dd-decision" value="${value}"${value === suggested ? " checked" : ""}${canDecide ? "" : " disabled"}> ${esc(label)}${value === suggested ? ' <span class="pill blue">Sistem önerisi</span>' : ""}</label>`,
		)
		.join("");
	openModal(
		`${d.requestCode} · ${d.title}`,
		`<p>Havuzdaki tutar: <strong>${formatTl(d.totalKurus)}</strong> · Komisyon: %${(feeBps / 100).toLocaleString("tr-TR")}</p>
		${caseHtml}
		<h3 style="margin:12px 0 4px">Kanıtlar</h3>
		${docsHtml}
		<h3 style="margin:12px 0 4px">Karar</h3>
		${options}
		<div class="field" id="dd-pct-wrap" style="margin:6px 0">
			<label>Ustanın tamamladığı oran (%1-99)
			<input type="number" id="dd-pct" class="input" min="1" max="99" step="1" value="${d.completionPct && d.completionPct < 100 ? d.completionPct : 50}"${canDecide ? "" : " disabled"}></label>
		</div>
		<p id="dd-split" aria-live="polite"></p>
		${
			canDecide
				? `<div class="field"><label>Gerekçe (en az 10 karakter, denetim kaydına yazılır)</label>
		<textarea id="dd-reason" class="input" rows="3" style="width:100%"></textarea></div>
		<p class="muted">Karar hemen uygulanmaz: ikinci bir FINANCE yöneticisi onaylayınca para hareket eder.</p>
		<button type="button" class="btn btn-primary" id="dd-submit">Kararı onaya gönder</button>`
				: '<p class="muted">Karar vermek için FINANCE rolü gerekir.</p>'
		}`,
		(body) => {
			const pctWrap = body.querySelector("#dd-pct-wrap");
			const pctInput = body.querySelector("#dd-pct");
			const splitEl = body.querySelector("#dd-split");
			const decision = () =>
				body.querySelector('input[name="dd-decision"]:checked')?.value;
			const pct = () => Number.parseInt(pctInput.value, 10);
			const settlement = () => {
				try {
					return buildDisputeSettlement(
						decision(),
						d.totalKurus,
						pct(),
						feeBps,
					);
				} catch {
					return null;
				}
			};
			const refresh = () => {
				pctWrap.style.display =
					decision() === "PARTIAL_SETTLEMENT" ? "" : "none";
				const s = settlement();
				splitEl.innerHTML = s
					? `Müşteriye iade: <strong>${formatTl(s.customerRefundKurus)}</strong> · Ustaya: <strong>${formatTl(s.proPayoutKurus)}</strong> · Platform: <strong>${formatTl(s.platformFeeKurus)}</strong>`
					: '<span class="pill danger">Oran 1 ile 99 arasında olmalı.</span>';
			};
			for (const r of body.querySelectorAll('input[name="dd-decision"]'))
				r.addEventListener("change", refresh);
			pctInput.addEventListener("input", refresh);
			refresh();
			body.querySelector("#dd-submit")?.addEventListener("click", async () => {
				const s = settlement();
				if (!s) return toast("Kısmi uzlaşma için %1-99 arası oran girin.");
				const reason = body.querySelector("#dd-reason").value.trim();
				if (reason.length < 10)
					return toast("En az 10 karakterlik gerekçe yazın.");
				closeModal();
				await performAdminAction({
					module: "disputes",
					body: {
						action: "decide",
						service_request_id: d.id,
						final_decision: s.decision,
						completion_pct: s.decision === "PARTIAL_SETTLEMENT" ? pct() : 0,
						reason,
					},
					preview: () => {
						d.openApprovalId = -1;
					},
					success: `Karar onaya gönderildi: ${DISPUTE_DECISION_LABELS[s.decision]} (Usta: ${formatTl(s.proPayoutKurus)}, İade: ${formatTl(s.customerRefundKurus)}). İkinci FINANCE onayı bekleniyor.`,
				});
			});
		},
	);
}

/** Decisions already executed (escrow_dispute_decisions), newest first. */
function renderDisputeDecisions() {
	const rows = (state.data.disputeDecisions ?? []).map((x) => ({
		...x,
		finalLabel: DISPUTE_DECISION_LABELS[x.finalDecision] ?? x.finalDecision,
		suggestedLabel:
			DISPUTE_DECISION_LABELS[x.suggestedDecision] ?? x.suggestedDecision,
		refundFmt: formatTl(x.customerRefundKurus),
		proFmt: formatTl(x.proPayoutKurus),
	}));
	makeTable("table-dispute-decisions", rows, [
		{ title: "Tarih", field: "createdAt", width: 150 },
		{ title: "İş #", field: "requestId", width: 70 },
		{ title: "Karar", field: "finalLabel", width: 160 },
		{ title: "Öneri", field: "suggestedLabel", width: 160 },
		{ title: "İade", field: "refundFmt", width: 110 },
		{ title: "Ustaya", field: "proFmt", width: 110 },
		{ title: "Gerekçe", field: "reason", minWidth: 180 },
		{ title: "Karar veren", field: "decidedBy", width: 140 },
	]);
}

function renderTenders() {
	const canSeeSealed = hasPerm("tenders.view_sealed");
	document.getElementById("sealed-notice-pill").textContent = canSeeSealed
		? "Yetkili Görünüm: Kapalı Zarf Açık"
		: "Kısıtlı Görünüm: Tutarlar Maskeli";
	const rows = state.data.tenders.map((t) => ({
		...t,
		// Live rows carry only the count; preview rows carry sample bids.
		bidsTotal: t.bids.length || t.bidsCount,
	}));
	makeTable("table-tenders", rows, [
		{ title: "Kod", field: "tenderCode", width: 100 },
		{ title: "Başlık", field: "title", minWidth: 180 },
		{ title: "Şehir", field: "city", width: 100 },
		{ title: "Durum", field: "status", width: 165 },
		{
			title: "Kapalı Zarf Teklifler",
			field: "bidsTotal",
			minWidth: 220,
			headerSort: false,
			formatter: (c) => {
				const n = c.getValue();
				if (!n) return '<span class="muted">Teklif yok</span>';
				return canSeeSealed
					? `${n} teklif <button class="btn btn-sm" data-t="bids">Teklifleri aç</button>`
					: `${n} teklif <span class="pill">Tutarlar gizli</span>`;
			},
			cellClick: (e, cell) => {
				if (e.target.dataset?.t !== "bids") return;
				openSealedBids(cell.getRow().getData());
			},
		},
	]);
}

/**
 * Sealed bids of one tender, cheapest first. Fetched on demand: every
 * opening is written to the audit log (SEALED_BIDS_VIEWED).
 */
async function openSealedBids(t) {
	if (!hasPerm("tenders.view_sealed"))
		return toast("Kapalı zarf tutarlarını görme yetkiniz yok (403).");
	let bids = t.bids;
	if (!isPreview) {
		try {
			const res = await adminApi("tenders", {
				query: { action: "bids", tender_id: t.id },
			});
			bids = (res.rows ?? []).map(mapSealedBid);
		} catch (err) {
			return toast(`Teklifler yüklenemedi: ${err.message}`);
		}
	}
	bids = [...bids].sort((a, b) => a.grandTotalKurus - b.grandTotalKurus);
	const rowsHtml = bids
		.map(
			(b, i) => `<tr>
			<td>${i === 0 ? '<span class="pill ok">En düşük</span> ' : ""}${esc(b.supplierCompanyTitle)}<br><span class="muted">${esc(b.proformaRefCode)}</span></td>
			<td style="text-align:right">${formatTl(b.grandTotalKurus)}</td>
			<td style="text-align:right">${b.supplierNetKurus ? formatTl(b.supplierNetKurus) : "-"}</td>
			<td>${b.warrantyMonths ? `${b.warrantyMonths} ay` : "-"}</td>
			<td>${b.deliveryDays ? `${b.deliveryDays} gün` : "-"}</td>
			<td>${esc(b.status ?? "")}</td>
		</tr>`,
		)
		.join("");
	openModal(
		`${t.tenderCode} · ${t.title}`,
		bids.length
			? `<p class="muted">Bu görüntüleme denetim kaydına yazıldı.</p>
		<div style="overflow-x:auto"><table class="plain-table" style="width:100%;border-collapse:collapse">
			<thead><tr><th style="text-align:left">Tedarikçi</th><th>Toplam (KDV dahil)</th><th>Tedarikçi net</th><th>Garanti</th><th>Teslim</th><th>Durum</th></tr></thead>
			<tbody>${rowsHtml}</tbody>
		</table></div>`
			: '<p class="muted">Bu ihaleye teklif yok.</p>',
	);
}

function renderLive() {
	const cycles = detectGiftCycles(
		state.data.gifts.map((g) => ({ sender: g.sender, streamer: g.streamer })),
	);
	document.getElementById("gift-cycle-alert").textContent =
		cycles.length > 0
			? `${cycles.length} Şüpheli Hediye Döngüsü Tespit Edildi!`
			: "Şüpheli Döngü Yok";

	makeTable(
		"table-live-streams",
		state.data.streams.map((s) => ({
			...s,
			netFmt: formatTl(s.creatorNetKurus),
		})),
		[
			{ title: "Kod", field: "streamCode", width: 100 },
			{ title: "Usta", field: "streamerName", width: 150 },
			{ title: "Yayın Başlığı", field: "workTitle", minWidth: 180 },
			{ title: "İzleyici", field: "viewerCount", width: 85 },
			{ title: "Jeton", field: "totalCoins", width: 85 },
			{ title: "Usta Net", field: "netFmt", width: 105 },
			{ title: "Durum", field: "status", width: 105 },
			{
				title: "İşlem",
				headerSort: false,
				width: 100,
				formatter: () =>
					'<button class="btn btn-sm btn-danger">Durdur</button>',
				cellClick: (_e, cell) => {
					if (!hasPerm("live.suspend"))
						return toast("Yayın durdurma yetkiniz yok (403).");
					const row = cell.getRow().getData();
					performAdminAction({
						module: "live",
						body: { action: "suspend", stream_id: row.id },
						reasonTitle: `${row.streamCode}: yayını durdur`,
						preview: () => {
							const t = state.data.streams.find((x) => x.id === row.id);
							t.status = "SUSPENDED";
						},
						success: `${row.streamCode} durduruldu (SUSPENDED).`,
					});
				},
			},
		],
	);

	makeTable(
		"table-live-gifts",
		state.data.gifts.map((g) => ({
			...g,
			grossFmt: formatTl(g.grossKurus),
			netFmt: formatTl(g.creatorNetKurus),
			feeFmt: formatTl(g.platformFeeKurus),
		})),
		[
			{ title: "Makbuz", field: "receipt", width: 110 },
			{ title: "Meslek", field: "clusterCode", width: 140 },
			{ title: "Hediye", field: "giftCode", width: 140 },
			{ title: "Brüt", field: "grossFmt", width: 100 },
			{ title: "Usta (%85)", field: "netFmt", width: 105 },
			{ title: "Platform (%15)", field: "feeFmt", width: 115 },
		],
	);
}

/**
 * Calls an admin API module. Sends the admin CSRF header on POST, plus an
 * Idempotency-Key (money-moving endpoints require one:
 * require_idempotency_key): the caller's `idemKey` when it re-sends the same
 * action, else a fresh one. Throws with the server message so callers can
 * toast it; a request that got no answer at all is marked `err.network`.
 */
async function adminApi(
	module,
	{ method = "GET", query = {}, body, idemKey } = {},
) {
	const qs = new URLSearchParams(query).toString();
	let res;
	try {
		res = await fetch(`../api/admin/${module}.php${qs ? `?${qs}` : ""}`, {
			method,
			headers:
				method === "GET"
					? {}
					: {
							"Content-Type": "application/json",
							"X-Admin-CSRF": state.csrf,
							"Idempotency-Key": idemKey ?? crypto.randomUUID(),
						},
			body: body ? JSON.stringify(body) : undefined,
		});
	} catch (err) {
		// No answer: the request may or may not have reached the server.
		err.network = true;
		throw err;
	}
	const data = await res.json().catch(() => ({}));
	// Idle/absolute timeout or revoked session: say so and go back to login.
	if (res.status === 401 && !isPreview) {
		toast("Oturum süresi doldu; yeniden giriş yapmanız gerekiyor.");
		setTimeout(() => window.location.replace("login.html"), 1500);
	}
	if (!res.ok || data.success === false) {
		throw new Error(data.message || data.error || `HTTP ${res.status}`);
	}
	return data;
}

/** Loads every module from api/admin/*.php (preview mode keeps sample data). */
async function loadAll() {
	if (isPreview) return;
	const { data, errors } = await loadLiveData(
		adminApi,
		hasPerm,
		EMPTY_LIVE_DATA,
	);
	state.data = data;
	if (errors.length) toast(`Bazı modüller yüklenemedi: ${errors.join(" · ")}`);
}

function renderAll() {
	bindSupport({
		api: adminApi,
		preview: isPreview,
		allowed: hasPerm("support.resolve"),
		toast,
	});
	renderDashboard();
	renderUsers();
	renderKyc();
	renderEscrow();
	renderLatePayments();
	renderDisputes();
	renderTenders();
	renderLive();
	renderModeration();
	renderFinance();
	renderSettings();
	renderAudit();
	renderCrashes();
	renderFeedStats();
	renderAdmins();
}

/** Modal asking for the audit-log reason; resolves null when cancelled. */
function askReason(title, minLength = 10) {
	return new Promise((resolve) => {
		let done = false;
		openModal(
			title,
			`<div class="field"><label>Gerekçe (en az ${minLength} karakter, denetim kaydına yazılır)</label>
			<textarea id="m-reason" class="input" rows="3" style="width:100%"></textarea></div>
			<button type="button" class="btn btn-primary" id="m-reason-ok">Onayla</button>`,
			(body) => {
				const input = body.querySelector("#m-reason");
				input.focus();
				body.querySelector("#m-reason-ok").addEventListener("click", () => {
					const v = input.value.trim();
					if (v.length < minLength)
						return toast(`En az ${minLength} karakterlik gerekçe yazın.`);
					done = true;
					closeModal();
					resolve(v);
				});
				// Closing the modal without confirming cancels the action.
				document.getElementById("modal-close-btn").addEventListener(
					"click",
					() => {
						if (!done) resolve(null);
					},
					{ once: true },
				);
			},
		);
	});
}

/**
 * Runs an admin action: asks for a reason when needed, POSTs it to the API
 * (or applies `preview` locally in preview mode), reloads and re-renders.
 * One Idempotency-Key per action: the three requests the server replays by
 * key are re-sent once with it when the answer is lost.
 */
async function performAdminAction({
	module,
	body,
	reasonTitle,
	reasonMin = 10,
	preview,
	success,
}) {
	let reason = "";
	if (reasonTitle) {
		reason = await askReason(reasonTitle, reasonMin);
		if (reason === null) return false;
	}
	try {
		if (isPreview) {
			preview?.(reason);
		} else {
			await sendWithIdempotentRetry({
				module,
				action: body?.action,
				newKey: () => crypto.randomUUID(),
				send: (idemKey) =>
					adminApi(module, {
						method: "POST",
						body: reason ? { ...body, reason } : body,
						idemKey,
					}),
			});
			await loadAll();
		}
		renderAll();
		if (success) toast(success);
		return true;
	} catch (err) {
		toast(`İşlem başarısız: ${err.message}`);
		return false;
	}
}

function renderModeration() {
	makeTable("table-moderation", state.data.moderation, [
		{ title: "ID", field: "id", width: 64 },
		{ title: "Tür", field: "targetType", width: 120 },
		{
			title: "İçerik",
			field: "targetTitle",
			minWidth: 160,
			formatter: (cell) => {
				const d = cell.getRow().getData();
				return `${d.videoUrl ? "▶ " : ""}${esc(d.targetTitle || `#${d.targetId}`)}`;
			},
		},
		{ title: "Sebep", field: "reasonCode", width: 165 },
		{ title: "Detay", field: "details", minWidth: 180 },
		{ title: "Durum", field: "status", width: 95 },
		{
			title: "Karar",
			headerSort: false,
			width: 110,
			formatter: () =>
				'<button class="btn btn-sm" data-m="review">İncele</button>',
			cellClick: (e, cell) => {
				if (e.target.dataset.m !== "review") return;
				openModerationReview(cell.getRow().getData().id);
			},
		},
	]);
}

/** Review modal: watch the reported video, write a reason, decide. */
function openModerationReview(reportId) {
	const target = state.data.moderation.find((m) => m.id === reportId);
	if (!target) return;
	const canAct = hasPerm("moderation.act");
	const media = target.videoUrl
		? `<video src="${esc(target.videoUrl)}" controls muted playsinline preload="metadata" style="width:100%;max-height:360px;background:#000;border-radius:8px"></video>`
		: '<p class="muted">Bu şikâyet için önizlenecek video yok.</p>';
	openModal(
		`Şikâyet #${target.id} · ${esc(target.targetType)}`,
		`${media}
		<p><strong>${esc(target.targetTitle || `#${target.targetId}`)}</strong></p>
		<p>Sebep: ${esc(target.reasonCode)} · Bildiren: ${esc(target.reporterName || "-")}</p>
		<p>${esc(target.details || "")}</p>
		${
			canAct
				? `<label>Gerekçe (denetim kaydına yazılır)
			<textarea id="mod-reason" rows="3" style="width:100%"></textarea></label>
		<div style="display:flex;gap:8px;flex-wrap:wrap;margin-top:10px">
			<button class="btn btn-sm" data-m="hide">Gizle</button>
			<button class="btn btn-sm btn-danger" data-m="delete">Sil</button>
			<button class="btn btn-sm" data-m="warn">Uyar</button>
			<button class="btn btn-sm" data-m="dismiss">Reddet</button>
		</div>`
				: '<p class="muted">Karar vermek için moderasyon yetkisi gerekir.</p>'
		}`,
		(body) => {
			body.querySelectorAll("button[data-m]").forEach((btn) => {
				btn.addEventListener("click", () =>
					decideModeration(target, btn.dataset.m, body),
				);
			});
		},
	);
}

async function decideModeration(target, decision, body) {
	const reason = body.querySelector("#mod-reason")?.value.trim() || "";
	if (reason.length < 5) return toast("En az 5 karakterlik gerekçe yazın.");
	const local = resolveModerationDecision(decision, target.status);
	if (!local.valid) return toast(`Geçersiz karar: ${local.error}`);
	const buttons = body.querySelectorAll("button[data-m]");
	for (const b of buttons) b.disabled = true;
	try {
		if (isPreview) {
			target.status = local.nextStatus;
		} else {
			await adminApi("moderation", {
				method: "POST",
				body: { action: "act", report_id: target.id, decision, reason },
			});
			await loadAll();
		}
		closeModal();
		renderModeration();
		renderDashboard();
		toast(`Şikâyet #${target.id}: ${local.nextStatus}`);
	} catch (err) {
		toast(`Karar kaydedilemedi: ${err.message}`);
		for (const b of buttons) b.disabled = false;
	}
}

function downloadCsv(filename, rows) {
	if (!rows.length) return;
	const headers = Object.keys(rows[0]);
	const lines = [
		headers.join(";"),
		...rows.map((r) => headers.map((h) => csvSafeCell(r[h])).join(";")),
	];
	const blob = new Blob([`\uFEFF${lines.join("\n")}`], {
		type: "text/csv;charset=utf-8;",
	});
	const a = document.createElement("a");
	a.href = URL.createObjectURL(blob);
	a.download = filename;
	a.click();
}

function showFinanceJob(id) {
	return bindFinanceJob({
		api: adminApi,
		open: openModal,
		close: closeModal,
		toast,
		escape: esc,
		submit: performAdminAction,
		canEdit: hasPerm("finance.payout_create"),
		adminId: state.admin.id,
		preview: isPreview,
	})(id);
}
document
	.getElementById("finance-job-form")
	.addEventListener("submit", (event) => {
		event.preventDefault();
		showFinanceJob(Number(document.getElementById("finance-job-id").value));
	});

function renderFinance() {
	const openCases = document.getElementById("open-chargebacks");
	openCases.replaceChildren();
	for (const item of state.data.openChargebacks ?? []) {
		const link = document.createElement("button");
		link.type = "button";
		link.className = "btn btn-sm";
		link.textContent = `Kart itirazı · İş #${item.job_id} · ${formatTl(item.claimed_kurus)} · Sorumlu #${item.owner_id}`;
		link.onclick = () => showFinanceJob(Number(item.job_id));
		openCases.append(link);
	}
	makeTable(
		"table-finance-payable",
		state.data.payable.map((p) => ({
			...p,
			grossFmt: formatTl(p.grossKurus),
			netFmt: formatTl(p.proNetKurus),
			feeFmt: formatTl(p.platformFeeKurus),
			bankFmt:
				p.bankNetKurus == null ? "Belge bekliyor" : formatTl(p.bankNetKurus),
			taxFmt: p.withheldKurus == null ? "—" : formatTl(p.withheldKurus),
			costFmt: p.providerFeeKurus == null ? "—" : formatTl(p.providerFeeKurus),
		})),
		[
			{
				formatter: "rowSelection",
				titleFormatter: "rowSelection",
				hozAlign: "center",
				headerSort: false,
				width: 44,
			},
			{ title: "İş Kodu", field: "requestCode", width: 130 },
			{ title: "Usta", field: "masterName", minWidth: 140 },
			{ title: "Brüt", field: "grossFmt", width: 110 },
			{ title: "Usta payı", field: "netFmt", width: 120 },
			{ title: "Komisyon", field: "feeFmt", width: 120 },
			{ title: "Tevkifat", field: "taxFmt", width: 110 },
			{ title: "Masraf", field: "costFmt", width: 110 },
			{ title: "Banka neti", field: "bankFmt", width: 140 },
			{
				title: "Mutabakat",
				width: 120,
				headerSort: false,
				formatter: () => '<button class="btn btn-sm">İncele</button>',
				cellClick: (_, cell) => showFinanceJob(cell.getRow().getData().jobId),
			},
		],
		{ selectableRows: true },
	);
	renderPayoutBatches();
	makeTable(
		"table-finance-commission",
		aggregateGiftSplit(state.data.gifts).map((c) => ({
			...c,
			grossFmt: formatTl(c.grossKurus),
			feeFmt: formatTl(c.platformFeeKurus),
		})),
		[
			{ title: "Kaynak / Küme", field: "clusterCode" },
			{ title: "Brüt", field: "grossFmt" },
			{ title: "Komisyon", field: "feeFmt" },
		],
	);
	makeTable(
		"table-finance-efatura",
		state.data.efatura.map((f) => ({
			...f,
			amountFmt: formatTl(f.amountKurus),
		})),
		[
			{ title: "İş", field: "requestCode", width: 130 },
			{ title: "Tutar", field: "amountFmt", width: 105 },
			{ title: "Durum", field: "status", width: 100 },
			{ title: "UUID", field: "uuid" },
		],
	);
}

document
	.getElementById("export-payable-csv-btn")
	.addEventListener("click", () => {
		if (!hasPerm("finance.export"))
			return toast("Dışa aktarım yetkiniz yok (403).");
		downloadCsv("ustanomi-hakedis.csv", state.data.payable);
	});
document
	.getElementById("export-commission-csv-btn")
	.addEventListener("click", () => {
		if (!hasPerm("finance.export"))
			return toast("Dışa aktarım yetkiniz yok (403).");
		downloadCsv("ustanomi-komisyon.csv", aggregateGiftSplit(state.data.gifts));
	});

const reportDay = document.getElementById("paytr-report-day");
reportDay.value = new Intl.DateTimeFormat("sv-SE", {
	timeZone: "Europe/Istanbul",
}).format(new Date());
document
	.getElementById("export-paytr-btn")
	.addEventListener("click", async () => {
		if (isPreview) return toast("Önizlemede PayTR raporu oluşturulmaz.");
		if (!hasPerm("finance.export")) return toast("Rapor indirme yetkiniz yok.");
		const day = reportDay.value;
		if (!day) return toast("Rapor günü seçin.");
		try {
			const response = await fetch(
				`../api/admin/finance.php?action=export&report=paytr&day=${encodeURIComponent(day)}`,
			);
			if (
				!response.ok ||
				!response.headers.get("Content-Type")?.includes("text/csv")
			)
				return toast("PayTR raporu alınamadı.");
			const file = await response.blob();
			if (file.size <= 3) return toast("Bu gün için tahsilat kaydı yok.");
			const a = document.createElement("a");
			a.href = URL.createObjectURL(file);
			a.download = `ustanomi-paytr-${day}.csv`;
			a.click();
			URL.revokeObjectURL(a.href);
		} catch {
			toast("PayTR raporu alınamadı.");
		}
	});

// --- Payout batches: create -> approve (four eyes) -> bank file -> paid ---

const PAYOUT_STATUS_LABEL = {
	PENDING_APPROVAL: "Onay bekliyor",
	APPROVED: "Onaylandı, ödenecek",
	PAID: "Ödendi",
	CANCELLED: "İptal",
};

function renderPayoutBatches() {
	const batches = state.data.batches ?? [];
	const sum = (status) => {
		const entries = batches.filter((b) => b.status === status);
		if (entries.some((b) => b.bankNetKurus == null)) return "Eski kayıt var";
		return formatTl(entries.reduce((t, b) => t + b.bankNetKurus, 0));
	};
	document.getElementById("payout-batches-summary").textContent =
		`Ödenen ${sum("PAID")} · Onaylı ${sum("APPROVED")} · Onay bekleyen ${sum("PENDING_APPROVAL")}`;
	makeTable(
		"table-payout-batches",
		batches.map((b) => ({
			...b,
			statusLabel: PAYOUT_STATUS_LABEL[b.status] ?? b.status,
			netFmt: b.bankNetKurus == null ? "Eski kayıt" : formatTl(b.bankNetKurus),
		})),
		[
			{ title: "Paket", field: "batchCode", minWidth: 150 },
			{ title: "Durum", field: "statusLabel", width: 135 },
			{ title: "Kalem", field: "itemsCount", width: 60 },
			{ title: "Banka neti", field: "netFmt", width: 110 },
			{ title: "Onaylayan", field: "approvedBy", width: 100 },
			{ title: "Ödeme", field: "paidAt", width: 115 },
			{ title: "Banka Ref.", field: "bankReference", width: 105 },
			{
				title: "İşlem",
				width: 175,
				headerSort: false,
				formatter: (cell) => {
					const b = cell.getRow().getData();
					if (b.status === "PENDING_APPROVAL")
						return `<button class="btn btn-sm" data-act="approve">Onayla</button>`;
					if (b.status === "APPROVED")
						return `<button class="btn btn-sm" data-act="file">Banka dosyası</button> <button class="btn btn-sm btn-primary" data-act="paid">Ödendi</button>`;
					return "";
				},
				cellClick: (e, cell) => {
					const act = e.target.dataset.act;
					if (!act) return;
					if (!hasPerm("finance.payout_approve"))
						return toast("Bu işlem için yetkiniz yok (403).");
					const b = cell.getRow().getData();
					if (act === "approve") approvePayoutBatch(b);
					else if (act === "file") downloadPayoutBankFile(b);
					else if (act === "paid") markPayoutBatchPaid(b);
				},
			},
		],
	);
}

function findBatch(id) {
	return state.data.batches.find((x) => x.id === id);
}

function approvePayoutBatch(b) {
	performAdminAction({
		module: "finance",
		body: { action: "payout_approve", batch_id: b.id },
		reasonTitle: `${b.batchCode}: ödeme paketini onayla`,
		preview: () => {
			const x = findBatch(b.id);
			x.status = "APPROVED";
			x.approvedBy = "Siz";
		},
		success: `${b.batchCode} onaylandı. Banka dosyasını indirebilirsiniz.`,
	});
}

async function downloadPayoutBankFile(b) {
	if (isPreview) return toast("Önizleme modunda banka dosyası indirilmez.");
	try {
		const res = await fetch(
			`../api/admin/finance.php?action=payout_bank_file&batch_id=${encodeURIComponent(b.id)}`,
		);
		if ((res.headers.get("Content-Type") ?? "").includes("application/json")) {
			const data = await res.json().catch(() => ({}));
			if (data.error === "PAYOUT_PROFILE_MISSING")
				return toast(
					`Hakediş profili eksik usta(lar): ${(data.master_ids ?? []).join(", ")}. Dosya üretilmedi.`,
				);
			return toast(
				`Dosya indirilemedi: ${data.message || data.error || res.status}`,
			);
		}
		const a = document.createElement("a");
		a.href = URL.createObjectURL(await res.blob());
		a.download = `ustanomi-banka-${b.batchCode}.csv`;
		a.click();
		URL.revokeObjectURL(a.href);
		toast("Banka dosyası indirildi (tam IBAN içerir, güvenli saklayın).");
	} catch (err) {
		toast(`Dosya indirilemedi: ${err.message}`);
	}
}

function markPayoutBatchPaid(b) {
	openModal(
		`${b.batchCode}: ödendi olarak işaretle`,
		`<div class="field"><label>Banka referansı (dekont / EFT no)</label>
		<input id="m-bank-ref" class="input" placeholder="EFT-2026-0001"></div>
		<div class="field"><label>Bankanın ödediği toplam (TL)</label>
		<input id="m-bank-paid" class="input" inputmode="decimal" placeholder="Ödenen toplamı girin"></div>
		<div class="field"><label>Bankanın geri çevirdiği kalemler (işlem no, virgülle; yoksa boş)</label>
		<input id="m-failed-tx" class="input" placeholder="örn. 801, 802"></div>
		<button type="button" class="btn btn-primary" id="m-paid-next">Devam</button>`,
		(body) => {
			body.querySelector("#m-paid-next").addEventListener("click", () => {
				const ref = body.querySelector("#m-bank-ref").value.trim();
				if (!/^[A-Za-z0-9._/-]{4,64}$/.test(ref))
					return toast("Geçerli bir banka referansı yazın (4-64 karakter).");
				let paid;
				try {
					paid = readTl(body.querySelector("#m-bank-paid").value);
				} catch (err) {
					return toast(err.message);
				}
				const failed = body
					.querySelector("#m-failed-tx")
					.value.split(",")
					.map((s) => s.trim())
					.filter(Boolean)
					.map(Number);
				if (failed.some((n) => !Number.isInteger(n) || n <= 0))
					return toast(
						"Geri çevrilen kalemler yalnızca işlem numarası olmalı.",
					);
				closeModal();
				performAdminAction({
					module: "finance",
					body: {
						action: "payout_mark_paid",
						batch_id: b.id,
						bank_reference: ref,
						bank_paid_kurus: paid,
						failed_tx_ids: failed,
					},
					reasonTitle: `${b.batchCode}: ödeme gerekçesi`,
					preview: () => {
						const x = findBatch(b.id);
						x.status = "PAID";
						x.paidAt = new Date().toISOString().slice(0, 16).replace("T", " ");
						x.bankReference = ref;
					},
					success: failed.length
						? `${b.batchCode} banka sonucu kaydedildi. ${failed.length} kalem yeniden ödeme bekliyor.`
						: `${b.batchCode} ödendi olarak işaretlendi.`,
				});
			});
		},
	);
}

document
	.getElementById("create-payout-batch-btn")
	.addEventListener("click", () => {
		if (!hasPerm("finance.payout_create"))
			return toast("Paket oluşturma yetkiniz yok (403).");
		const selected =
			state.tables["table-finance-payable"]?.getSelectedData() ?? [];
		if (!selected.length)
			return toast("Önce ödenecekler listesinden kalem seçin.");
		if (!isPreview && selected.some((r) => r.bankNetKurus == null))
			return toast("Önce seçili işlerin mutabakat kayıtlarını tamamlayın.");
		const ids = selected.map((r) => r.txId);
		performAdminAction({
			module: "finance",
			body: { action: "payout_create", tx_ids: ids },
			preview: () => {
				const net = selected.reduce((t, r) => t + r.proNetKurus, 0);
				const gross = selected.reduce((t, r) => t + r.grossKurus, 0);
				state.data.batches.unshift({
					id: Math.max(0, ...state.data.batches.map((x) => x.id)) + 1,
					batchCode: `PAY-ONIZLEME-${Date.now().toString(36).toUpperCase()}`,
					status: "PENDING_APPROVAL",
					itemsCount: ids.length,
					grossKurus: gross,
					proNetKurus: net,
					platformFeeKurus: gross - net,
					createdAt: new Date().toISOString().slice(0, 16).replace("T", " "),
					createdBy: "Siz",
					approvedBy: "",
					paidAt: "",
					bankReference: "",
				});
				state.data.payable = state.data.payable.filter(
					(p) => !ids.includes(p.txId),
				);
			},
			success: `${ids.length} kalemle ödeme paketi oluşturuldu. İkinci bir yönetici onaylamalı.`,
		});
	});

function renderSettings() {
	const gifts = getProfessionGiftCatalog("ALL").map((g) => ({
		...g,
		active: true,
		priceFmt: formatTl(g.priceKurus),
	}));
	makeTable("table-gift-catalog", gifts, [
		{ title: "Küme", field: "clusterCode", width: 135 },
		{ title: "Hediye", field: "titleTr", minWidth: 130 },
		{ title: "Jeton", field: "coins", width: 75 },
		{ title: "Fiyat", field: "priceFmt", width: 90 },
		{ title: "Aktif", field: "active", width: 70, formatter: "tickCross" },
	]);
}

document.getElementById("save-rates-btn").addEventListener("click", () => {
	if (!hasPerm("settings.edit"))
		return toast("Yalnızca SUPER_ADMIN ayar değiştirebilir (403).");
	const bps = Number(document.getElementById("setting-escrow-bps").value);
	const reason = document.getElementById("setting-reason").value.trim();
	if (reason.length < 10) return toast("En az 10 karakterlik gerekçe zorunlu.");
	const check = validateSettingChange(
		"escrow_platform_fee_bps",
		bps,
		Date.now(),
		Date.now(),
	);
	if (!check.valid) return toast(`Hata: ${check.error}`);
	if (isPreview)
		return toast(
			"Yeni oran sürümü kaydedildi (yalnızca gelecek işlemler için geçerli).",
		);
	adminApi("settings", {
		method: "POST",
		body: { action: "set", key: "escrow_platform_fee_bps", value: bps, reason },
	})
		.then(() =>
			toast(
				"Yeni oran sürümü kaydedildi (yalnızca gelecek işlemler için geçerli).",
			),
		)
		.catch((err) => toast(`Kaydedilemedi: ${err.message}`));
});

function renderAudit() {
	makeTable("table-audit", state.data.audit, [
		{ title: "Zaman", field: "createdAt", width: 155 },
		{ title: "Yönetici", field: "adminName", width: 130 },
		{ title: "Rol", field: "role", width: 115 },
		{ title: "İşlem", field: "action", minWidth: 180 },
		{ title: "Hedef", field: "targetType", width: 100 },
		{ title: "Gerekçe", field: "reason", minWidth: 180 },
	]);
}

const CRASH_KIND_LABEL = {
	flutter: "Arayüz",
	async: "Asenkron",
	platform: "Platform",
	zone: "Yakalanmamış",
};

const FEED_CLUSTER_LABEL = {
	HOME_TECH: "Ev",
	AUTO_LOGISTICS: "Oto & Lojistik",
	EVENTS_MEDIA: "Etkinlik",
	DIGITAL_AI: "Dijital",
	PERSONAL_WELLNESS: "Kişisel",
	EDUCATION: "Eğitim",
	ARTS_CREATIVE: "Sanat & Yaratıcılık",
};

/** "—" for a rate that could not be computed (no views / no watches that day). */
const dashIfNull = (v, suffix = "") => (v === null ? "—" : `${v}${suffix}`);

function renderFeedStats() {
	const fs = state.data.feedStats ?? { summary: {}, days: [], top: [] };
	const s = fs.summary ?? {};
	document.getElementById("feedstats-summary").textContent = s.rankEnabled
		? s.personalEnabled
			? "Kalite puanı + kişisel sıralama açık"
			: "Kalite puanı açık, kişisel sıralama kapalı"
		: "Kapalı: akış eski sırada (trending_score)";
	const parts = [];
	if (s.visiblePosts !== null && s.visiblePosts !== undefined)
		parts.push(
			`Görünür gönderi: ${s.visiblePosts} · puanlanan: ${s.scoredPosts ?? "—"}`,
		);
	parts.push(`Son puanlama: ${s.lastScoredAt ?? "hiç"}`);
	if (s.viewersProfiled !== null && s.viewersProfiled !== undefined)
		parts.push(`İlgi kaydı olan izleyici: ${s.viewersProfiled}`);
	if (s.personalOff !== null && s.personalOff !== undefined)
		parts.push(`Kişiselleştirmeyi kapatan: ${s.personalOff}`);
	const hls = s.hls;
	if (hls && hls.ready !== null && hls.ready !== undefined)
		parts.push(
			`HLS ${hls.enabled ? "açık" : "kapalı"}: ${hls.ready} hazır, ${hls.pending} kuyrukta, ${hls.failed} başarısız, ${hls.notQueued} kuyruğa alınmamış`,
		);
	document.getElementById("feedstats-state").textContent = parts.join(" · ");
	makeTable(
		"table-feedstats-days",
		(fs.days ?? []).map((d) => ({
			...d,
			profileRate: dashIfNull(d.profileViewsPer1000),
			requestRate: dashIfNull(d.requestsPer1000),
			completion: dashIfNull(d.completionPct, "%"),
		})),
		[
			{ title: "Gün", field: "date", width: 110 },
			{ title: "İzlenme", field: "views", width: 95 },
			{ title: "Bitirme", field: "completion", width: 90 },
			{ title: "Profil ziyareti", field: "profileViews", width: 125 },
			{ title: "/1.000", field: "profileRate", width: 80 },
			{ title: "Teklif isteği", field: "requests", width: 115 },
			{ title: "/1.000", field: "requestRate", width: 80 },
			{ title: "Beğeni", field: "likes", width: 85 },
			{ title: "Kaydetme", field: "saves", width: 95 },
			{ title: "Yorum", field: "comments", width: 80 },
			{ title: "Takip", field: "follows", width: 75 },
			{ title: "İlgilenmiyorum", field: "notInterested", width: 130 },
		],
	);
	makeTable(
		"table-feedstats-top",
		(fs.top ?? []).map((t) => ({
			...t,
			clusterLabel: FEED_CLUSTER_LABEL[t.cluster] ?? t.cluster,
			completion: dashIfNull(t.completionPct, "%"),
		})),
		[
			{ title: "Puan", field: "score", width: 85 },
			{
				title: "Gönderi",
				field: "title",
				minWidth: 220,
				formatter: "plaintext",
			},
			{ title: "Usta", field: "handle", width: 150, formatter: "plaintext" },
			{ title: "Kategori", field: "clusterLabel", width: 130 },
			{ title: "İzlenme", field: "views", width: 95 },
			{ title: "Bitirme", field: "completion", width: 90 },
			{ title: "Beğeni", field: "likes", width: 85 },
			{ title: "Yorum", field: "comments", width: 80 },
			{ title: "Teklif isteği", field: "requests", width: 115 },
			{ title: "Yüklenme", field: "createdAt", width: 145 },
		],
	);
}

function renderCrashes() {
	const rows = state.data.crashes ?? [];
	const total = rows.reduce((t, r) => t + r.occurrences, 0);
	document.getElementById("crashes-summary").textContent =
		`${rows.length} farklı hata · ${total} kez`;
	makeTable(
		"table-crashes",
		rows.map((r) => ({
			...r,
			kindLabel: CRASH_KIND_LABEL[r.kind] ?? r.kind,
		})),
		[
			{
				title: "Hata",
				field: "message",
				minWidth: 260,
				formatter: "plaintext",
			},
			{ title: "Tür", field: "kindLabel", width: 105 },
			{ title: "Kez", field: "occurrences", width: 65 },
			{ title: "Kullanıcı", field: "users", width: 85 },
			{ title: "Sürüm", field: "versions", width: 120 },
			{ title: "Platform", field: "platforms", width: 105 },
			{ title: "Son görülme", field: "lastSeenAt", width: 145 },
			{
				title: "",
				width: 80,
				headerSort: false,
				formatter: () =>
					`<button class="btn btn-sm" data-act="detail">Detay</button>`,
				cellClick: (e, cell) => {
					if (e.target.dataset.act === "detail")
						openCrashDetail(cell.getRow().getData());
				},
			},
		],
	);
}

async function openCrashDetail(row) {
	let detail = [];
	try {
		detail = isPreview
			? [
					{
						app_version: row.versions.split(", ")[0] ?? "",
						platform: row.platforms.split(", ")[0] ?? "",
						os_version: "Android 14",
						occurrences: row.occurrences,
						stack:
							"#0 FeedScreen.build (package:ustanomi_flutter/features/feed/feed_screen.dart:120:5)\n#1 StatelessElement.build (package:flutter/src/widgets/framework.dart:5687:49)",
					},
				]
			: ((
					await adminApi("crashes", {
						query: { action: "detail", fingerprint: row.fingerprint },
					})
				).rows ?? []);
	} catch (err) {
		return toast(`Ayrıntı alınamadı: ${err.message}`);
	}
	openModal(
		"Hata ayrıntısı",
		`<p><b>${esc(row.message)}</b></p>
		<p>İlk görülme: ${esc(row.firstSeenAt)} · Son: ${esc(row.lastSeenAt)}</p>
		${detail
			.map(
				(d) =>
					`<p><b>${esc(d.app_version)}</b> · ${esc(d.platform)} ${esc(d.os_version ?? "")} · ${esc(String(d.occurrences))} kez</p>
				<pre style="white-space:pre-wrap;max-height:220px;overflow:auto;font-size:12px">${esc(d.stack ?? "")}</pre>`,
			)
			.join("")}`,
	);
}

document.getElementById("verify-chain-btn").addEventListener("click", () => {
	if (isPreview) return toast("Önizleme: hash zinciri sunucuda doğrulanır.");
	adminApi("audit", { query: { action: "verify_chain" } })
		.then((r) =>
			toast(
				r.intact
					? `Hash zinciri doğrulandı: ${r.checked} kayıt, bütünlük tam.`
					: `UYARI: zincir #${r.broken_at_id} kaydında kırık (${r.checked} kayıt kontrol edildi).`,
			),
		)
		.catch((err) => toast(`Doğrulama yapılamadı: ${err.message}`));
});

const ADMIN_ROLES = ["SUPER_ADMIN", "FINANCE", "MODERATOR", "SUPPORT"];
const ADMIN_ERRORS = {
	LAST_SUPER_ADMIN: "Son aktif süper yönetici kaldırılamaz.",
	CANNOT_MODIFY_SELF: "Kendi hesabınızı buradan değiştiremezsiniz.",
	EMAIL_ALREADY_EXISTS: "Bu e-posta ile bir yönetici zaten var.",
	WEAK_PASSWORD:
		"Parola en az 12 karakter olmalı; büyük/küçük harf ve rakam içermeli.",
	LINKED_USER_NOT_FOUND: "Bağlı uygulama hesabı bulunamadı.",
	INVALID_INPUT: "E-posta, ad (en az 3 karakter) ve rol geçerli olmalı.",
};

/** 16 characters from an unambiguous alphabet, always upper+lower+digit. */
function generateAdminPassword() {
	const sets = [
		"ABCDEFGHJKLMNPQRSTUVWXYZ",
		"abcdefghijkmnpqrstuvwxyz",
		"23456789",
	];
	const all = sets.join("");
	const pick = (chars) =>
		chars[crypto.getRandomValues(new Uint32Array(1))[0] % chars.length];
	const out = sets.map(pick);
	while (out.length < 16) out.push(pick(all));
	for (let i = out.length - 1; i > 0; i--) {
		const j = crypto.getRandomValues(new Uint32Array(1))[0] % (i + 1);
		[out[i], out[j]] = [out[j], out[i]];
	}
	return out.join("");
}

/** The authenticator setup, shown once: the secret is never stored readable. */
function showTotpSetup(title, otpauth) {
	const secret = new URL(otpauth).searchParams.get("secret") ?? "";
	const grouped = secret.replace(/(.{4})/g, "$1 ").trim();
	openModal(
		title,
		`<p>Bu bilgi <strong>yalnızca bir kez</strong> gösterilir. Yöneticinin doğrulayıcı uygulamasında (Google Authenticator, Microsoft Authenticator, 1Password…) "kurulum anahtarı gir" ile ekleyin.</p>
		<p>Hesap: <code>Ustanomi Admin</code> · Tür: zamana bağlı (30 sn, 6 hane)</p>
		<div class="field"><label>Kurulum anahtarı</label>
		<input class="input" id="m-totp-secret" readonly value="${esc(grouped)}" style="font-family:monospace;width:100%"></div>
		<div class="field"><label>otpauth bağlantısı (bağlantıyı açabilen doğrulayıcılar için; çevrimiçi QR sitelerine yapıştırmayın)</label>
		<input class="input" id="m-totp-uri" readonly value="${esc(otpauth)}" style="width:100%"></div>
		<button type="button" class="btn btn-sm" id="m-totp-copy">Anahtarı kopyala</button>
		<p class="muted">Kapatınca bu anahtar bir daha görülemez; kaybolursa "2FA sıfırla" kullanılır.</p>`,
		(body) => {
			body.querySelector("#m-totp-copy").addEventListener("click", async () => {
				try {
					await navigator.clipboard.writeText(secret);
					toast("Anahtar panoya kopyalandı.");
				} catch {
					body.querySelector("#m-totp-secret").select();
				}
			});
		},
	);
}

const adminErrorText = (err) => ADMIN_ERRORS[err.message] ?? err.message;

/** POST to api/admin/admins.php with a reason; returns the response or null. */
async function adminsAction(body, reasonTitle) {
	const reason = await askReason(reasonTitle);
	if (reason === null) return null;
	try {
		const data = isPreview
			? {
					success: true,
					otpauth:
						"otpauth://totp/Ustanomi%20Admin:onizleme%40ustanomi.com?secret=JBSWY3DPEHPK3PXPJBSWY3DPEHPK3PXP&issuer=Ustanomi&digits=6&period=30",
				}
			: await adminApi("admins", { method: "POST", body: { ...body, reason } });
		await loadAll();
		renderAll();
		return data;
	} catch (err) {
		toast(`İşlem başarısız: ${adminErrorText(err)}`);
		return null;
	}
}

function renderAdmins() {
	const canManage = hasPerm("admins.manage");
	document.getElementById("new-admin-btn").style.display = canManage
		? ""
		: "none";
	makeTable("table-admins", state.data.admins, [
		{ title: "ID", field: "id", width: 60 },
		{ title: "Ad Soyad", field: "fullName" },
		{ title: "E-posta", field: "email" },
		{
			title: "Rol",
			field: "role",
			width: 130,
			formatter: (c) => esc(ADMIN_ROLE_LABELS[c.getValue()] ?? c.getValue()),
		},
		{ title: "2FA", field: "totpEnabled", width: 70, formatter: "tickCross" },
		{ title: "Aktif", field: "isActive", width: 70, formatter: "tickCross" },
		{ title: "Son giriş", field: "lastLoginAt", width: 150 },
		{
			title: "İşlem",
			headerSort: false,
			width: 300,
			formatter: (c) => {
				const d = c.getRow().getData();
				if (!canManage) return "";
				if (d.id === state.admin.id)
					return '<span class="muted">Kendi hesabınız</span>';
				return `<button class="btn btn-sm" data-a="role">Rol</button> <button class="btn btn-sm" data-a="toggle">${d.isActive ? "Pasifleştir" : "Aktifleştir"}</button> <button class="btn btn-sm" data-a="totp">2FA sıfırla</button>`;
			},
			cellClick: async (e, cell) => {
				const d = cell.getRow().getData();
				const act = e.target.dataset?.a;
				if (!act || d.id === state.admin.id) return;
				if (act === "toggle") {
					const ok = await adminsAction(
						{ action: d.isActive ? "deactivate" : "activate", admin_id: d.id },
						`${d.fullName}: ${d.isActive ? "pasifleştir (oturumları kapanır)" : "aktifleştir"}`,
					);
					if (ok && isPreview) {
						d.isActive = !d.isActive;
						renderAdmins();
					}
					if (ok) toast("Yönetici durumu güncellendi.");
				} else if (act === "totp") {
					const res = await adminsAction(
						{ action: "reset_totp", admin_id: d.id },
						`${d.fullName}: 2FA sıfırla (oturumları kapanır)`,
					);
					if (res?.otpauth)
						showTotpSetup(`${d.fullName}: yeni 2FA anahtarı`, res.otpauth);
				} else if (act === "role") {
					openAdminRoleChange(d);
				}
			},
		},
	]);
}

function openAdminRoleChange(d) {
	openModal(
		`${d.fullName}: rol değiştir`,
		`<div class="field"><label>Yeni rol</label>
		<select id="m-admin-role" class="input">${ADMIN_ROLES.map((r) => `<option value="${r}"${r === d.role ? " selected" : ""}>${esc(ADMIN_ROLE_LABELS[r])}</option>`).join("")}</select></div>
		<p class="muted">Yönetici yeniden giriş yapar; para işlemleri için 24 saatlik bekleme yeniden başlar.</p>
		<button type="button" class="btn btn-primary" id="m-admin-role-ok">Devam</button>`,
		(body) => {
			body
				.querySelector("#m-admin-role-ok")
				.addEventListener("click", async () => {
					const role = body.querySelector("#m-admin-role").value;
					if (role === d.role) return toast("Rol aynı.");
					closeModal();
					const ok = await adminsAction(
						{ action: "set_role", admin_id: d.id, role },
						`${d.fullName}: ${ADMIN_ROLE_LABELS[d.role] ?? d.role} → ${ADMIN_ROLE_LABELS[role]}`,
					);
					if (ok && isPreview) {
						d.role = role;
						renderAdmins();
					}
					if (ok) toast("Rol güncellendi.");
				});
		},
	);
}

function openNewAdmin() {
	if (!hasPerm("admins.manage"))
		return toast("Yalnızca süper yönetici yönetici ekleyebilir (403).");
	openModal(
		"Yeni yönetici",
		`<div class="field"><label>Ad Soyad</label><input id="m-na-name" class="input" autocomplete="off"></div>
		<div class="field"><label>E-posta</label><input id="m-na-email" class="input" type="email" autocomplete="off"></div>
		<div class="field"><label>Rol</label>
		<select id="m-na-role" class="input">${ADMIN_ROLES.map((r) => `<option value="${r}"${r === "SUPPORT" ? " selected" : ""}>${esc(ADMIN_ROLE_LABELS[r])}</option>`).join("")}</select></div>
		<div class="field"><label>İlk parola (en az 12 karakter, büyük/küçük harf ve rakam)</label>
		<div style="display:flex;gap:6px"><input id="m-na-pass" class="input" autocomplete="new-password" style="flex:1">
		<button type="button" class="btn btn-sm" id="m-na-gen">Üret</button></div></div>
		<div class="field"><label>Bağlı uygulama hesabı ID (varsa; kendi işine karar kontrolü için)</label>
		<input id="m-na-linked" class="input" inputmode="numeric" placeholder="Boş bırakılabilir"></div>
		<p class="muted">Parolayı yöneticiye güvenli bir kanaldan iletin. Sonraki adımda 2FA anahtarı bir kez gösterilir.</p>
		<button type="button" class="btn btn-primary" id="m-na-ok">Devam</button>`,
		(body) => {
			const pass = body.querySelector("#m-na-pass");
			body.querySelector("#m-na-gen").addEventListener("click", () => {
				pass.value = generateAdminPassword();
			});
			body.querySelector("#m-na-ok").addEventListener("click", async () => {
				const fullName = body.querySelector("#m-na-name").value.trim();
				const email = body.querySelector("#m-na-email").value.trim();
				const role = body.querySelector("#m-na-role").value;
				const password = pass.value;
				const linkedRaw = body.querySelector("#m-na-linked").value.trim();
				if (fullName.length < 3) return toast("Ad en az 3 karakter olmalı.");
				if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email))
					return toast("Geçerli bir e-posta girin.");
				if (
					password.length < 12 ||
					!/[A-Z]/.test(password) ||
					!/[a-z]/.test(password) ||
					!/\d/.test(password)
				)
					return toast(ADMIN_ERRORS.WEAK_PASSWORD);
				if (linkedRaw !== "" && !/^\d+$/.test(linkedRaw))
					return toast("Bağlı hesap ID yalnızca rakam olmalı.");
				closeModal();
				const res = await adminsAction(
					{
						action: "create",
						full_name: fullName,
						email,
						role,
						password,
						linked_user_id: linkedRaw === "" ? null : Number(linkedRaw),
					},
					`Yeni yönetici: ${fullName} (${ADMIN_ROLE_LABELS[role]})`,
				);
				if (!res) return;
				if (isPreview) {
					state.data.admins.push({
						id: Math.max(...state.data.admins.map((a) => a.id)) + 1,
						fullName,
						email,
						role,
						isActive: true,
						totpEnabled: true,
						lastLoginAt: "",
					});
					renderAdmins();
				}
				if (res.otpauth)
					showTotpSetup(`${fullName}: 2FA kurulum anahtarı`, res.otpauth);
			});
		},
	);
}
document
	.getElementById("new-admin-btn")
	.addEventListener("click", openNewAdmin);

document
	.getElementById("user-search-input")
	.addEventListener("input", renderUsers);
document
	.getElementById("user-role-filter")
	.addEventListener("change", renderUsers);
document
	.getElementById("user-status-filter")
	.addEventListener("change", renderUsers);
document.getElementById("logout-btn").addEventListener("click", () => {
	if (!isPreview)
		fetch("../api/admin/auth.php", {
			method: "POST",
			headers: {
				"Content-Type": "application/json",
				"X-Admin-CSRF": state.csrf,
			},
			body: JSON.stringify({ action: "logout" }),
		});
	window.location.replace("login.html");
});

/* ---------------- İşletme Profilleri (api/admin/business.php) ---------------- */

const biz = {
	q: "",
	status: "",
	page: 1,
	pageSize: 25,
	total: 0,
	rows: [],
	labels: {},
	loading: false,
	error: "",
	loaded: false,
};

const BIZ_PILL = {
	PENDING: "warn",
	NEEDS_INFO: "warn",
	VERIFIED: "ok",
	REJECTED: "danger",
	DISABLED: "danger",
};

function bizStatusPill(status) {
	return `<span class="pill ${BIZ_PILL[status] ?? ""}">${esc(BUSINESS_STATUS_LABELS[status] ?? status)}</span>`;
}

function bizCategories(codes, labels) {
	return codes.map((c) => esc(labels[c] ?? c)).join(" · ");
}

/** Bekleyen başvuru sayısı (rozet). Önizlemede örnek veri yok. */
async function loadBusinessBadge() {
	if (isPreview || !hasPerm("business.view")) return;
	try {
		const d = await adminApi("business", {
			query: { action: "list", status: "PENDING", page: 1 },
		});
		document.getElementById("badge-business").textContent = String(
			d.total ?? 0,
		);
	} catch {
		/* the list view shows the error itself */
	}
}

async function loadBusiness() {
	if (!hasPerm("business.view")) return;
	biz.loaded = true;
	if (isPreview) {
		biz.rows = [];
		biz.total = 0;
		biz.error = "";
		renderBusiness();
		return;
	}
	biz.loading = true;
	renderBusiness();
	try {
		const d = await adminApi("business", {
			query: { action: "list", q: biz.q, status: biz.status, page: biz.page },
		});
		biz.rows = (d.rows ?? []).map(mapBusiness);
		biz.total = Number(d.total ?? 0);
		biz.pageSize = Number(d.page_size ?? 25);
		biz.labels = d.category_labels ?? {};
		biz.error = "";
	} catch (err) {
		biz.error = err.message;
	}
	biz.loading = false;
	renderBusiness();
	loadBusinessBadge();
}

function renderBusiness() {
	const list = document.getElementById("biz-list");
	const pager = document.getElementById("biz-pager");
	if (!list || !pager) return;
	pager.innerHTML = "";
	if (biz.loading) {
		list.innerHTML = '<p class="muted biz-state">Yükleniyor…</p>';
		return;
	}
	if (biz.error) {
		list.innerHTML = `<div class="biz-state"><p>İşletme profilleri yüklenemedi: ${esc(biz.error)}</p>
			<button type="button" class="btn btn-sm" id="biz-retry">Tekrar dene</button></div>`;
		document
			.getElementById("biz-retry")
			.addEventListener("click", loadBusiness);
		return;
	}
	if (!biz.rows.length) {
		list.innerHTML = `<p class="muted biz-state">${
			isPreview
				? "Önizleme modunda işletme verisi gösterilmez; gerçek kayıtlar yalnız sunucuya bağlıyken listelenir."
				: biz.q || biz.status
					? "Bu aramaya uyan işletme profili yok."
					: "Henüz işletme profili yok."
		}</p>`;
		return;
	}
	list.innerHTML = biz.rows
		.map(
			(r) => `<button type="button" class="biz-card" data-id="${r.userId}">
			<span class="biz-card-top">
				<strong class="biz-name">${esc(r.legalName)}</strong>
				${bizStatusPill(r.status)}
			</span>
			<span class="biz-line">Sahip: ${esc(r.ownerName)}${r.ownerHandle ? ` · @${esc(r.ownerHandle)}` : ""} · #${r.userId}</span>
			<span class="biz-line">Marka işareti: ${esc(r.brandMark)} ${
				r.brandMarkApproved
					? '<span class="pill ok">onaylı</span>'
					: '<span class="pill warn">taslak</span>'
			}</span>
			<span class="biz-line">${bizCategories(r.categories, biz.labels)}</span>
			<span class="biz-line muted">Bölge: ${esc(r.serviceArea)} · Oluşturma: ${esc(r.createdAt)} · Güncelleme: ${esc(r.updatedAt)}</span>
		</button>`,
		)
		.join("");
	list.querySelectorAll(".biz-card").forEach((el) => {
		el.addEventListener("click", () =>
			openBusinessDetail(Number(el.dataset.id)),
		);
	});
	const pages = Math.max(1, Math.ceil(biz.total / biz.pageSize));
	pager.innerHTML = `<span class="muted">${biz.total} kayıt · Sayfa ${biz.page}/${pages}</span>
		<button type="button" class="btn btn-sm" id="biz-prev" ${biz.page <= 1 ? "disabled" : ""}>Önceki</button>
		<button type="button" class="btn btn-sm" id="biz-next" ${biz.page >= pages ? "disabled" : ""}>Sonraki</button>`;
	document.getElementById("biz-prev").addEventListener("click", () => {
		biz.page -= 1;
		loadBusiness();
	});
	document.getElementById("biz-next").addEventListener("click", () => {
		biz.page += 1;
		loadBusiness();
	});
}

document.getElementById("biz-filters").addEventListener("submit", (e) => {
	e.preventDefault();
	biz.q = document.getElementById("biz-q").value.trim();
	biz.status = document.getElementById("biz-status").value;
	biz.page = 1;
	loadBusiness();
});

function bizHistoryHtml(history) {
	if (!history.length) return '<p class="muted">Henüz karar kaydı yok.</p>';
	return `<ol class="biz-history">${history
		.map(
			(
				h,
			) => `<li><strong>${esc(h.action)}</strong> · ${esc(h.created_at)} · ${esc(h.admin_name ?? h.admin_role)}
			${h.before?.status || h.after?.status ? `<br><span class="muted">${esc(h.before?.status ?? "-")} → ${esc(h.after?.status ?? "-")}</span>` : ""}
			${h.reason ? `<br>${esc(h.reason)}` : ""}</li>`,
		)
		.join("")}</ol>`;
}

async function openBusinessDetail(id) {
	openModal("İşletme profili", '<p class="muted">Yükleniyor…</p>');
	let d;
	try {
		d = await adminApi("business", { query: { action: "detail", id } });
	} catch (err) {
		document.getElementById("modal-body").innerHTML =
			`<p>Ayrıntı yüklenemedi: ${esc(err.message)}</p>`;
		return;
	}
	const r = mapBusiness(d.row);
	const labels = d.categories ?? {};
	const canDecide = hasPerm("business.decide");
	const pv = d.public_view;
	const decisions = [
		...r.decisions,
		r.brandMarkApproved ? "withdraw_brand" : "approve_brand",
	];
	document.getElementById("modal-title").textContent =
		`İşletme #${r.userId} · ${r.legalName}`;
	document.getElementById("modal-body").innerHTML = `
		<div class="biz-detail">
			<p>${bizStatusPill(r.status)} <span class="muted">sürüm ${r.version}</span></p>
			<p><strong>Unvan:</strong> ${esc(r.legalName)}<br>
			<strong>Marka işareti:</strong> ${esc(r.brandMark)} ${r.brandMarkApproved ? '<span class="pill ok">onaylı</span>' : '<span class="pill warn">taslak, uygulamada gösterilmez</span>'}<br>
			<strong>Sahip:</strong> ${esc(r.ownerName)}${r.ownerHandle ? ` (@${esc(r.ownerHandle)})` : ""} · #${r.userId}<br>
			<strong>Kategoriler:</strong> ${bizCategories(r.categories, labels)}<br>
			<strong>Hizmet bölgesi:</strong> ${esc(r.serviceArea)}<br>
			<strong>Mağaza bağlantısı:</strong> ${r.websiteUrl ? esc(r.websiteUrl) : "-"}<br>
			<strong>Oluşturma / güncelleme:</strong> ${esc(r.createdAt)} / ${esc(r.updatedAt)}<br>
			<strong>Son karar:</strong> ${r.reviewedAt ? `${esc(r.reviewedAt)} · ${esc(r.reviewerName ?? "CLI")}` : "-"}${r.reviewNote ? `<br><strong>Açıklama:</strong> ${esc(r.reviewNote)}` : ""}</p>
			<p class="biz-public"><strong>Uygulamadaki profil şu an:</strong> ${
				pv
					? `görünür · başlık "${esc(pv.brandMark ?? pv.legalName)}"`
					: "işletme bilgisi gizli (doğrulanmamış)"
			}</p>
			${
				canDecide
					? `<div class="field"><label for="biz-reason">Açıklama (doğrulama dışındaki kararlarda en az 10 karakter; denetim kaydına yazılır)</label>
				<textarea id="biz-reason" class="textarea" rows="3" maxlength="500"></textarea></div>
				<div class="toolbar">${decisions
					.map(
						(k) =>
							`<button type="button" class="btn btn-sm ${BUSINESS_DECISIONS[k]?.tone ?? ""}" data-decision="${esc(k)}">${esc(BUSINESS_DECISIONS[k]?.label ?? k)}</button>`,
					)
					.join("")}</div>
				<details class="biz-edit"><summary>Bilgileri düzelt</summary>
					<div class="field"><label>Unvan<input class="input" id="biz-legal" maxlength="200" value="${esc(r.legalName)}"></label></div>
					<div class="field"><label>Marka işareti (taslak; değişirse onayı kalkar)<input class="input" id="biz-mark" maxlength="80" value="${esc(r.brandMark)}"></label></div>
					<div class="field"><span>Kategoriler</span>${Object.entries(labels)
						.map(
							([code, label]) =>
								`<label class="biz-check"><input type="checkbox" value="${esc(code)}" ${r.categories.includes(code) ? "checked" : ""}> ${esc(label)}</label>`,
						)
						.join("")}</div>
					<div class="field"><label>Hizmet bölgesi<input class="input" id="biz-area" maxlength="120" value="${esc(r.serviceArea)}"></label></div>
					<div class="field"><label>Mağaza bağlantısı (https)<input class="input" id="biz-web" maxlength="255" value="${esc(r.websiteUrl ?? "")}"></label></div>
					<button type="button" class="btn btn-sm btn-primary" id="biz-save">Düzeltmeyi kaydet (açıklama zorunlu)</button>
				</details>`
					: '<p class="muted">Karar vermek için business.decide yetkisi gerekir.</p>'
			}
			<h4>Karar geçmişi</h4>
			${bizHistoryHtml(d.history ?? [])}
		</div>`;
	const body = document.getElementById("modal-body");
	// Keyboard users land in the dialog, not behind it.
	document.getElementById("modal-close-btn").focus();
	const reasonOf = () => body.querySelector("#biz-reason")?.value.trim() ?? "";
	const busy = (on) => {
		for (const b of body.querySelectorAll("button")) b.disabled = on;
	};
	body.querySelectorAll("button[data-decision]").forEach((btn) => {
		btn.addEventListener("click", async () => {
			const check = buildBusinessDecision(r, btn.dataset.decision, reasonOf());
			if (!check.valid)
				return toast(
					check.error === "REASON_REQUIRED"
						? "Bu karar için en az 10 karakterlik açıklama yazın."
						: "Geçersiz karar.",
				);
			busy(true);
			try {
				const out = await adminApi("business", {
					method: "POST",
					body: check.body,
				});
				toast(
					out.unchanged
						? "Profil zaten bu durumda; değişiklik yapılmadı."
						: `Karar kaydedildi: ${BUSINESS_STATUS_LABELS[out.status] ?? out.status}`,
				);
			} catch (err) {
				toast(`Karar kaydedilemedi: ${err.message}`);
			}
			// Always show what the server has now (also after a 409).
			await openBusinessDetail(r.userId);
			loadBusiness();
		});
	});
	body.querySelector("#biz-save")?.addEventListener("click", async () => {
		const reason = reasonOf();
		if (reason.length < 10)
			return toast("Düzeltme için en az 10 karakterlik açıklama yazın.");
		busy(true);
		try {
			const out = await adminApi("business", {
				method: "POST",
				body: {
					action: "update",
					id: r.userId,
					version: r.version,
					reason,
					legal_name: body.querySelector("#biz-legal").value,
					brand_mark: body.querySelector("#biz-mark").value,
					service_area: body.querySelector("#biz-area").value,
					website_url: body.querySelector("#biz-web").value,
					categories: [
						...body.querySelectorAll(".biz-check input:checked"),
					].map((i) => i.value),
				},
			});
			toast(out.unchanged ? "Değişiklik yok." : "Düzeltme kaydedildi.");
		} catch (err) {
			toast(`Kaydedilemedi: ${err.message}`);
		}
		await openBusinessDetail(r.userId);
		loadBusiness();
	});
}

document
	.querySelector('.nav-item[data-view="business"]')
	?.addEventListener("click", () => {
		if (!biz.loaded) loadBusiness();
	});

if (await bootstrapAuth()) {
	applyRbacToNav();
	await loadAll();
	renderDashboard();
	renderUsers();
	renderKyc();
	renderEscrow();
	renderLatePayments();
	renderDisputes();
	renderTenders();
	renderLive();
	renderModeration();
	renderFinance();
	renderSettings();
	renderAudit();
	renderCrashes();
	renderFeedStats();
	renderAdmins();
	const view = params.get("view");
	if (view) switchView(view);
	loadBusinessBadge();
	if (view === "business") loadBusiness();
}
