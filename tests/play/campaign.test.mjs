// The closed test follow-up: it must never say "ready" when Google would refuse.
import assert from "node:assert/strict";
import { test } from "node:test";
import { describe, facts, newLines, parseJournal, summary } from "../../tools/play/campaign.mjs";

const id = (n) => `T${String(n).padStart(2, "0")}`;
const entry = (date, who, type, note = "", version = "") => ({ date, who, type, version, note });
const join = (count, date = "2027-01-02") => Array.from({ length: count }, (_, i) => entry(date, id(i + 1), "inscrit"));
const play = (count, ...days) => days.flatMap((d) => Array.from({ length: count }, (_, i) => entry(d, id(i + 1), "joue")));
const good = [
	entry("2027-01-01", "", "refus"), ...join(12), ...play(12, "2027-01-03", "2027-01-07", "2027-01-11", "2027-01-15"),
	...Array.from({ length: 6 }, (_, i) => entry("2027-01-08", id(i + 1), "retour", `avis ${i + 1}`)),
	entry("2027-01-10", "R1", "corrige", "bulle plus courte", "1.3.1"),
];

test("prêt seulement au bout de 14 jours pleins", () => {
	assert.match(describe(summary(good, "2027-01-15")), /^PAS ENCORE[\s\S]*encore 1 jour/);
	assert.match(describe(summary(good, "2027-01-16")), /^PRÊT/);
	assert.equal(summary(good, "2027-01-10").earliest, "2027-01-16");
});

test("11 testeurs ne suffisent jamais", () =>
	assert.match(describe(summary(join(11), "2027-06-01")), /^PAS ENCORE[\s\S]*11 testeurs inscrits, il en faut 12/));

test("partir puis revenir remet les 14 jours de ce testeur à zéro", () => {
	const left = [...good, entry("2027-01-09", "T12", "sorti"), entry("2027-01-10", "T12", "inscrit")];
	assert.equal(summary(left, "2027-01-16").earliest, "2027-01-24");
	assert.match(describe(summary(left, "2027-01-16")), /^PAS ENCORE/);
});

test("un 13e testeur couvre un départ", () => {
	const spare = [...good, entry("2027-01-02", "T13", "inscrit"), entry("2027-01-09", "T12", "sorti")];
	assert.equal(summary(spare, "2027-01-16").google.length, 0);
});

test("un refus fait repartir les 14 jours, et les anciens retours ne comptent plus", () => {
	const again = summary([...good, entry("2027-01-20", "", "refus")], "2027-01-21");
	assert.equal(again.earliest, "2027-02-03");
	assert.equal(again.feedback.length, 0);
});

test("des testeurs inscrits mais absents : risqué, comme le refus reçu", () => {
	const text = describe(summary(join(12), "2027-01-20"));
	assert.match(text, /^POSSIBLE, MAIS RISQUÉ/);
	assert.match(text, /À relancer aujourd'hui : T01 \(18 j sans jouer\)/);
	assert.match(text, /aucune version n'a encore corrigé/);
});

test("le bilan ne contient que le journal", () => {
	const text = facts(summary(good, "2027-01-16"));
	assert.match(text, /12 testeurs inscrits, dont 12 depuis au moins 14 jours/);
	assert.match(text, /6 retours de 6 testeurs/);
	assert.match(text, /R1 → version 1\.3\.1 : bulle plus courte/);
	assert.match(facts(summary([], "2027-01-16")), /0 testeurs inscrits[\s\S]*rien pour l'instant/);
});

test("ajouts refusés : noms réels, avenir, testeur ou retour inconnu", () => {
	const add = (more) => newLines(good, { date: "2027-01-12", today: "2027-01-12", ...more });
	assert.throws(() => add({ type: "inscrit", who: "parent@example.com" }), /pseudonyme/);
	assert.throws(() => add({ type: "joue", who: "T01", date: "2027-01-13" }), /déjà passé/);
	assert.throws(() => add({ type: "joue", who: "T50" }), /n'était pas inscrit/);
	assert.throws(() => add({ type: "corrige", who: "R9", version: "1.3.1", note: "x" }), /Retour inconnu/);
	assert.throws(() => add({ type: "corrige", who: "R1", note: "x" }), /--version/);
	assert.throws(() => add({ type: "joue", who: "T01", date: "2027-02-30" }), /forme/);
	assert.deepEqual(add({ type: "joue", who: "T01,T02", note: "niveau 9 ; dur" }), ["2027-01-12;T01;joue;;niveau 9, dur", "2027-01-12;T02;joue;;niveau 9, dur"]);
});

test("le journal se relit, même enregistré par Excel", () => {
	assert.deepEqual(parseJournal("\uFEFFdate;qui;type;version;note\r\n2027-01-02;T01;retour;;bloqué au 9\r\n"), [entry("2027-01-02", "T01", "retour", "bloqué au 9")]);
	assert.throws(() => parseJournal("x\n02/01/2027;T01;joue;;"), /ligne 2/);
});
