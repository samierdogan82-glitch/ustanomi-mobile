/**
 * Ustanomi brand build — driven strictly by Ustanomi_Marka approved SVGs:
 *   - ustanomi-simge-aday.svg (#1C1710 dark tile, #F6B21C gold bubble, #FFFFFF dots+check)
 *   - ustanomi-logo.svg / ustanomi-logo-acik.svg
 *
 * Rasteriser: sharp (Apache-2.0).
 */
import fs from "node:fs";
import path from "node:path";
import sharp from "sharp";

const root = path.resolve(import.meta.dirname, "..");
const DARK = "#1C1710";
const GOLD = "#F6B21C";
const WHITE = "#FFFFFF";

const out = (...p) => {
	const file = path.join(root, ...p);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	return file;
};

const BUBBLE_GROUP =
	`<g transform="translate(512 520) scale(4.2) translate(-99 -103)">` +
	`<path d="M50 32H150A28 28 0 0 1 178 60V114A28 28 0 0 1 150 142H96L60 174V142H50A28 28 0 0 1 22 114V60A28 28 0 0 1 50 32Z" fill="${GOLD}"/>` +
	`<circle cx="42" cy="90" r="8.5" fill="${WHITE}"/>` +
	`<circle cx="70" cy="88" r="14" fill="${WHITE}"/>` +
	`<path d="M100 86 L119 107 L157 58" fill="none" stroke="${WHITE}" stroke-width="22" stroke-linecap="round" stroke-linejoin="round"/>` +
	`</g>`;

const simgeSvg = ({
	size = 1024,
	bg = DARK,
	radius = 0,
	innerScale = 1,
} = {}) => {
	const inner =
		innerScale === 1
			? BUBBLE_GROUP
			: `<g transform="translate(512 512) scale(${innerScale}) translate(-512 -512)">${BUBBLE_GROUP}</g>`;
	return (
		`<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 1024 1024" width="${size}" height="${size}" role="img" aria-label="Ustanomi">` +
		`<title>Ustanomi</title>` +
		(bg
			? `<rect width="1024" height="1024" rx="${radius}" fill="${bg}"/>`
			: "") +
		`${inner}</svg>`
	);
};

const png = (svg) => sharp(Buffer.from(svg)).png({ compressionLevel: 9 });
const opaque = (svg) =>
	sharp(Buffer.from(svg)).removeAlpha().png({ compressionLevel: 9 });

// ---- 1. Vector favicons & icon copies ---------------------------------------
const canonicalSimge = path.join(root, "assets/brand/ustanomi-simge-aday.svg");
const faviconSvg = fs.existsSync(canonicalSimge)
	? fs.readFileSync(canonicalSimge, "utf8")
	: simgeSvg();
fs.writeFileSync(out("www/favicon.svg"), faviconSvg);
fs.writeFileSync(out("flutter_app/web/favicon.svg"), faviconSvg);
fs.writeFileSync(out("assets/brand/ustanomi-icon.svg"), simgeSvg());
fs.writeFileSync(
	out("assets/brand/ustanomi-icon-rounded.svg"),
	simgeSvg({ radius: 224 }),
);
fs.writeFileSync(out("assets/brand/ustanomi-mark.svg"), simgeSvg({ bg: null }));

// ---- 2. Native masters -----------------------------------------------------
await opaque(simgeSvg()).toFile(out("assets/icon-only.png"));
await png(simgeSvg({ bg: null, innerScale: 0.88 })).toFile(
	out("assets/icon-foreground.png"),
);
await sharp({
	create: { width: 1024, height: 1024, channels: 3, background: DARK },
})
	.png()
	.toFile(out("assets/icon-background.png"));

const SPLASH = 2732;
const splashMark = await png(simgeSvg({ bg: null, size: 1400 })).toBuffer();
for (const name of ["splash.png", "splash-dark.png"]) {
	await sharp({
		create: { width: SPLASH, height: SPLASH, channels: 3, background: DARK },
	})
		.composite([
			{
				input: splashMark,
				left: (SPLASH - 1400) / 2,
				top: (SPLASH - 1400) / 2,
			},
		])
		.removeAlpha()
		.png({ compressionLevel: 9 })
		.toFile(out("assets", name));
}

// ---- 3. Store art (no alpha channel) ---------------------------------------
await opaque(simgeSvg({ size: 512 })).toFile(
	out("store-assets/google-play-icon-512.png"),
);
await opaque(simgeSvg({ size: 1024 })).toFile(
	out("store-assets/apple-app-store-icon-1024.png"),
);

// Feature graphic using approved mark + wordmark SVG.
const logoAcikPath = path.join(root, "assets/brand/ustanomi-logo-acik.svg");
const featureComposites = [
	{
		input: await png(simgeSvg({ bg: null, size: 320 })).toBuffer(),
		left: 88,
		top: 90,
	},
];
if (fs.existsSync(logoAcikPath)) {
	featureComposites.push({
		input: await sharp(logoAcikPath).resize({ width: 500 }).png().toBuffer(),
		left: 440,
		top: 185,
	});
}
await sharp({
	create: { width: 1024, height: 500, channels: 3, background: DARK },
})
	.composite(featureComposites)
	.removeAlpha()
	.png({ compressionLevel: 9 })
	.toFile(out("store-assets/google-play-feature-graphic-1024x500.png"));

// ---- 4. PWA / web icons (www + flutter_app/web) ----------------------------
for (const size of [192, 512]) {
	await opaque(simgeSvg({ size })).toFile(out(`www/icons/icon-${size}.png`));
	await opaque(simgeSvg({ size })).toFile(
		out(`flutter_app/web/icons/Icon-${size}.png`),
	);
	await opaque(simgeSvg({ size, innerScale: 0.8 })).toFile(
		out(`flutter_app/web/icons/Icon-maskable-${size}.png`),
	);
}
await opaque(simgeSvg({ size: 180 })).toFile(
	out("www/icons/apple-touch-icon.png"),
);
await opaque(simgeSvg({ size: 180 })).toFile(
	out("flutter_app/web/icons/apple-touch-icon.png"),
);
await opaque(simgeSvg({ size: 64 })).toFile(out("flutter_app/web/favicon.png"));

console.log("Brand build complete.");
