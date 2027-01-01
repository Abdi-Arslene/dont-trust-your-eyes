// Plays the levels with simulated players (tests/players.gd) and lists what to fix first.
//   node tools/play/simulate.mjs             3 profiles, once per level: about a minute
//   node tools/play/simulate.mjs --runs 3    more games, steadier figures, longer
// It finds defects for real testers not to stumble on. It does not replace them, and its games
// are never to be reported to Google as tester activity.
// Exit code 1 if a dead end can go unnoticed, or if a level could not be simulated.
import { execFile } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { availableParallelism } from "node:os";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const ROOT = join(dirname(fileURLToPath(import.meta.url)), "..", "..");
const GODOT = process.env.GODOT ?? join(process.env.LOCALAPPDATA ?? "", "Programs/Godot/Godot_v4.5.1-stable_win64_console.exe");
const SHARES = 66;  // two levels each: a slow one does not hold the others back

export function parse(output) {
	return output.split(/\r?\n/).filter((l) => l.startsWith("PLAYER {")).map((l) => JSON.parse(l.slice(7)));
}

const median = (list) => [...list].sort((a, b) => a - b)[Math.floor(list.length / 2)];

/** Where a child would struggle most, judged against the rest of the game. */
export function analyse(levels) {
	const sum = (pick) => levels.reduce((total, l) => total + pick(l), 0);
	const rows = levels.map((l) => {
		const traps = Object.values(l.dead_ends).reduce((a, b) => a + b, 0);
		const lost = l.games - l.won;
		const effort = l.moves.length ? median(l.moves) / l.par : null;
		return { level: l.level, title: l.title, games: l.games, won: l.won, traps, falls: l.falls, effort,
			score: (lost / l.games) * 10 + Math.min(traps / l.games, 20) / 4 + Math.min(effort ?? 10, 10) / 4 };
	});
	return {
		games: sum((l) => l.games), won: sum((l) => l.won), falls: sum((l) => l.falls), traps: rows.reduce((a, r) => a + r.traps, 0),
		silent: levels.filter((l) => l.silent > 0).map((l) => ({ level: l.level, title: l.title, times: l.silent, causes: l.dead_ends })),
		unknown: sum((l) => l.unknown),
		hardest: rows.filter((r) => r.score > 3).sort((a, b) => b.score - a.score).slice(0, 12),
	};
}

export function describe(a) {
	return [
		`${a.games} parties simulées, ${a.won} gagnées, ${a.falls} chutes, ${a.traps} impasses`,
		a.silent.length ? `À CORRIGER : impasses que le jeu ne signale pas\n${a.silent.map((s) => `  ${s.level}. ${s.title} : ${s.times} fois ${JSON.stringify(s.causes)}`).join("\n")}` : "Toutes les impasses sont signalées au joueur",
		...(a.unknown ? [`${a.unknown} situations trop grandes pour être tranchées`] : []),
		"Niveaux à faire essayer en priorité par de vrais joueurs :",
		...a.hardest.map((h) => `  ${h.level}. ${h.title} : ${h.won}/${h.games} gagnées, ${h.traps} impasses, ${h.falls} chutes`),
	].join("\n");
}

async function main() {
	const { values } = parseArgs({ options: { runs: { type: "string", default: "1" } } });
	const out = join(ROOT, "build", "validation");
	mkdirSync(out, { recursive: true });
	writeFileSync(join(out, ".gdignore"), "");
	const levels = [], broken = [];
	let next = 1;
	const worker = async () => {
		while (next <= SHARES) {
			const share = `${next++}/${SHARES}`;
			const text = await new Promise((done) => execFile(GODOT, ["--headless", "-s", "tests/players.gd", "--", share, values.runs],
				{ cwd: ROOT, timeout: 600000, windowsHide: true, maxBuffer: 1 << 26 }, (_error, stdout, stderr) => done(stdout + stderr)));
			if (!/PLAYERS DONE/.test(text) || /SCRIPT ERROR|Parse Error/.test(text)) broken.push(share);
			levels.push(...parse(text));
		}
	};
	await Promise.all(Array.from({ length: Math.max(2, availableParallelism() - 4) }, worker));
	levels.sort((a, b) => a.level - b.level);
	const result = analyse(levels);
	writeFileSync(join(out, "players.json"), JSON.stringify({ ...result, levels }, null, "\t"));
	console.log(describe(result));
	if (broken.length) console.error(`Parties non simulées : ${broken.join(", ")}`);
	process.exitCode = result.silent.length || broken.length ? 1 : 0;
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) await main();
