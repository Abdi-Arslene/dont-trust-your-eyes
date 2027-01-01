// Follows the closed test Google asks for before production (docs/TEST_FERME.md).
//   node tools/play/campaign.mjs                                     where the test stands, and who to call
//   node tools/play/campaign.mjs ajouter inscrit T01,T02             testers who joined
//   node tools/play/campaign.mjs ajouter joue T01 "niveaux 1 à 6"    a day somebody really played
//   node tools/play/campaign.mjs ajouter retour T01 "bloqué au 9"    what they said (gets a number: R1)
//   node tools/play/campaign.mjs ajouter corrige R1 "…" --version 1.3.1
//   node tools/play/campaign.mjs ajouter sorti T02                   left the test
//   node tools/play/campaign.mjs ajouter refus                       Google refused production that day
//   node tools/play/campaign.mjs bilan                               the facts for Google's questions
// Options: --date 2027-01-02 (today by default). The journal stays on this PC: the repository is public.
import { appendFileSync, existsSync, mkdirSync, readFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath, pathToFileURL } from "node:url";
import { parseArgs } from "node:util";

const JOURNAL = join(dirname(fileURLToPath(import.meta.url)), "..", "..", "docs", "test-ferme", "journal.csv");
const HEADER = "date;qui;type;version;note";
const TYPES = ["inscrit", "sorti", "joue", "retour", "corrige", "refus"];
export const GOOGLE = { testers: 12, days: 14 };
/** Ours, not Google's: Google does not publish what "engaged" means. */
export const ADVICE = { playDays: 4, silentDays: 3, feedbackFrom: 6 };

const dayNumber = (date) => Math.round(Date.parse(`${date}T00:00:00Z`) / 86400000);
const dateOf = (number) => new Date(number * 86400000).toISOString().slice(0, 10);
const validDate = (date) => /^\d{4}-\d{2}-\d{2}$/.test(date) && !Number.isNaN(Date.parse(date)) && dateOf(dayNumber(date)) === date;

export function parseJournal(text) {
	return text.replace(/^\uFEFF/, "").split(/\r?\n/).slice(1).filter((l) => l.trim()).map((line, i) => {
		const [date, who, type, version, ...note] = line.split(";");
		const entry = { date, who, type, version, note: note.join(";") };
		if (!validDate(date) || !TYPES.includes(type)) throw new Error(`Journal, ligne ${i + 2} illisible : ${line}`);
		return entry;
	});
}

/** Checks a new entry and returns the lines to add. */
export function newLines(entries, { type, who = "", note = "", version = "", date, today }) {
	if (!TYPES.includes(type)) throw new Error(`Type inconnu : ${type} (au choix : ${TYPES.join(", ")})`);
	if (!validDate(date)) throw new Error(`Date « ${date} » : il faut la forme 2027-01-02`);
	if (dayNumber(date) > dayNumber(today)) throw new Error("On ne note que ce qui s'est déjà passé");
	const text = note.replace(/\s*[;\r\n]+\s*/g, ", ").trim();
	const numbers = entries.filter((e) => e.type === "retour").length;
	if (type === "refus") return [`${date};;refus;;${text}`];
	if (type === "corrige") {
		if (!/^R\d+$/.test(who) || Number(who.slice(1)) < 1 || Number(who.slice(1)) > numbers) throw new Error(`Retour inconnu : ${who}`);
		if (!/^\d+\.\d+\.\d+$/.test(version) || !text) throw new Error("Une correction a besoin de --version 1.2.3 et de ce qui a changé");
		return [`${date};${who};corrige;${version};${text}`];
	}
	const testers = who.split(",");
	for (const t of testers) if (!/^T\d{2}$/.test(t)) throw new Error(`« ${t} » : utilise un pseudonyme T01 à T99, jamais un nom ou une adresse`);
	if (type !== "inscrit") for (const t of testers)
		if (!testersAt(entries, date).some((x) => x.id === t)) throw new Error(`${t} n'était pas inscrit le ${date}`);
	if (type === "retour" && (testers.length > 1 || !text)) throw new Error("Un retour = un testeur et ce qu'il a dit");
	return testers.map((t) => `${date};${t};${type};${version};${text}`);
}

/** Testers opted in on that date, with the start of their unbroken presence. */
function testersAt(entries, date) {
	const since = new Map();
	const moves = entries.filter((e) => ["inscrit", "sorti"].includes(e.type) && dayNumber(e.date) <= dayNumber(date));
	for (const e of moves.sort((a, b) => dayNumber(a.date) - dayNumber(b.date))) {
		if (e.type === "sorti") since.delete(e.who);
		else if (!since.has(e.who)) since.set(e.who, e.date);
	}
	return [...since].map(([id, start]) => ({ id, start }));
}

