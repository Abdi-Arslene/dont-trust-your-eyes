// Reading the simulated games.
import assert from "node:assert/strict";
import { test } from "node:test";
import { analyse, describe, parse } from "../../tools/play/simulate.mjs";

const level = (more) => ({ level: 1, id: "a", title: "A", par: 10, games: 3, won: 3, moves: [12, 15, 20], falls: 0, dead_ends: {}, silent: 0, unknown: 0, ms: 5, ...more });

test("seules les lignes PLAYER sont lues", () =>
	assert.deepEqual(parse(`Godot Engine\nPLAYER ${JSON.stringify(level())}\r\nPLAYERS DONE`), [level()]));

test("une impasse que le jeu ne signale pas ressort en premier", () => {
	const text = describe(analyse([level(), level({ level: 2, title: "B", silent: 4, dead_ends: { step: 4 } })]));
	assert.match(text, /À CORRIGER[\s\S]*2\. B : 4 fois/);
	assert.match(describe(analyse([level()])), /Toutes les impasses sont signalées/);
});

test("les niveaux les plus durs d'abord, les faciles absents", () => {
	const hard = analyse([level(), level({ level: 2, won: 1, moves: [30] }), level({ level: 3, won: 0, moves: [], dead_ends: { push: 60 } })]).hardest;
	assert.deepEqual(hard.map((h) => h.level), [3, 2]);
});
