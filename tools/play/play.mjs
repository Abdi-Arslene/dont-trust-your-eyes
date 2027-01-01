// Reads the Google Play tracks and promotes a tested version, without rebuilding it.
// Runs in GitHub Actions (.github/workflows/promote.yml), the only place that has the service account.
//   ACTION=statut                                   what is on each track
//   ACTION=verifier VERSION=1.3.0                   prepares the promotion, asks Google to check it, publishes nothing
//   ACTION=publier  VERSION=1.3.0 CONFIRM="PUBLIER 1.3.0"
// Optional: FROM (alpha), TO (production), FRACTION (0.2 = 20 % of the players, updates only).
import { createSign } from "node:crypto";
import { appendFileSync } from "node:fs";
import { pathToFileURL } from "node:url";

const PACKAGE = "com.donttrustyoureyes.game";
const TRACKS = ["internal", "alpha", "beta", "production"];

/** Errors whose cause is known, in words the developer can act on. */
export function explain(status, message) {
	if (/precondition check failed/i.test(message))
		return "Google refuse cette piste pour l'instant. Pour la production, la cause habituelle est que l'accès n'est pas encore accordé : il faut 12 testeurs inscrits pendant 14 jours d'affilée, puis Play Console > Tableau de bord > Demander l'accès à la production.";
	if (/draft app/i.test(message)) return "L'app est encore à l'état de brouillon : termine la fiche et le premier examen dans la Play Console.";
	if (status === 401 || status === 403) return "Le compte de service n'a pas ce droit : Play Console > Utilisateurs et autorisations (« Publier en production » pour la production).";
	if (status === 404) return "App inconnue de ce compte de service : vérifie l'identifiant et l'invitation dans la Play Console.";
	return "";
}

export async function connect(account, { base = "https://androidpublisher.googleapis.com", fetcher = fetch } = {}) {
	const encode = (value) => Buffer.from(JSON.stringify(value)).toString("base64url");
	const now = Math.floor(Date.now() / 1000);
	const unsigned = `${encode({ alg: "RS256", typ: "JWT" })}.${encode({
		iss: account.client_email, scope: "https://www.googleapis.com/auth/androidpublisher", aud: account.token_uri, iat: now, exp: now + 3600,
	})}`;
	const signature = createSign("RSA-SHA256").update(unsigned).sign(account.private_key, "base64url");
	const answer = await fetcher(account.token_uri, {
		method: "POST",
		body: new URLSearchParams({ grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: `${unsigned}.${signature}` }),
	});
	if (!answer.ok) throw new Error(`Connexion à Google refusée (${answer.status}) : vérifie le secret PLAY_SERVICE_ACCOUNT_JSON`);
	const { access_token: token } = await answer.json();
	return async (method, path, body) => {
		const response = await fetcher(`${base}/androidpublisher/v3/applications/${PACKAGE}/edits${path}`, {
			method,
			headers: { authorization: `Bearer ${token}`, ...(body && { "content-type": "application/json" }) },
			body: body && JSON.stringify(body),
		});
		const text = await response.text();
		if (response.ok) return text ? JSON.parse(text) : {};
		let message = text;
		try { message = JSON.parse(text).error.message; } catch { /* not JSON: keep the text */ }
		throw new Error(`${message} (${response.status})\n${explain(response.status, message)}`.trim());
	};
}

const highest = (releases) => Math.max(0, ...releases.flatMap((r) => r.versionCodes ?? []).map(Number));

