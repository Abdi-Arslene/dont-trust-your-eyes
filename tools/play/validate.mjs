// Everything that must be true before a version goes to Google Play. Publishes nothing.
//   node tools/play/validate.mjs --version 1.4.0          all four steps
//   node tools/play/validate.mjs --only static,tests      some of them
// static: version, listing, images, secrets   tests: the game's own tests, in parallel parts, then simulated players
// build: signed .aab, then what is inside     device: the release APK on an Android emulator
// Exit code 0 only if nothing failed. Logs and the screenshots go to build/validation/.
import { execFile, spawn } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, writeFileSync } from "node:fs";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";
import { parseArgs } from "node:util";
import * as check from "./checks.mjs";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const OUT = join(ROOT, "build", "validation");
const PACKAGE = "com.donttrustyoureyes.game";
const STEPS = ["static", "tests", "build", "device"];
const LOCAL = process.env.LOCALAPPDATA ?? "";
const GODOT = process.env.GODOT ?? join(LOCAL, "Programs/Godot/Godot_v4.5.1-stable_win64_console.exe");
const SDK = process.env.ANDROID_HOME || join(LOCAL, "Android/Sdk");
const JDK = process.env.JAVA_HOME || join(LOCAL, "Programs/jdk-17");
const AVD = process.env.DTYE_AVD ?? "dtye_pixel";

const { values: args } = parseArgs({ options: { version: { type: "string" }, only: { type: "string" } } });
const steps = args.only ? args.only.split(",") : STEPS;
const unknown = steps.filter((s) => !STEPS.includes(s));
if (unknown.length) {
	console.error(`Étape inconnue : ${unknown.join(", ")} (au choix : ${STEPS.join(", ")})`);
	process.exit(2);
}

const results = [];
const sleep = (ms) => new Promise((done) => setTimeout(done, ms));

function report(step, name, state, detail = "") {
	results.push({ step, name, state, detail });
	console.log(`${{ ok: "  OK   ", warn: "  AVERT", fail: "  ÉCHEC" }[state]} [${step}] ${name}${detail ? ` : ${detail}` : ""}`);
}

const verdict = (step, name, problems, detail) => report(step, name, problems.length ? "fail" : "ok", problems.join(" ; ") || detail);

/** Never throws: a program that cannot start is a failed one. */
function run(file, argv, { timeout = 120000, env, binary = false } = {}) {
	return new Promise((done) => {
		execFile(file, argv, { cwd: ROOT, timeout, windowsHide: true, maxBuffer: 1 << 28, encoding: "buffer", env: { ...process.env, ...env } },
			(error, stdout, stderr) => {
				const text = Buffer.concat([stdout, stderr]).toString("utf8");
				done({ ok: !error, out: binary ? stdout : text, reason: error ? (error.killed ? "délai dépassé" : `code ${error.code}`) : "" });
			});
	});
}

const git = async (...argv) => (await run("git", argv)).out.trim();
const read = (path) => readFileSync(join(ROOT, path));

