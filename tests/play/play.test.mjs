// The promotion, against a fake Google Play that remembers what it was asked.
//   node --test tests/play/*.test.mjs
import assert from "node:assert/strict";
import { createVerify, generateKeyPairSync } from "node:crypto";
import { test } from "node:test";
import { explain, main, planPromotion } from "../../tools/play/play.mjs";

const { privateKey, publicKey } = generateKeyPairSync("rsa", { modulusLength: 2048 });
const ACCOUNT = JSON.stringify({
	client_email: "robot@example.iam.gserviceaccount.com", token_uri: "https://token.test/",
	private_key: privateKey.export({ type: "pkcs8", format: "pem" }),
});
const release = (name, code, extra) => ({ name, versionCodes: [String(code)], status: "completed", ...extra });
const notes = [{ language: "fr-FR", text: "Des potions !" }];

function google({ tracks, refuse } = {}) {
	const calls = [];
	const state = tracks ?? [{ track: "alpha", releases: [release("1.3.0", 10300, { releaseNotes: notes })] }, { track: "production" }];
	const answer = (status, body) => new Response(body === undefined ? null : JSON.stringify(body), { status });
	const fetcher = async (url, { method, body, headers } = {}) => {
		if (url === "https://token.test/") {
			const [head, claims, signature] = body.get("assertion").split(".");
			assert.ok(createVerify("RSA-SHA256").update(`${head}.${claims}`).verify(publicKey, signature, "base64url"), "JWT signature");
			return answer(200, { access_token: "jeton" });
		}
		assert.equal(headers.authorization, "Bearer jeton");
		const path = url.split("/com.donttrustyoureyes.game/edits")[1];
		calls.push({ call: `${method} ${path}`, body: body && JSON.parse(body) });
		if (refuse && `${method} ${path}`.startsWith(refuse.on)) return answer(refuse.status, { error: { message: refuse.message } });
		if (method === "POST" && path === "") return answer(200, { id: "e1" });
		if (method === "GET") return answer(200, { tracks: state });
		return method === "DELETE" ? answer(204) : answer(200, {});
	};
	return { calls, names: () => calls.map((c) => c.call), options: { base: "https://play.test", fetcher } };
}
const run = (fake, env) => main({ PLAY_SERVICE_ACCOUNT_JSON: ACCOUNT, ...env }, fake.options);

test("statut lit les pistes et ne change rien", async () => {
	const fake = google();
	assert.match(await run(fake, { ACTION: "statut" }), /alpha : 1\.3\.0 \(code 10300, completed\)\nproduction : vide/);
	assert.deepEqual(fake.names(), ["POST ", "GET /e1/tracks", "DELETE /e1"]);
});

test("verifier fait valider par Google, sans jamais publier", async () => {
	const fake = google();
	assert.match(await run(fake, { ACTION: "verifier", VERSION: "1.3.0" }), /Rien n'a été publié/);
	assert.deepEqual(fake.names(), ["POST ", "GET /e1/tracks", "PUT /e1/tracks/production", "POST /e1:validate", "DELETE /e1"]);
});

test("publier envoie la version testée, avec ses notes, à tous", async () => {
	const fake = google();
	await run(fake, { ACTION: "publier", VERSION: "1.3.0", CONFIRM: "PUBLIER 1.3.0" });
	assert.deepEqual(fake.names().at(-1), "POST /e1:commit");
	assert.deepEqual(fake.calls.find((c) => c.call.startsWith("PUT")).body,
		{ track: "production", releases: [{ name: "1.3.0", versionCodes: ["10300"], status: "completed", releaseNotes: notes }] });
});

for (const confirm of ["", "oui", "publier 1.3.0", "PUBLIER 1.2.0"])
	test(`publier sans la bonne confirmation (« ${confirm} ») ne contacte pas Google`, async () => {
		const fake = google();
		await assert.rejects(run(fake, { ACTION: "publier", VERSION: "1.3.0", CONFIRM: confirm }), /Rien n'est publié/);
		assert.equal(fake.calls.length, 0);
	});

test("le refus du 29 décembre est expliqué et le brouillon est effacé", async () => {
	const fake = google({ refuse: { on: "PUT", status: 400, message: "Precondition check failed." } });
	await assert.rejects(run(fake, { ACTION: "publier", VERSION: "1.3.0", CONFIRM: "PUBLIER 1.3.0" }), /12 testeurs/);
	assert.equal(fake.names().at(-1), "DELETE /e1");
	assert.ok(!fake.names().includes("POST /e1:commit"));
});

test("un refus au moment de publier remonte", async () => {
	const fake = google({ refuse: { on: "POST /e1:commit", status: 403, message: "The caller does not have permission" } });
	await assert.rejects(run(fake, { ACTION: "publier", VERSION: "1.3.0", CONFIRM: "PUBLIER 1.3.0" }), /Publier en production/);
});

test("entrées refusées", async () => {
	const fake = google();
	await assert.rejects(run(fake, { ACTION: "verifier", VERSION: "1.3" }), /1\.2\.3/);
	await assert.rejects(run(fake, { ACTION: "verifier", VERSION: "1.3.0", FROM: "production", TO: "alpha" }), /impossible/);
	await assert.rejects(run(fake, { ACTION: "effacer" }), /inconnue/);
	await assert.rejects(main({ ACTION: "statut" }, fake.options), /PLAY_SERVICE_ACCOUNT_JSON manquant/);
	assert.equal(fake.calls.length, 0);
});

test("planPromotion", () => {
	const alpha = { track: "alpha", releases: [release("1.3.0", 10300)] };
	const production = (...releases) => ({ track: "production", releases });
	const old = release("1.2.0", 10200);
	assert.throws(() => planPromotion(alpha, production(), "1.4.0"), /n'est pas sur la piste alpha \(présentes : 1\.3\.0\)/);
	assert.throws(() => planPromotion(alpha, production(release("1.3.0", 10300)), "1.3.0"), /déjà/);
	assert.throws(() => planPromotion(alpha, production(release("2.0.0", 20000)), "1.3.0"), /déjà/);
	assert.throws(() => planPromotion(alpha, production(), "1.3.0", 0.2), /Première publication/);
	for (const fraction of [0, -1, 1.5, NaN]) assert.throws(() => planPromotion(alpha, production(old), "1.3.0", fraction), /FRACTION/);
	assert.throws(() => planPromotion({ track: "alpha", releases: [release("1.3.0", 10300, { status: "draft" })] }, production(), "1.3.0"), /entièrement/);

	const partial = planPromotion(alpha, production(old), "1.3.0", 0.2);
	assert.deepEqual(partial.map((r) => [r.name, r.status, r.userFraction]), [["1.3.0", "inProgress", 0.2], ["1.2.0", "completed", undefined]]);
	const rolling = release("1.3.0", 10300, { status: "inProgress", userFraction: 0.2 });
	assert.equal(planPromotion(alpha, production(rolling, old), "1.3.0", 0.5)[0].userFraction, 0.5);
	assert.throws(() => planPromotion(alpha, production(rolling, old), "1.3.0", 0.1), /Déjà déployée/);
	assert.equal(planPromotion(alpha, production(rolling, old), "1.3.0").length, 1);
	assert.throws(() => planPromotion(alpha, production({ ...rolling, status: "halted" }, old), "1.3.0"), /arrêté/);
});

test("explain reste muet sur une erreur inconnue", () => assert.equal(explain(500, "Internal error"), ""));
