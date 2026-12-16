export function bindSupport({ api, preview, allowed, toast }) {
	const card = document.getElementById("service-support");
	if (!card || preview || !allowed) return;
	card.hidden = false;
	const load = card.querySelector("button");
	const list = card.querySelector(".support-list");
	async function refresh() {
		load.disabled = true;
		list.textContent = "Başvurular yükleniyor…";
		try {
			const { rows } = await api("service_support");
			list.textContent = rows.length ? "" : "Açık başvuru yok.";
			for (const row of rows) {
				const item = document.createElement("article");
				const title = document.createElement("h4");
				title.textContent = `#${row.id} · ${row.title} · İş #${row.job_id} · ${row.reporter} · ${row.opened_at} UTC`;
				const terms = document.createElement("p");
				terms.textContent = [row.warranty, row.terms].join(" · ");
				const close = document.createElement("button");
				close.type = "button";
				close.className = "btn";
				close.textContent = "Sonucu doğrula";
				close.onclick = async () => {
					if (
						!window.confirm(
							`#${row.id} · ${row.resolution}\nBu sonucu doğrulayıp destek kaydını kapatıyor musunuz? Ödeme durumu değişmez.`,
						)
					)
						return;
					close.disabled = true;
					try {
						await api("service_support", {
							method: "POST",
							body: { caseId: Number(row.id), kind: row.kind, confirmed: true },
						});
						await refresh();
					} catch (e) {
						close.disabled = false;
						toast(e.message);
					}
				};
				item.append(title, terms, close);
				list.append(item);
			}
		} catch (e) {
			list.textContent = e.message;
		} finally {
			load.disabled = false;
		}
	}
	load.onclick = refresh;
	refresh();
}