async function staticChecks() {
	const step = "static";
	const last = check.latestVersion((await git("tag", "-l")).split(/\r?\n/));
	if (args.version) {
		const problems = [];
		try {
			const code = check.versionCode(args.version);
			if (last && code <= check.versionCode(last)) problems.push(`doit dépasser ${last}, déjà envoyée`);
			verdict(step, "Numéro de version", problems, `${args.version} (code ${code}), après ${last ?? "aucune"}`);
		} catch (error) {
			verdict(step, "Numéro de version", [error.message]);
		}
	} else report(step, "Numéro de version", "warn", `non vérifié (ajouter --version), dernière : ${last ?? "aucune"}`);

	const dirty = await git("status", "--porcelain");
	report(step, "Tout est dans Git", dirty ? "warn" : "ok", dirty ? `${dirty.split(/\r?\n/).length} fichier(s) non validé(s) : ils ne seraient pas publiés` : "");
	if (last) {
		const changed = await git("diff", "--name-only", `v${last}`, "--", "src", "scenes", "levels", "assets", "project.godot", "export_presets.cfg");
		report(step, "Nouveautés du jeu", changed ? "ok" : "warn", changed ? `${changed.split(/\r?\n/).length} fichier(s) depuis v${last}` : `le jeu est identique à v${last} : rien à renvoyer, promouvoir v${last}`);
		const notes = await git("diff", "--name-only", `v${last}`, "--", "distribution/whatsnew");
		if (changed && !notes) report(step, "Notes de version à jour", "warn", `les mêmes que v${last}`);
	}
	const secrets = (await git("ls-files")).split(/\r?\n/).filter((f) => /\.(jks|b64|keystore|p12|pem|env)$|service.?account.*\.json$|export_credentials/i.test(f));
	verdict(step, "Aucun secret dans Git", secrets);

	verdict(step, "Préréglages Android", check.presetProblems(check.parsePresets(read("export_presets.cfg").toString()), PACKAGE));
	const doc = read("docs/PLAY_STORE.md").toString();
	const texts = check.storeTexts(doc);
	verdict(step, "Textes de la fiche", [
		check.textProblem("nom", texts.title, check.LIMITS.title),
		check.textProblem("description courte", texts.short, check.LIMITS.short),
		check.textProblem("description complète", texts.full, check.LIMITS.full),
	].filter(Boolean));
	verdict(step, "Notes de version", readdirSync(join(ROOT, "distribution/whatsnew"))
		.map((f) => check.textProblem(f, read(`distribution/whatsnew/${f}`).toString(), check.LIMITS.notes)).filter(Boolean));
	const count = JSON.parse(read("levels/levels.json")).length;
	const promised = Number(/(\d+) NIVEAUX D'AVENTURE/.exec(texts.full)?.[1]);
	verdict(step, "Nombre de niveaux annoncé", promised === count ? [] : [`la fiche dit ${promised}, le jeu en a ${count}`], `${count}`);

	const problems = [];
	const expect = (file, width, height) => {
		const size = check.pngSize(read(`docs/store/${file}`));
		if (size.width !== width || size.height !== height) problems.push(`${file} : ${size.width}×${size.height}, il faut ${width}×${height}`);
	};
	expect("icon-512.png", 512, 512);
	expect("feature-graphic.png", 1024, 500);
	const shots = readdirSync(join(ROOT, "docs/store")).filter((f) => /^screenshot-.*\.png$/.test(f));
	if (shots.length < 2 || shots.length > 8) problems.push(`${shots.length} captures, il en faut 2 à 8`);
	for (const shot of shots) {
		const { width, height } = check.pngSize(read(`docs/store/${shot}`));
		if (Math.abs(height / width - 16 / 9) > 0.01 || width < 1080) problems.push(`${shot} : ${width}×${height}, il faut du 9:16 d'au moins 1080`);
	}
	verdict(step, "Images de la fiche", problems, `icône, bannière, ${shots.length} captures`);
}

async function gameTests() {
	const step = "tests";
	const imported = await run(GODOT, ["--headless", "--import"]);
	if (!imported.ok) return report(step, "Import du projet", "fail", imported.reason);
	// These parts mostly wait for animations: many at once cost little, but stay under the number of cores.
	const ui = Math.max(2, Math.min(10, availableParallelism() - 6));
	const parts = [["run_tests", "rules"], ["run_tests", "generator"], ["smoke_test", "modes"]];
	for (let i = 1; i <= 3; i++) parts.push(["run_tests", "levels", `${i}/3`]);
	for (let i = 1; i <= ui; i++) parts.push(["smoke_test", "levels", `${i}/${ui}`]);
	await Promise.all(parts.map(async ([script, ...part]) => {
		const result = await run(GODOT, ["--headless", "-s", `tests/${script}.gd`, "--", ...part], { timeout: 300000 });
		const name = `${script} ${part.join(" ")}`;
		const log = join(OUT, `${name.replace(/[ /]/g, "-")}.log`);
		writeFileSync(log, result.out);
		// The exit code alone is not enough: Godot can end with 0 after a script error.
		const problems = [];
		if (!result.ok) problems.push(result.reason);
		if (!/(ALL TESTS|SMOKE TEST) PASSED/.test(result.out)) problems.push("pas de ligne « PASSED »");
		if (/SCRIPT ERROR|Parse Error/.test(result.out)) problems.push("erreur de script");
		verdict(step, name, problems.length ? [...problems, `voir ${log}`] : []);
	}));
	// Alone: it uses every core, and the tests above are timed.
	const players = await run(process.execPath, ["tools/play/simulate.mjs"], { timeout: 300000, env: { GODOT } });
	writeFileSync(join(OUT, "players.log"), players.out);
	verdict(step, "Joueurs simulés", players.ok ? [] : ["impasse non signalée ou niveau non joué, voir build/validation/players.log"], players.out.split(/\r?\n/)[0]);
}

function exportGame(preset, output) {
	return run("powershell", ["-NoProfile", "-ExecutionPolicy", "Bypass", "-File", "tools/export_release.ps1", "-Preset", preset, "-Output", output], { timeout: 600000 });
}

async function bundle() {
	const step = "build";
	const output = "build/validation/dont-trust-your-eyes.aab";
	const started = Date.now();
	const built = await exportGame("Android Play", output);
	writeFileSync(join(OUT, "export-aab.log"), built.out);
	if (!built.ok) return report(step, "Build du .aab", "fail", `${built.reason}, voir build/validation/export-aab.log`);
	const aab = read(output);
	report(step, "Build du .aab", "ok", `${(aab.length / 1048576).toFixed(0)} Mo en ${Math.round((Date.now() - started) / 1000)} s`);
	verdict(step, "Contenu du .aab", check.bundleProblems(aab), "API 36, autorisations, architectures, pages de 16 Ko");
	const [signed, certificate] = await Promise.all([
		run(join(JDK, "bin/jarsigner"), ["-J-Duser.language=en", "-verify", join(ROOT, output)]),
		run(join(JDK, "bin/keytool"), ["-J-Duser.language=en", "-printcert", "-jarfile", join(ROOT, output)]),
	]);
	const problems = [];
	if (!signed.ok || !/jar verified/.test(signed.out)) problems.push("signature invalide");
	if (!/SHA256:/.test(certificate.out)) problems.push("certificat illisible");
	if (/CN=Android Debug/.test(certificate.out)) problems.push("signé avec la clé de débogage");
	verdict(step, "Signature", problems, "clé d'envoi, pas la clé de débogage");
}

/** `meanwhile` runs while the emulator boots, and ends before adb is used: each export restarts the adb server. */
async function device(meanwhile) {
	const step = "device";
	const adbPath = join(SDK, "platform-tools/adb");
	const serial = "emulator-5584";  // not the default port: a phone or emulator already in use is left alone
	const adb = (argv, options) => run(adbPath, ["-s", serial, ...argv], options);
	const output = "build/validation/emulator.apk";
	const built = await exportGame("Android", output);  // the preset with x86_64
	writeFileSync(join(OUT, "export-apk.log"), built.out);
	if (!built.ok) {
		report(step, "Build de l'APK", "fail", `${built.reason}, voir build/validation/export-apk.log`);
		return meanwhile();
	}

	// -read-only: the AVD keeps its state.
	const emulator = spawn(join(SDK, "emulator/emulator"), ["-avd", AVD, "-port", "5584", "-read-only", "-no-window", "-no-audio", "-no-boot-anim", "-no-snapshot-save", "-gpu", "host"],
		{ stdio: "ignore", windowsHide: true });
	let gone = null;
	emulator.on("error", (error) => { gone = error.message; });
	emulator.on("exit", (code) => { gone = `arrêté, code ${code}`; });
	try {
		await meanwhile();
		const limit = Date.now() + 180000;
		while (!gone && Date.now() < limit && (await adb(["shell", "getprop", "sys.boot_completed"], { timeout: 10000 })).out.trim() !== "1") await sleep(1000);
		if (gone || Date.now() >= limit) return report(step, "Démarrage de l'émulateur", "fail", gone ?? "plus de 3 minutes");
		report(step, "Démarrage de l'émulateur", "ok", AVD);

		// An older copy may be signed with another key. Thanks to -read-only, the AVD itself still has it afterwards.
		await adb(["uninstall", PACKAGE]);
		const installed = await adb(["install", "-r", join(ROOT, output)]);
		if (!/Success/.test(installed.out)) return report(step, "Installation", "fail", installed.out.trim().slice(-200));
		report(step, "Installation", "ok");
		await adb(["logcat", "-c"]);

		const launch = () => adb(["shell", "monkey", "-p", PACKAGE, "-c", "android.intent.category.LAUNCHER", "1"]);
		const pid = async () => (await adb(["shell", "pidof", PACKAGE])).out.trim();
		const look = async (name) => {
			// The picture measured is the picture saved: two captures could show two different screens.
			const raw = (await adb(["exec-out", "screencap"], { binary: true })).out;
			writeFileSync(join(OUT, `${name}.png`), check.pngFromScreencap(raw));
			return check.dominantColour(raw);
		};
		const focused = async () => /mCurrentFocus=.*/.exec((await adb(["shell", "dumpsys", "window"])).out)?.[0].includes(PACKAGE) ?? false;
		/** What is wrong with the screen, once the game had time to draw: the home screen or a blank one do not count. */
		const screenProblems = async (name) => {
			// The loading picture is nearly one colour too: the game has to be seen drawn twice in a row.
			const limit = Date.now() + 30000;
			let share = 1;
			for (let drawn = 0; drawn < 2 && Date.now() < limit;) {
				await sleep(1500);
				share = await look(name);
				drawn = share <= 0.95 && await focused() ? drawn + 1 : 0;
			}
			return [!(await focused()) && "le jeu n'est pas au premier plan", share > 0.95 && "écran uni"];
		};

		await launch();
		const atStart = await screenProblems("device-menu");
		const first = await pid();
		verdict(step, "Le jeu démarre et dessine", [!first && "processus absent", ...atStart].filter(Boolean), "build/validation/device-menu.png");

		// Fixed seed: a crash found here can be played again.
		const monkey = await adb(["shell", "monkey", "-p", PACKAGE, "-s", "42", "--throttle", "40", "--pct-touch", "60", "--pct-motion", "40", "400"]);
		await look("device-played");
		verdict(step, "400 gestes au hasard", [/CRASH|ANR|aborted/i.test(monkey.out) && "plantage", (await pid()) !== first && "le jeu a redémarré"].filter(Boolean));

		await adb(["shell", "input", "keyevent", "KEYCODE_HOME"]);
		await sleep(2000);
		await launch();
		const atReturn = await screenProblems("device-resumed");
		verdict(step, "Retour après l'écran d'accueil", [(await pid()) !== first && "le jeu a redémarré", ...atReturn].filter(Boolean));

		for (const [name, size, density] of [["petit téléphone", "720x1280", 320], ["tablette", "1600x2560", 320], ["paysage", "2400x1080", 420]]) {
			await adb(["shell", "am", "force-stop", PACKAGE]);
			await adb(["shell", "wm", "size", size]);
			await adb(["shell", "wm", "density", String(density)]);
			await sleep(1500);
			await launch();
			const file = `device-${name.replaceAll(" ", "-").replaceAll("é", "e")}`;
			const problems = await screenProblems(file);
			const shown = check.pngSize(readFileSync(join(OUT, `${file}.png`)));
			if (`${shown.width}x${shown.height}` !== size) problems.push(`écran de ${shown.width}x${shown.height} au lieu de ${size}`);
			const before = await pid();
			const played = await adb(["shell", "monkey", "-p", PACKAGE, "-s", "7", "--throttle", "40", "--pct-touch", "60", "--pct-motion", "40", "150"]);
			await look(`${file}-joue`);
			verdict(step, `Écran : ${name}`, [...problems, /CRASH|ANR|aborted/i.test(played.out) && "plantage", (!before || (await pid()) !== before) && "le jeu a redémarré"].filter(Boolean), `build/validation/${file}.png`);
		}

		const log = (await adb(["logcat", "-d", "-v", "brief"])).out;
		writeFileSync(join(OUT, "logcat.txt"), log);
		const errors = log.split(/\r?\n/).filter((l) => /FATAL EXCEPTION|Fatal signal|SCRIPT ERROR|ANR in/.test(l) && (!/ANR in/.test(l) || l.includes(PACKAGE)));
		verdict(step, "Journal sans erreur grave", errors.slice(0, 3));
		const requested = /requested permissions:([\s\S]*?)(?:install|runtime) permissions:/.exec((await adb(["shell", "dumpsys", "package", PACKAGE])).out)?.[1] ?? "";
		const asked = requested.match(/android\.permission\.[A-Z_]+/g) ?? ["liste illisible"];
		verdict(step, "Autorisations", [...new Set(asked)].filter((p) => !check.ALLOWED_PERMISSIONS.includes(p)), "vibration seulement");
	} finally {
		await adb(["emu", "kill"], { timeout: 10000 });
		for (let i = 0; i < 20 && !gone; i++) await sleep(500);
		if (!gone) emulator.kill();
	}
}

mkdirSync(OUT, { recursive: true });
writeFileSync(join(OUT, ".gdignore"), "");  // or Godot imports the captures, and ships them inside the game
const began = Date.now();
const guard = (step, action, ...given) => steps.includes(step)
	? action(...given).catch((error) => report(step, "Étape interrompue", "fail", error.message)) : Promise.resolve();
const missing = [["tests", GODOT], ["build", GODOT], ["device", AVD && join(SDK, "emulator")]].filter(([s, path]) => steps.includes(s) && !existsSync(path));
for (const [step, path] of missing) report(step, "Outil introuvable", "fail", path);
if (!missing.length) {
	// The tests are timed: nothing heavy runs beside them. The two exports share .godot/: one after the other.
	await Promise.all([guard("static", staticChecks), guard("tests", gameTests)]);
	const build = () => guard("build", bundle);
	await (steps.includes("device") ? guard("device", device, build) : build());
}
const failed = results.filter((r) => r.state === "fail").length;
const warned = results.filter((r) => r.state === "warn").length;
const skipped = STEPS.filter((s) => !steps.includes(s));
writeFileSync(join(OUT, "report.json"), JSON.stringify({ version: args.version ?? null, commit: await git("rev-parse", "HEAD"), steps, skipped, failed, warned, results }, null, "\t"));
console.log(`\n${failed ? `REFUSÉ : ${failed} échec(s)` : skipped.length ? `OK, MAIS INCOMPLET (non fait : ${skipped.join(", ")})` : "VALIDÉ"} · ${warned} avertissement(s) · ${Math.round((Date.now() - began) / 1000)} s`);
process.exit(failed ? 1 : 0);
