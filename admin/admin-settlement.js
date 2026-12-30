import { formatTl } from "./admin-domain.js";

export function readTl(value) {
	const m = /^(\d{1,11})(?:[,.](\d{1,2}))?$/.exec(value.trim());
	if (!m)
		throw new Error(
			"Tutarı binlik ayırıcı olmadan ve en fazla iki ondalıkla girin.",
		);
	return Number(m[1]) * 100 + Number((m[2] ?? "").padEnd(2, "0"));
}

const input = (key, title, money = false) =>
	`<div class="field"><label>${title}${money ? " (TL)" : ""}
	<input name="${key}" class="input" required ${money ? 'inputmode="decimal"' : 'pattern="[A-Za-z0-9][A-Za-z0-9._\\/\\-]{2,95}" title="3–96 karakter, harf, rakam, nokta, alt çizgi, eğik çizgi veya tire"'}></label></div>`;

export function settlementRows(s) {
	return [
		[
			"Vergi durumu",
			s.tax_status === "EXEMPT" ? "İstisna" : "Tevkifat uygulanır",
		],
		["Belge referansı", s.tax_evidence],
		["Mali müşavir onayı", s.accountant_ref],
		...(s.exemption_reason ? [["İstisna gerekçesi", s.exemption_reason]] : []),
		["Hizmet faturası", s.service_invoice],
		["Komisyon faturası", s.commission_invoice],
		["Sağlayıcı dökümü", s.provider_statement],
		["Kalan bedeldeki KDV", formatTl(s.vat_kurus)],
		["KDV hariç bedel", formatTl(s.base_kurus)],
		["Komisyon", formatTl(s.platform_fee_kurus)],
		["Ustaya yansıtılan masraf", formatTl(s.provider_fee_kurus)],
		[`Tevkifat (%${Number(s.rate_bps) / 100})`, formatTl(s.withheld_kurus)],
		["Banka neti", formatTl(s.bank_net_kurus)],
		["Hesap sürümü", s.rule_version],
	];
}

export function financeForm(job, adminId) {
	const c = job.chargeback;
	let settlement = "";
	if (
		job.status === "RELEASED_TO_MASTER" &&
		!job.settlement &&
		!job.payout_batch_id &&
		(!c || c.status === "REJECTED")
	)
		settlement = `<form data-action="record_settlement">
		<h3>Belgelere göre hesapla</h3>
		<p>İade sonrası düzeltilmiş belge tutarlarını kullanın. Yalnızca belge numaralarını girin.</p>
		<div class="field"><label>Vergi durumu
			<select class="input" required name="tax_status"><option value="">Seçin</option>
			<option value="WITHHOLD">Tevkifat uygulanır</option><option value="EXEMPT">İstisna</option></select>
		</label></div>
		${input("tax_evidence", "Mükellefiyet veya istisna belgesi")}
		${input("accountant_ref", "Mali müşavir onay referansı")}
		<div class="field" hidden><label>İstisna gerekçesi<input class="input" name="exemption_reason" minlength="10" maxlength="255"></label></div>
		${input("service_invoice", "Hizmet faturası")}${input("commission_invoice", "Komisyon faturası")}
		${input("vat_kurus", "Hizmet faturasında kalan KDV", true)}
		${input("provider_statement", "Sağlayıcı dökümü")}${input("provider_fee_kurus", "Ustaya yansıtılan sağlayıcı masrafı", true)}
		<button class="btn btn-primary">Hesabı kontrol et</button></form>`;

	if (!c)
		return (
			settlement +
			`<form data-action="open_chargeback"><h3>Kart itirazı</h3>
		${input("case_ref", "Sağlayıcı dosya numarası")}${input("claimed_kurus", "İtiraz tutarı", true)}
		<button class="btn">Dosyayı aç ve sorumluluğu al</button></form>`
		);
	if (c.status !== "OPEN" || Number(c.owner_id) !== Number(adminId))
		return settlement;
	return `<form data-action="close_chargeback"><h3>Banka sonucunu kaydet</h3>
		<p>Önceki iadeyi düşerek yalnızca ek borç kaydını girin. İtiraz reddedildiyse sıfır yazın. Bu işlem para hareketi oluşturmaz.</p>
		${input("result_ref", "Banka sonuç referansı")}${input("debited_kurus", "Ek borç", true)}
		<button class="btn btn-primary">Dosyayı kapat</button></form>`;
}