export function summary(entries, today) {
	const now = dayNumber(today);
	const past = entries.filter((e) => dayNumber(e.date) <= now);
	const refusal = past.filter((e) => e.type === "refus").map((e) => e.date).sort().at(-1) ?? null;
	// After a refusal Google wants 14 more days: what came before does not count again.
	const from = refusal ? dayNumber(refusal) : -Infinity;
	const testers = testersAt(past, today).map(({ id, start }) => {
		const counted = Math.max(dayNumber(start), from);
		const played = [...new Set(past.filter((e) => e.type === "joue" && e.who === id && dayNumber(e.date) >= counted).map((e) => dayNumber(e.date)))].sort((a, b) => a - b);
		return { id, days: now - counted, ready: counted + GOOGLE.days, played: played.length, silent: now - (played.at(-1) ?? counted) };
	});
	const feedback = past.filter((e) => e.type === "retour").map((e, i) => {
		const fix = past.find((f) => f.type === "corrige" && f.who === `R${i + 1}`);
		return { id: `R${i + 1}`, from: e.who, date: e.date, note: e.note, fix: fix ? { version: fix.version, note: fix.note } : null };
	}).filter((f) => dayNumber(f.date) >= from);
	const order = testers.map((t) => t.ready).sort((a, b) => a - b);
	const earliest = order.length >= GOOGLE.testers ? order[GOOGLE.testers - 1] : null;
	const google = [], advice = [];
	if (testers.length < GOOGLE.testers) google.push(`${testers.length} testeurs inscrits, il en faut ${GOOGLE.testers}`);
	else if (earliest > now) google.push(`encore ${earliest - now} jour(s) pour que ${GOOGLE.testers} testeurs aient ${GOOGLE.days} jours d'affilée`);
	const active = testers.filter((t) => t.played >= ADVICE.playDays).length;
	if (active < GOOGLE.testers) advice.push(`${active} testeurs ont joué au moins ${ADVICE.playDays} jours, vise ${GOOGLE.testers}`);
	const voices = new Set(feedback.map((f) => f.from)).size;
	if (voices < ADVICE.feedbackFrom) advice.push(`${voices} testeurs ont donné un avis, vise ${ADVICE.feedbackFrom}`);
	if (!feedback.some((f) => f.fix)) advice.push("aucune version n'a encore corrigé quelque chose qu'un testeur a signalé");
	return { today, refusal, testers, feedback, earliest: earliest === null ? null : dateOf(earliest), google, advice, active, voices };
}

export function describe(s) {
	const lines = [s.google.length ? "PAS ENCORE : Google refuserait la demande" : s.advice.length ? "POSSIBLE, MAIS RISQUÉ : le minimum est atteint, l'activité est faible" : "PRÊT à demander l'accès à la production"];
	lines.push(...s.google.map((x) => `  règle Google  : ${x}`), ...s.advice.map((x) => `  notre conseil : ${x}`));
	if (s.earliest) lines.push(`Première date possible : ${s.earliest}`);
	if (!s.refusal) lines.push("Aucun refus noté : ajoute la date du dernier (ajouter refus --date …), les 14 jours repartent de là.");
	const quiet = s.testers.filter((t) => t.silent >= ADVICE.silentDays);
	if (quiet.length) lines.push(`À relancer aujourd'hui : ${quiet.map((t) => `${t.id} (${t.silent} j sans jouer)`).join(", ")}`);
	const open = s.feedback.filter((f) => !f.fix);
	if (open.length) lines.push("Retours sans suite :", ...open.map((f) => `  ${f.id} ${f.from} : ${f.note}`));
	return lines.join("\n");
}

/** Only what the journal proves. The developer writes the answers from it. */
export function facts(s) {
	const fixed = s.feedback.filter((f) => f.fix);
	const played = s.testers.map((t) => t.played).sort((a, b) => a - b);
	return [
		`# Faits pour la demande d'accès (au ${s.today})`, "",
		"Seulement ce qui est dans le journal. Complète avec ce que tu as vu, sans rien embellir.", "",
		"## Activité des testeurs",
		`- ${s.testers.length} testeurs inscrits, dont ${s.testers.filter((t) => t.days >= GOOGLE.days).length} depuis au moins ${GOOGLE.days} jours`,
		`- ${s.active} ont joué au moins ${ADVICE.playDays} jours différents${played.length ? ` (de ${played[0]} à ${played.at(-1)} jours selon les testeurs)` : ""}`, "",
		"## Retours reçus", `- ${s.feedback.length} retours de ${s.voices} testeurs`, ...s.feedback.map((f) => `- ${f.id} (${f.from}, ${f.date}) : ${f.note}`), "",
		"## Ce qui a changé grâce au test", ...(fixed.length ? fixed.map((f) => `- ${f.id} → version ${f.fix.version} : ${f.fix.note}`) : ["- rien pour l'instant"]),
	].join("\n");
}

function main() {
	const { values, positionals: [command = "etat", type, ...rest] } = parseArgs({ allowPositionals: true, options: { date: { type: "string" }, version: { type: "string" } } });
	const local = new Date();
	const today = [local.getFullYear(), local.getMonth() + 1, local.getDate()].map((n) => String(n).padStart(2, "0")).join("-");
	const entries = existsSync(JOURNAL) ? parseJournal(readFileSync(JOURNAL, "utf8")) : [];
	if (command === "ajouter") {
		const [who, note] = type === "refus" ? ["", rest.join(" ")] : [rest[0], rest.slice(1).join(" ")];
		const lines = newLines(entries, { type, who, note, version: values.version, date: values.date ?? today, today });
		mkdirSync(dirname(JOURNAL), { recursive: true });
		if (!existsSync(JOURNAL)) appendFileSync(JOURNAL, `\uFEFF${HEADER}\n`);  // the BOM lets Excel read the accents
		appendFileSync(JOURNAL, `${lines.join("\n")}\n`);
		console.log(`Noté : ${lines.join(" | ")}${type === "retour" ? ` → R${entries.filter((e) => e.type === "retour").length + 1}` : ""}`);
	} else if (command === "etat" || command === "bilan") {
		const s = summary(entries, values.date ?? today);
		console.log(command === "etat" ? describe(s) : facts(s));
	} else throw new Error(`Commande inconnue : ${command} (etat, ajouter, bilan)`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
	try { main(); } catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}
