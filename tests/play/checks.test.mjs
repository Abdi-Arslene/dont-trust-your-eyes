// The validation must refuse what Google Play would refuse: each check is tried on something broken.
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import * as check from "../../tools/play/checks.mjs";

const PACKAGE = "com.donttrustyoureyes.game";
const file = (path) => readFileSync(new URL(`../../${path}`, import.meta.url));

/** A minimal zip, stored without compression. */
function zip(files) {
	const locals = [], centrals = [];
	let offset = 0;
	for (const [name, data] of Object.entries(files)) {
		const local = Buffer.alloc(30);
		local.writeUInt32LE(0x04034b50, 0);
		local.writeUInt16LE(name.length, 26);
		const central = Buffer.alloc(46);
		central.writeUInt32LE(0x02014b50, 0);
		central.writeUInt32LE(data.length, 20);
		central.writeUInt16LE(name.length, 28);
		central.writeUInt32LE(offset, 42);
		locals.push(local, Buffer.from(name), data);
		centrals.push(central, Buffer.from(name));
		offset += 30 + name.length + data.length;
	}
	const end = Buffer.alloc(22);
	end.writeUInt32LE(0x06054b50, 0);
	end.writeUInt16LE(Object.keys(files).length, 10);
	end.writeUInt32LE(offset, 16);
	return Buffer.concat([...locals, ...centrals, end]);
}

function elf(alignment) {
	const b = Buffer.alloc(64 + 56);
	b.writeUInt32BE(0x7f454c46, 0);
	b[4] = 2;
	b.writeBigUInt64LE(64n, 32);
	b.writeUInt16LE(56, 54);
	b.writeUInt16LE(1, 56);
	b.writeUInt32LE(1, 64);
	b.writeBigUInt64LE(BigInt(alignment), 64 + 48);
	return b;
}

/** The protobuf aapt2 writes: element = {3: tag, 4: attributes, 5: children}. */
const field = (number, data) => Buffer.concat([Buffer.from([number * 8 + 2, (data.length & 127) | 128, data.length >> 7]), data]);
const element = (tag, attributes = {}, ...children) => field(1, Buffer.concat([
	field(3, Buffer.from(tag)),
	...Object.entries(attributes).map(([name, value]) => field(4, Buffer.concat([field(2, Buffer.from(name)), field(3, Buffer.from(value))]))),
	...children.map((child) => field(5, child)),
]));
const manifestOf = ({ sdk = "36", asks = ["android.permission.VIBRATE"], debuggable = "false" } = {}) => element("manifest", {},
	element("uses-sdk", { targetSdkVersion: sdk }),
	...asks.map((name) => element("uses-permission", { name })),
	element("application", { debuggable }, element("receiver", { permission: "android.permission.DUMP" })));

const bundle = ({ manifest = manifestOf(), alignment = 16384, ...extra } = {}) => zip({
	"base/manifest/AndroidManifest.xml": manifest,
	"base/lib/arm64-v8a/libgodot_android.so": elf(alignment),
	"base/lib/armeabi-v7a/libgodot_android.so": Buffer.from("32 bits"),
	"base/lib/x86_64/libgodot_android.so": elf(16384),
	...extra,
});

test("versions", () => {
	assert.equal(check.versionCode("1.3.0"), 10300);
	assert.throws(() => check.versionCode("1.3"));
	assert.throws(() => check.versionCode("1.100.0"));  // would collide with 2.0.0
	assert.equal(check.latestVersion(["v1.9.0", "v1.10.0", "essai", "v1.2.0"]), "1.10.0");
	assert.equal(check.latestVersion([]), null);
});

test("préréglages : les vrais passent, les mauvais sont refusés", () => {
	const text = file("export_presets.cfg").toString();
	const problems = (t) => check.presetProblems(check.parsePresets(t), PACKAGE);
	assert.deepEqual(problems(text), []);
	assert.match(problems(text.replace('target_sdk="36"', 'target_sdk="34"')).join(), /API cible 34/);
	assert.match(problems(text.replaceAll("permissions/vibrate=true", "permissions/vibrate=true\npermissions/internet=true")).join(), /internet/);
	assert.match(problems(text.replaceAll(PACKAGE, "com.autre")).join(), /identifiant com\.autre/);
	assert.match(problems(text.replaceAll("tests/*, ", "")).join(), /embarque les tests/);
});

test("textes de la fiche", () => {
	const texts = check.storeTexts(file("docs/PLAY_STORE.md").toString());
	assert.equal(texts.title, "Don't Trust Your Eyes");
	assert.match(texts.short, /^Aide Pico .*yeux !$/);
	assert.match(texts.full, /^Pico est coincé[\s\S]*menteurs !$/);
	assert.equal(check.textProblem("x", "é".repeat(80), 80), null);
	assert.match(check.textProblem("x", "é".repeat(81), 80), /81 caractères/);
	assert.match(check.textProblem("x", " \n", 80), /vide/);
});

test("images", () => {
	assert.deepEqual(check.pngSize(file("docs/store/icon-512.png")), { width: 512, height: 512 });
	assert.throws(() => check.pngSize(Buffer.from("pas une image du tout, vraiment")));
});

test("contenu du .aab", () => {
	assert.deepEqual(check.bundleProblems(bundle()), []);
	assert.match(check.bundleProblems(bundle({ manifest: manifestOf({ asks: ["android.permission.VIBRATE", "android.permission.INTERNET"] }) })).join(), /^autorisation inattendue : android\.permission\.INTERNET$/);
	assert.match(check.bundleProblems(bundle({ manifest: manifestOf({ debuggable: "true" }) })).join(), /débogage/);
	assert.match(check.bundleProblems(bundle({ manifest: manifestOf({ sdk: "35" }) })).join(), /API cible.*35/);
	assert.match(check.bundleProblems(bundle({ alignment: 4096 })).join(), /aligné sur 4096/);
	assert.match(check.bundleProblems(bundle({ "base/assets/tests/run_tests.gd": Buffer.from("x") })).join(), /ne pas livrer/);
	assert.match(check.bundleProblems(bundle({ "base/assets/build/validation/device-menu.png.import": Buffer.from("x") })).join(), /ne pas livrer/);
	assert.match(check.bundleProblems(zip({ "AndroidManifest.xml": Buffer.from("apk") })).join(), /pas un \.aab/);
	assert.throws(() => check.bundleProblems(Buffer.alloc(100)), /illisible/);
});

test("écran uni ou dessiné", () => {
	const screen = (paint) => {
		const raw = Buffer.alloc(16 + 100 * 100 * 4);
		raw.writeUInt32LE(100, 0);
		raw.writeUInt32LE(100, 4);
		for (let i = 0; i < 10000; i++) raw.writeUInt32LE(paint(i), 16 + i * 4);
		return raw;
	};
	assert.equal(check.dominantColour(screen(() => 0)), 1);
	assert.deepEqual(check.pngSize(check.pngFromScreencap(screen(() => 0))), { width: 100, height: 100 });
	assert.throws(() => check.dominantColour(Buffer.from("error: device offline")), /illisible/);
	assert.ok(check.dominantColour(screen((i) => i % 7)) < 0.3);
});