export function bindFinanceJob({
	api,
	open,
	close,
	toast,
	escape: escapeHtml,
	submit,
	canEdit,
	adminId,
	preview,
}) {
	const list = (rows) =>
		`<dl class="settlement-list">${rows
			.map(
				([label, value]) =>
					`<dt>${escapeHtml(label)}</dt><dd>${escapeHtml(value ?? "—")}</dd>`,
			)
			.join("")}</dl>`;
	return async function show(id) {
		if (preview)
			return toast("İş kayıtları için yetkili finans oturumu gerekir.");
		try {
			const { job } = await api("finance", {
				query: { action: "finance_job", job_id: id },
			});
			const c = job.chargeback;
			const rows = [
				["İş bedeli", formatTl(job.amount_cents)],
				["Önceki iade", formatTl(job.refund_kurus)],
				["İade referansı", job.refund_reference],
				["İade sonrası hizmet", formatTl(job.gross_kurus)],
				["Komisyon sonrası pay", formatTl(job.pro_net_kurus)],
				[
					"Taksit farkı",
					job.installment_fee_kurus == null
						? "—"
						: formatTl(job.installment_fee_kurus),
				],
				...(job.settlement ? settlementRows(job.settlement) : []),
				["Banka paketi", job.batch_code],
				[
					"Paket durumu",
					{
						PAID: "Ödendi",
						APPROVED: "Onaylandı",
						PENDING_APPROVAL: "Onay bekliyor",
						CANCELLED: "İptal",
					}[job.batch_status],
				],
				["Banka referansı", job.bank_reference],
			];
			if (c)
				rows.push(
					["İtiraz dosyası", c.case_ref],
					["Sorumlu no", c.owner_id],
					["İtiraz tutarı", formatTl(c.claimed_kurus)],
					[
						"Dosya durumu",
						{
							OPEN: "Açık",
							REJECTED: "Reddedildi",
							DEBITED: "Borç kaydedildi",
						}[c.status],
					],
					["Sonuç referansı", c.result_ref],
					[
						"Ek borç",
						c.debited_kurus == null ? "—" : formatTl(c.debited_kurus),
					],
				);
			const title = `İş #${id} · ${job.request_code}`;
			open(
				title,
				list(rows) + (canEdit ? financeForm(job, adminId) : ""),
				(body) => {
					for (const form of body.querySelectorAll("form")) {
						const tax = form.elements.tax_status;
						tax?.addEventListener("change", () => {
							const reason = form.elements.exemption_reason;
							reason.required = tax.value === "EXEMPT";
							reason.closest(".field").hidden = !reason.required;
						});
						form.onsubmit = async (ev) => {
							ev.preventDefault();
							const button = form.querySelector("button");
							button.disabled = true;
							try {
								const data = Object.fromEntries(new FormData(form));
								for (const key of Object.keys(data))
									if (key.endsWith("_kurus")) data[key] = readTl(data[key]);
								const payload = {
									...data,
									job_id: id,
									action: form.dataset.action,
								};
								if (payload.action === "close_chargeback")
									payload.case_ref = c.case_ref;
								const save = async () => {
									close();
									const ok = await submit({
										module: "finance",
										body: payload,
										reasonTitle: `${title} · İşlem gerekçesi`,
										success: "Finans kaydı güncellendi.",
									});
									if (ok) await show(id);
								};
								if (payload.action === "record_settlement") {
									const result = await api("finance", {
										method: "POST",
										body: { ...payload, action: "preview_settlement" },
									});
									open(
										title,
										list(settlementRows(result.preview)) +
											'<p>Belge ve tutarları doğrulayın. Kaydedilen hesap kilitlenir.</p><button class="btn btn-primary">Hesabı kaydet</button>',
										(node) => {
											node.querySelector("button").onclick = save;
										},
									);
								} else await save();
							} catch (err) {
								toast(err.message);
							} finally {
								button.disabled = false;
							}
						};
					}
				},
			);
		} catch (err) {
			toast(err.message);
		}
	};
}
