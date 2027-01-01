// Pure checks used by validate.mjs (no process, no network): easy to test.
import { crc32, deflateSync, inflateRawSync } from "node:zlib";

export const LIMITS = { title: 30, short: 80, full: 4000, notes: 500, aabMB: 200, targetSdk: 36, pageSize: 16384 };
export const ALLOWED_PERMISSIONS = ["android.permission.VIBRATE"];  // what docs/PRIVACY.md promises

/** Same rule as release.yml: 1.2.3 -> 10203. */
export function versionCode(name) {
	const m = /^(\d+)\.(\d+)\.(\d+)$/.exec(name);
	if (!m) throw new Error(`Version « ${name} » : il faut la forme 1.2.3`);
	const [major, minor, patch] = m.slice(1).map(Number);
	if (minor > 99 || patch > 99) throw new Error(`Version « ${name} » : 99 au plus pour les deux derniers nombres`);
	return major * 10000 + minor * 100 + patch;
}

export function latestVersion(tags) {
	return tags.filter((t) => /^v\d+\.\d+\.\d+$/.test(t)).map((t) => t.slice(1))
		.sort((a, b) => versionCode(a) - versionCode(b)).at(-1) ?? null;
}

/** export_presets.cfg -> [{name, platform, ..., options}] */
export function parsePresets(text) {
	const presets = [];
	let target = null;
	for (const line of text.split(/\r?\n/)) {
		const section = /^\[preset\.(\d+)(\.options)?\]$/.exec(line);
		if (section) {
			const preset = (presets[section[1]] ??= { options: {} });
			target = section[2] ? preset.options : preset;
			continue;
		}
		const pair = /^([^=]+)=(.*)$/.exec(line);
		if (pair && target) target[pair[1]] = pair[2].replace(/^"(.*)"$/, "$1");
	}
	return presets;
}

export function presetProblems(presets, packageName) {
	const problems = [];
	const play = presets.find((p) => p.name === "Android Play");
	if (!play) return ["préréglage « Android Play » absent"];
	const o = play.options;
	if (o["gradle_build/export_format"] !== "1") problems.push("« Android Play » ne produit pas un .aab");
	if (Number(o["gradle_build/target_sdk"]) < LIMITS.targetSdk) problems.push(`API cible ${o["gradle_build/target_sdk"]}, il faut ${LIMITS.targetSdk}`);
	if (o["architectures/arm64-v8a"] !== "true") problems.push("arm64-v8a absent (obligatoire)");
	if (o["package/signed"] !== "true") problems.push("le build n'est pas signé");
	for (const p of presets.filter((p) => p.platform === "Android")) {
		if (p.options["package/unique_name"] !== packageName) problems.push(`« ${p.name} » : identifiant ${p.options["package/unique_name"]}`);
		if (!p.exclude_filter?.includes("tests/*")) problems.push(`« ${p.name} » embarque les tests`);
		for (const [key, value] of Object.entries(p.options))
			if (key.startsWith("permissions/") && value === "true" && key !== "permissions/vibrate") problems.push(`« ${p.name} » demande ${key}`);
	}
	return problems;
}

/** Title, short and full description, from the blockquotes of docs/PLAY_STORE.md. */
export function storeTexts(markdown) {
	const quoteAfter = (label) => {
		const at = markdown.indexOf(label);
		if (at < 0) return "";
		const lines = markdown.slice(at).split(/\r?\n/).slice(1);
		const start = lines.findIndex((l) => l.startsWith(">"));
		if (start < 0) return "";
		const end = lines.findIndex((l, i) => i > start && !l.startsWith(">"));
		return lines.slice(start, end < 0 ? undefined : end).map((l) => l.replace(/^> ?/, "")).join("\n").trim();
	};
	return {
		title: /\|\s*Nom de l'app\s*\|\s*(.+?)\s*\|/.exec(markdown)?.[1] ?? "",
		short: quoteAfter("**Description courte**"),
		full: quoteAfter("**Description complète**"),
	};
}