/** The releases the target track must hold after the promotion. Throws if it makes no sense. */
export function planPromotion(source, target, version, fraction = 1) {
	const release = (source.releases ?? []).find((r) => r.name === version && r.versionCodes?.length);
	if (!release) throw new Error(`La version ${version} n'est pas sur la piste ${source.track} (présentes : ${(source.releases ?? []).map((r) => r.name).join(", ") || "aucune"})`);
	if (release.status !== "completed") throw new Error(`La version ${version} n'est pas entièrement déployée sur ${source.track} (${release.status})`);
	if (!(fraction > 0 && fraction <= 1)) throw new Error("FRACTION : un nombre au-dessus de 0, jusqu'à 1");
	const current = target.releases ?? [];
	const live = current.find((r) => r.status === "completed");
	const code = highest([release]);
	if (live && highest([live]) >= code) throw new Error(`La piste ${target.track} a déjà la version ${live.name} (code ${highest([live])})`);
	const rolling = current.find((r) => ["inProgress", "halted"].includes(r.status));
	if (rolling && highest([rolling]) > code) throw new Error(`Une version plus récente (${rolling.name}) est déjà en cours de déploiement sur ${target.track}`);
	if (rolling?.status === "halted" && highest([rolling]) === code) throw new Error(`Le déploiement de ${version} a été arrêté : reprends-le à la main dans la Play Console`);
	if (fraction < 1 && !live) throw new Error("Première publication sur cette piste : Google n'accepte pas de déploiement progressif, laisse FRACTION à 1");
	if (fraction < 1 && rolling && highest([rolling]) === code && rolling.userFraction >= fraction) throw new Error(`Déjà déployée à ${rolling.userFraction * 100} %`);
	const next = { name: release.name, versionCodes: release.versionCodes, status: fraction < 1 ? "inProgress" : "completed" };
	if (release.releaseNotes) next.releaseNotes = release.releaseNotes;
	if (fraction < 1) next.userFraction = fraction;
	return fraction < 1 ? [next, live] : [next];  // a partial rollout keeps the version the others have
}

export function describe(tracks) {
	return tracks.map(({ track, releases = [] }) => `${track} : ${releases.map((r) =>
		`${r.name ?? "sans nom"} (code ${(r.versionCodes ?? []).join(", ") || "-"}, ${r.status}${r.userFraction ? ` ${r.userFraction * 100} %` : ""})`).join(" ; ") || "vide"}`).join("\n");
}

export async function main(env, options) {
	const { ACTION: action = "statut", VERSION: version = "", FROM: from = "alpha", TO: to = "production", CONFIRM: confirm = "" } = env;
	const fraction = Number(env.FRACTION || 1);
	// Everything that can be refused here is refused before talking to Google.
	if (!["statut", "verifier", "publier"].includes(action)) throw new Error(`Action inconnue : ${action}`);
	if (action !== "statut") {
		if (!/^\d+\.\d+\.\d+$/.test(version)) throw new Error("VERSION : il faut la forme 1.2.3");
		if (!TRACKS.includes(from) || !TRACKS.includes(to) || TRACKS.indexOf(to) <= TRACKS.indexOf(from)) throw new Error(`Promotion impossible de ${from} vers ${to}`);
		if (action === "publier" && confirm !== `PUBLIER ${version}`) throw new Error(`Rien n'est publié : CONFIRM doit valoir exactement « PUBLIER ${version} »`);
	}
	if (!env.PLAY_SERVICE_ACCOUNT_JSON) throw new Error("Secret PLAY_SERVICE_ACCOUNT_JSON manquant (voir docs/PLAY_STORE.md)");
	const api = await connect(JSON.parse(env.PLAY_SERVICE_ACCOUNT_JSON), options);

	// An edit is a draft on Google's side: nothing is visible before commit.
	const { id } = await api("POST", "", {});
	let committed = false;
	try {
		const { tracks = [] } = await api("GET", `/${id}/tracks`);
		if (action === "statut") return describe(tracks);
		const find = (name) => tracks.find((t) => t.track === name) ?? { track: name, releases: [] };
		const releases = planPromotion(find(from), find(to), version, fraction);
		await api("PUT", `/${id}/tracks/${to}`, { track: to, releases });
		if (action === "verifier") {
			await api("POST", `/${id}:validate`);
			return `Google accepte ${version} sur ${to}. Rien n'a été publié.\n${describe([{ track: to, releases }])}`;
		}
		await api("POST", `/${id}:commit`);
		committed = true;
		return `${version} envoyée sur ${to}, en attente de l'examen de Google.\n${describe([{ track: to, releases }])}`;
	} finally {
		if (!committed) await api("DELETE", `/${id}`).catch(() => {});  // an abandoned draft expires by itself
	}
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
	try {
		const text = await main(process.env);
		console.log(text);
		if (process.env.GITHUB_STEP_SUMMARY) appendFileSync(process.env.GITHUB_STEP_SUMMARY, `\`\`\`\n${text}\n\`\`\`\n`);
	} catch (error) {
		console.error(`::error::${error.message.replace(/\n/g, "%0A")}`);
		process.exitCode = 1;
	}
}
