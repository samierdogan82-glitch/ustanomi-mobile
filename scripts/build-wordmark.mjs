// Compile the approved artwork for native startup and store promotion.
// Run from the repository root: node scripts/build-wordmark.mjs
import fs from "node:fs";
import path from "node:path";
import sharp from "sharp";

const root = path.resolve(import.meta.dirname, "..");
const app = path.join(root, "flutter_app");
const brand = path.join(app, "assets/brand");
const android = path.join(app, "android/app/src/main/res");
const ios = path.join(app, "ios/Runner/Assets.xcassets/LaunchImage.imageset");
const slogan = "İşin ustası burada";

async function lockup(size, logoWidth, dark) {
	const src = dark ? "ustanomi-logo-acik.svg" : "ustanomi-logo.svg";
	const logo = await sharp(path.join(brand, src), { density: 160 })
		.resize(logoWidth)
		.png()
		.toBuffer({ resolveWithObject: true });
	const font = Math.round(logoWidth * (dark ? 0.084 : 0.066));
	const top = Math.round((size.height - logo.info.height - font * 1.7) / 2);
	const baseline = Math.round(top + logo.info.height + font * 1.35);
	const caption =
		Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="${size.width}" height="${size.height}">
<text x="${size.width / 2}" y="${baseline}" text-anchor="middle" font-family="Segoe UI, Arial, sans-serif" font-size="${font}" font-weight="600" fill="${dark ? "white" : "#1C1710"}">${slogan}</text></svg>`);
	return [
		{ input: logo.data, left: Math.round((size.width - logoWidth) / 2), top },
		{ input: caption, left: 0, top: 0 },
	];
}

const banner = { width: 1024, height: 500 };
const backdrop =
	Buffer.from(`<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="500">
<rect width="1024" height="500" fill="#FFF9EF"/>
<g fill="none" stroke="#F6B21C">
<circle cx="0" cy="500" r="115" stroke-width="54"/>
<circle cx="0" cy="500" r="165" stroke-width="2"/>
<circle cx="1024" cy="0" r="115" stroke-width="54"/>
<circle cx="1024" cy="0" r="165" stroke-width="2"/>
</g></svg>`);
await sharp(backdrop)
	.composite(await lockup(banner, 662, false))
	.removeAlpha()
	.png()
	.toFile(
		path.join(root, "store-assets/google-play-feature-graphic-1024x500.png"),
	);

const source = fs.readFileSync(
	path.join(brand, "ustanomi-simge-aday.svg"),
	"utf8",
);
const bubble = source.match(/<g transform="[^"]+">[\s\S]*?<\/g>/)?.[0];
const ink = source.match(/<rect [^>]+fill="(#[a-f0-9]+)"/i)?.[1];
if (!bubble || ink !== "#1C1710" || !bubble.includes("#F6B21C")) {
	throw new Error("Unexpected launcher artwork");
}

// The SVG group contains the bubble, two dots and check, in that order.
const vector = (group) =>
	Buffer.from(
		`<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">${group}</svg>`,
	);
const foreground = await sharp(vector(bubble)).png().toBuffer();
const cutouts = vector(bubble.replace('fill="#F6B21C"', 'fill="none"'));
const monochrome = await sharp(vector(bubble.replace("#F6B21C", "#FFFFFF")))
	.composite([{ input: cutouts, blend: "dest-out" }])
	.png()
	.toBuffer();
const icon = await sharp(Buffer.from(source))
	.resize(1024)
	.removeAlpha()
	.png()
	.toBuffer();
const writeSquare = (image, file, width) =>
	sharp(image).resize(width, width).png().toFile(file);
await writeSquare(icon, path.join(brand, "icon.png"), 1024);
await writeSquare(foreground, path.join(brand, "icon_foreground.png"), 1024);
await writeSquare(monochrome, path.join(brand, "icon_monochrome.png"), 1024);

const catalog = path.join(app, "ios/Runner/Assets.xcassets/AppIcon.appiconset");
const { images } = JSON.parse(
	fs.readFileSync(path.join(catalog, "Contents.json"), "utf8"),
);
for (const { filename, size, scale } of images) {
	if (!filename) continue;
	const pixels = Number.parseFloat(size) * Number.parseInt(scale, 10);
	await writeSquare(icon, path.join(catalog, filename), pixels);
}
for (const [name, pixels] of [
	["apple-app-store-icon-1024.png", 1024],
	["google-play-icon-512.png", 512],
]) {
	await writeSquare(icon, path.join(root, "store-assets", name), pixels);
}

const densities = { mdpi: 1, hdpi: 1.5, xhdpi: 2, xxhdpi: 3, xxxhdpi: 4 };
for (const [density, scale] of Object.entries(densities)) {
	const layer = path.join(android, `drawable-${density}`);
	await writeSquare(
		icon,
		path.join(android, `mipmap-${density}/ic_launcher.png`),
		48 * scale,
	);
	await writeSquare(
		foreground,
		path.join(layer, "ic_launcher_foreground.png"),
		108 * scale,
	);
	await writeSquare(
		monochrome,
		path.join(layer, "ic_launcher_monochrome.png"),
		108 * scale,
	);
}

for (const dir of [
	path.join(android, "drawable"),
	path.join(android, "drawable-v21"),
	path.join(ios, "../LaunchBackground.imageset"),
]) {
	await sharp({ create: { width: 1, height: 1, channels: 3, background: ink } })
		.png()
		.toFile(path.join(dir, "background.png"));
}

for (const android12 of [false, true]) {
	const width = android12 ? 1152 : 768;
	// Keep Android 12's artwork inside its circular mask. Flutter adds the
	// wordmark when restoring the session, outside the system mask.
	const symbol = await sharp(foreground)
		.resize(android12 ? 736 : 488)
		.png()
		.toBuffer();
	const layers = [
		{ input: symbol, top: android12 ? 208 : 0, left: android12 ? 208 : 140 },
	];
	if (!android12) {
		const caption = await sharp({
			create: { width, height: 288, channels: 4, background: "#00000000" },
		})
			.composite(await lockup({ width, height: 288 }, 600, true))
			.png()
			.toBuffer();
		layers.push({ input: caption, top: 464, left: 0 });
	}
	const master = await sharp({
		create: { width, height: width, channels: 4, background: "#00000000" },
	})
		.composite(layers)
		.png()
		.toBuffer();
	const write = (file, scale) => writeSquare(master, file, (width * scale) / 4);
	await write(
		path.join(brand, android12 ? "splash_android12.png" : "splash.png"),
		4,
	);
	for (const [density, scale] of Object.entries(densities)) {
		if (android12) {
			for (const theme of ["drawable", "drawable-night"]) {
				await write(
					path.join(android, `${theme}-${density}/android12splash.png`),
					scale,
				);
			}
		} else {
			await write(path.join(android, `drawable-${density}/splash.png`), scale);
		}
	}
	if (!android12) {
		for (const scale of [1, 2, 3]) {
			const suffix = scale === 1 ? "" : `@${scale}x`;
			await write(path.join(ios, `LaunchImage${suffix}.png`), scale);
		}
	}
}
