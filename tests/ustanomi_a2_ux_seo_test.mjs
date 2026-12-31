import assert from "node:assert/strict";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");
const html = fs.readFileSync(path.join(root, "www/index.html"), "utf8");

describe("A2 www/index.html technical SEO/GEO, WCAG, and reduced-motion checks", () => {
	it("includes Turkish SEO/GEO meta, canonical, OpenGraph, and honest JSON-LD without fake ratings", () => {
		assert.match(html, /<title>Ustanomi[^<]+<\/title>/);
		assert.match(html, /<meta\s+name="description"\s+content="[^"]{40,}"/);
		assert.match(
			html,
			/<link\s+rel="canonical"\s+href="https:\/\/www\.ustanomi\.com\/"/,
		);
		assert.match(html, /<meta\s+property="og:locale"\s+content="tr_TR"/);
		assert.match(html, /<meta\s+property="og:title"/);
		assert.match(html, /<meta\s+name="twitter:card"/);

		const ldMatch = html.match(
			/<script\s+type="application\/ld\+json">([\s\S]*?)<\/script>/,
		);
		assert.ok(ldMatch, "JSON-LD block missing");
		const parsed = JSON.parse(ldMatch[1]);
		assert.equal(Array.isArray(parsed["@graph"]), true);
		// Must never inject unverified aggregateRating or reviewCount into SEO markup
		assert.equal(ldMatch[1].includes("aggregateRating"), false);
		assert.equal(ldMatch[1].includes("reviewCount"), false);
	});

	it("uses UST-150 high-contrast warm tokens, >=44px targets, keyboard focus rings, and reduced motion", () => {
		assert.equal(html.includes("--bg: #FAF7F2"), true);
		assert.equal(html.includes("--fg: #1C1710"), true);
		assert.equal(html.includes("--blue: #9A5B04"), true);
		assert.equal(html.includes("--cta: #F6B21C"), true);
		assert.equal(html.includes("--on-cta: #1C1710"), true);
		assert.equal(html.includes("--blue: #0095F6"), false);

		assert.equal(html.includes('class="skip-link"'), true);
		assert.equal(html.includes(":focus-visible"), true);
		assert.equal(
			html.includes("@media (prefers-reduced-motion: reduce)"),
			true,
		);
		assert.equal(html.includes("min-height: 44px"), true);
		assert.equal(html.includes("fonts.googleapis"), false);
		assert.equal(
			/\son[a-z]+\s*=/i.test(html),
			false,
			"no inline DOM event handlers",
		);
	});

	it("ships robots.txt and sitemap.xml for public root and legal URLs only", () => {
		const robots = fs.readFileSync(path.join(root, "www/robots.txt"), "utf8");
		assert.match(robots, /^Allow:\s*\/$/m);
		assert.match(robots, /^Disallow:\s*\/api\/$/m);
		assert.match(robots, /^Disallow:\s*\/admin\/$/m);
		assert.match(
			robots,
			/^Sitemap:\s*https:\/\/www\.ustanomi\.com\/sitemap\.xml$/m,
		);

		const sitemap = fs.readFileSync(path.join(root, "www/sitemap.xml"), "utf8");
		assert.match(sitemap, /<loc>https:\/\/www\.ustanomi\.com\/<\/loc>/);
		assert.match(
			sitemap,
			/<loc>https:\/\/www\.ustanomi\.com\/legal\/kvkk\.html<\/loc>/,
		);
		assert.equal(sitemap.includes("/api/"), false);
		assert.equal(sitemap.includes("/admin/"), false);
	});

	it("enforces strict NetworkOnly bypass in www/sw.js for sensitive routes", () => {
		const sw = fs.readFileSync(path.join(root, "www/sw.js"), "utf8");
		for (const prefix of ["/api/", "/admin/", "/auth/", "/uploads/"]) {
			assert.equal(
				sw.includes(`url.pathname.startsWith("${prefix}")`),
				true,
				`sw.js missing NetworkOnly bypass for ${prefix}`,
			);
		}
		assert.equal(sw.includes('url.pathname.endsWith(".php")'), true);
		const precacheMatch = sw.match(
			/const\s+PRECACHE_ASSETS\s*=\s*\[([\s\S]*?)\]/,
		);
		assert.ok(precacheMatch, "PRECACHE_ASSETS missing");
		for (const forbidden of ["/api/", "/admin/", "/auth/"]) {
			assert.equal(
				precacheMatch[1].includes(forbidden),
				false,
				`sw.js must not precache ${forbidden}`,
			);
		}
	});
});