export function textProblem(label, text, max) {
	const length = [...text.trim()].length;
	if (!length) return `${label} : vide`;
	return length > max ? `${label} : ${length} caractères, maximum ${max}` : null;
}

export function pngSize(buffer) {
	if (buffer.length < 24 || buffer.toString("latin1", 1, 4) !== "PNG") throw new Error("pas un PNG");
	return { width: buffer.readUInt32BE(16), height: buffer.readUInt32BE(20) };
}

/** Names (and lazy contents) of a zip: .aab and .apk are zips. */
export function zipEntries(buffer) {
	let end = buffer.length - 22;
	while (end >= 0 && buffer.readUInt32LE(end) !== 0x06054b50) end--;
	if (end < 0) throw new Error("archive illisible");
	const entries = new Map();
	let at = buffer.readUInt32LE(end + 16);
	for (let n = buffer.readUInt16LE(end + 10); n > 0; n--) {
		if (buffer.readUInt32LE(at) !== 0x02014b50) throw new Error("archive abîmée");
		const method = buffer.readUInt16LE(at + 10);
		const size = buffer.readUInt32LE(at + 20);
		const nameLength = buffer.readUInt16LE(at + 28);
		const local = buffer.readUInt32LE(at + 42);
		const name = buffer.toString("utf8", at + 46, at + 46 + nameLength);
		entries.set(name, () => {
			const start = local + 30 + buffer.readUInt16LE(local + 26) + buffer.readUInt16LE(local + 28);
			const data = buffer.subarray(start, start + size);
			return method === 0 ? data : inflateRawSync(data);
		});
		at += 46 + nameLength + buffer.readUInt16LE(at + 30) + buffer.readUInt16LE(at + 32);
	}
	return entries;
}

/** Smallest alignment of the loadable segments of a 64-bit library. */
export function elfAlignment(elf) {
	if (elf.readUInt32BE(0) !== 0x7f454c46 || elf[4] !== 2) throw new Error("pas une bibliothèque 64 bits");
	const table = Number(elf.readBigUInt64LE(32));
	const size = elf.readUInt16LE(54);
	let smallest = Infinity;
	for (let i = 0; i < elf.readUInt16LE(56); i++) {
		const at = table + i * size;
		if (elf.readUInt32LE(at) === 1) smallest = Math.min(smallest, Number(elf.readBigUInt64LE(at + 48)));
	}
	return smallest;
}

/** Fields of a protobuf message: [number, value], value being a Buffer or a number. */
function* fields(message) {
	let at = 0;
	const varint = () => {
		let value = 0, scale = 1, byte;
		do { byte = message[at++]; value += (byte & 127) * scale; scale *= 128; } while (byte & 128);
		return value;
	};
	while (at < message.length) {
		const key = varint(), number = Math.floor(key / 8), type = key % 8;
		if (type === 0) yield [number, varint()];
		else if (type === 2) { const size = varint(); yield [number, message.subarray(at, at += size)]; }
		else if (type === 5 || type === 1) at += type === 5 ? 4 : 8;
		else throw new Error("manifeste illisible");
	}
}

/** Manifest of a bundle (aapt2's XmlNode, a protobuf) -> [{tag, attributes}] in document order. */
export function manifestElements(node, found = []) {
	for (const [number, element] of fields(node)) {
		if (number !== 1) continue;
		const entry = { tag: "", attributes: {} };
		found.push(entry);
		for (const [field, value] of fields(element)) {
			if (field === 3) entry.tag = value.toString();
			if (field === 4) {
				const attribute = Object.fromEntries(fields(value));
				entry.attributes[attribute[2].toString()] = attribute[3]?.toString() ?? "";
			}
			if (field === 5) manifestElements(value, found);
		}
	}
	return found;
}

