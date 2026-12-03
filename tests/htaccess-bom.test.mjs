import assert from "node:assert/strict";
import { execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { describe, it } from "node:test";
import { fileURLToPath } from "node:url";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "..");

/** Every .htaccess the repository ships (tracked files only). */
function trackedHtaccess() {
	return execFileSync("git", ["ls-files"], { cwd: root, encoding: "utf8" })
		.split("\n")
		.filter((f) => f === ".htaccess" || f.endsWith("/.htaccess"));
}

describe(".htaccess files", () => {
	it("are found", () => {
		assert.ok(trackedHtaccess().includes("uploads/.htaccess"));
	});

	// A UTF-8 BOM in front of the first directive is an "Invalid command" for
	// Apache: every request under that folder answers 500 and none of the
	// rules (here: no script execution in uploads) is applied.
	it("do not start with a UTF-8 BOM", () => {
		for (const file of trackedHtaccess()) {
			const head = fs.readFileSync(path.join(root, file)).subarray(0, 3);
			assert.notDeepEqual(
				[...head],
				[0xef, 0xbb, 0xbf],
				`${file} starts with a BOM`,
			);
		}
	});
});
