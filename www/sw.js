/**
 * Ustanomi Production PWA Service Worker (`pwa-workbox-lifecycle` skill compliant)
 * - Precaches core offline app shell (`index.html`, `offline.html`, `capacitor-bridge.js`, `manifest.json`)
 * - Strictly enforces NetworkOnly on dynamic API/admin/auth/uploads endpoints (`/api/*`, `/admin/*`, `/auth/*`, `/uploads/*`, `*.php`)
 * - Stale-While-Revalidate on static shell assets with offline navigation fallback
 */

const CACHE_NAME = "ustanomi-shell-v2.8";
const PRECACHE_ASSETS = [
	"/index.html",
	"/offline.html",
	"/capacitor-bridge.js",
	"/manifest.json",
	"/favicon.svg",
	"/icons/icon-192.png",
];

self.addEventListener("install", (event) => {
	event.waitUntil(
		caches
			.open(CACHE_NAME)
			.then((cache) => cache.addAll(PRECACHE_ASSETS))
			.then(() => self.skipWaiting()),
	);
});

self.addEventListener("activate", (event) => {
	event.waitUntil(
		caches
			.keys()
			.then((keys) =>
				Promise.all(
					keys
						.filter((key) => key !== CACHE_NAME)
						.map((oldKey) => caches.delete(oldKey)),
				),
			)
			.then(() => self.clients.claim()),
	);
});

self.addEventListener("fetch", (event) => {
	const req = event.request;
	if (req.method !== "GET") {
		return;
	}
	const url = new URL(req.url);

	// Strict NetworkOnly guard for dynamic API, admin, auth, uploads, or PHP endpoints
	if (
		url.pathname.startsWith("/api/") ||
		url.pathname.startsWith("/admin/") ||
		url.pathname.startsWith("/auth/") ||
		url.pathname.startsWith("/uploads/") ||
		url.pathname.endsWith(".php")
	) {
		return;
	}

	event.respondWith(
		fetch(req)
			.then((networkResp) => {
				if (networkResp && networkResp.status === 200) {
					const clone = networkResp.clone();
					caches
						.open(CACHE_NAME)
						.then((cache) => cache.put(req, clone))
						.catch(() => {});
				}
				return networkResp;
			})
			.catch(async () => {
				const cached = await caches.match(req);
				if (cached) {
					return cached;
				}
				if (req.mode === "navigate") {
					return caches.match("/offline.html");
				}
				return new Response("Offline", { status: 503 });
			}),
	);
});