export function bundleProblems(buffer) {
	const problems = [];
	const entries = zipEntries(buffer);
	const packed = entries.get("base/manifest/AndroidManifest.xml")?.();
	if (!packed) return ["manifeste absent : ce n'est pas un .aab"];
	const manifest = manifestElements(packed);
	// Only what the app asks for: android:permission="..." on a component is a protection, not a request.
	const asked = manifest.filter((e) => e.tag.startsWith("uses-permission")).map((e) => e.attributes.name);
	for (const p of new Set(asked)) if (!ALLOWED_PERMISSIONS.includes(p) && !p?.endsWith(".DYNAMIC_RECEIVER_NOT_EXPORTED_PERMISSION")) problems.push(`autorisation inattendue : ${p}`);
	const target = Number(manifest.find((e) => e.tag === "uses-sdk")?.attributes.targetSdkVersion);
	if (!(target >= LIMITS.targetSdk)) problems.push(`API cible lue dans le .aab : ${target}`);
	if (manifest.find((e) => e.tag === "application")?.attributes.debuggable === "true") problems.push("version de débogage");
	for (const abi of ["arm64-v8a", "armeabi-v7a", "x86_64"]) {
		const libraries = [...entries.keys()].filter((n) => n.startsWith(`base/lib/${abi}/`));
		if (!libraries.length) problems.push(`architecture absente : ${abi}`);
		if (abi === "armeabi-v7a") continue;
		for (const name of libraries) {
			const alignment = elfAlignment(entries.get(name)());
			if (alignment < LIMITS.pageSize) problems.push(`${name} : aligné sur ${alignment}, Google exige 16 Ko`);
		}
	}
	const leaked = [...entries.keys()].filter((n) => /assets\/(tests|tools|build|docs)\/|\.(jks|keystore|env)$/.test(n));
	if (leaked.length) problems.push(`fichiers à ne pas livrer : ${leaked.slice(0, 3).join(", ")}`);
	if (buffer.length > LIMITS.aabMB * 1048576) problems.push(`${Math.round(buffer.length / 1048576)} Mo, maximum ${LIMITS.aabMB}`);
	return problems;
}

/** `adb exec-out screencap` (raw): a header that starts with the size, then RGBA pixels. */
function screencap(raw) {
	const width = raw.length > 16 ? raw.readUInt32LE(0) : 0, height = width && raw.readUInt32LE(4);
	const pixels = width * height, start = raw.length - pixels * 4;
	if (!pixels || start < 0) throw new Error("capture illisible");
	return { width, height, pixels, start };
}

export function pngFromScreencap(raw) {
	const { width, height, start } = screencap(raw);
	const rows = Buffer.alloc(height * (width * 4 + 1));  // each row starts with filter 0
	for (let y = 0; y < height; y++) raw.copy(rows, y * (width * 4 + 1) + 1, start + y * width * 4, start + (y + 1) * width * 4);
	const chunk = (type, data) => {
		const body = Buffer.concat([Buffer.from(type), data]), size = Buffer.alloc(4), sum = Buffer.alloc(4);
		size.writeUInt32BE(data.length);
		sum.writeUInt32BE(crc32(body));
		return Buffer.concat([size, body, sum]);
	};
	const header = Buffer.alloc(13);
	header.writeUInt32BE(width, 0);
	header.writeUInt32BE(height, 4);
	header.set([8, 6], 8);  // 8 bits, RGBA
	return Buffer.concat([Buffer.from("\x89PNG\r\n\x1a\n", "latin1"), chunk("IHDR", header), chunk("IDAT", deflateSync(rows)), chunk("IEND", Buffer.alloc(0))]);
}

/** Share of the most frequent colour of a raw capture. 1 = blank screen. */
export function dominantColour(raw) {
	const { pixels, start } = screencap(raw);
	const counts = new Map();
	let seen = 0;
	for (let i = 0; i < pixels; i += 97, seen++) {
		const colour = raw.readUInt32LE(start + i * 4);
		counts.set(colour, (counts.get(colour) ?? 0) + 1);
	}
	return Math.max(...counts.values()) / seen;
}
