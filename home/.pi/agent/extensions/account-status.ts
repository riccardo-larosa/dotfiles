/**
 * Account Status Extension
 *
 * Shows who is signed in to the current model provider, and how, on the footer's second line:
 *   me@example.com · subs: login │ 5h 42% · week 71% · extra $1.06 of $50
 *   me@example.com · API
 *   owner not set (/account-label) · API
 *
 * The percentages are the share of the plan that is used, as the provider reports it. `extra` is paid use beyond
 * the plan this month. The usage addresses are undocumented, so they can change. `(old)` marks numbers from before
 * a failed refresh.
 *
 * A login tells us its account. An API key does not, so its owner is a label that you set with
 * `/account-label <owner>`. Labels live in ~/.pi/agent/account-labels.json, outside the dotfiles
 * repository. Each label belongs to a hash of the key, so a new key never shows the old owner.
 */

import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { createHash } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { homedir } from "node:os";
import { join } from "node:path";

const STATUS_KEY = "account-status";
const LABELS_FILE = join(process.env.PI_CODING_AGENT_DIR ?? join(homedir(), ".pi", "agent"), "account-labels.json");
const ANTHROPIC_PROFILE_URL = "https://api.anthropic.com/api/oauth/profile";
const ANTHROPIC_USAGE_URL = "https://api.anthropic.com/api/oauth/usage";
const CODEX_USAGE_URL = "https://chatgpt.com/backend-api/wham/usage";
const LOOKUP_TIMEOUT_MS = 10_000;
const USAGE_REFRESH_MS = 5 * 60_000;

/** One part of the plan usage. `percent` sets the color. */
interface UsagePart {
	text: string;
	percent: number;
}

const hash = (secret: string) => createHash("sha256").update(secret).digest("hex").slice(0, 16);
const clean = (text: string) => text.replace(/[\u0000-\u001f\u007f-\u009f]/g, "").trim().slice(0, 80);

function readLabels(): Record<string, string> {
	try {
		return JSON.parse(readFileSync(LABELS_FILE, "utf8"));
	} catch (error) {
		if ((error as NodeJS.ErrnoException).code === "ENOENT") return {};
		throw error;
	}
}

/** The email inside a JWT access token, such as the Codex login's. */
function emailFromJwt(token: string): string | undefined {
	try {
		const claims = JSON.parse(Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8"));
		return claims["https://api.openai.com/profile"]?.email ?? claims.email;
	} catch {
		return undefined;
	}
}

async function getJson(url: string, headers: Record<string, string>): Promise<any> {
	const response = await fetch(url, { headers, signal: AbortSignal.timeout(LOOKUP_TIMEOUT_MS) });
	if (!response.ok) throw new Error(`HTTP ${response.status}`);
	return response.json();
}

const share = (name: string, percent: unknown): UsagePart =>
	typeof percent === "number" ? { text: `${name} ${Math.round(percent)}%`, percent } : { text: `${name} –`, percent: 0 };

/** The plan usage of a login. Empty for a provider that we cannot ask. */
async function planUsage(provider: string, token: string): Promise<UsagePart[]> {
	if (provider === "anthropic") {
		const usage = await getJson(ANTHROPIC_USAGE_URL, { Authorization: `Bearer ${token}`, "anthropic-beta": "oauth-2025-04-20" });
		const parts = [share("5h", usage.five_hour?.utilization), share("week", usage.seven_day?.utilization)];
		const extra = usage.extra_usage;
		if (extra?.is_enabled && typeof extra.used_credits === "number") {
			const money = (minor: number) => `$${(minor / 10 ** (extra.decimal_places ?? 2)).toFixed(2).replace(/\.00$/, "")}`;
			const limit = typeof extra.monthly_limit === "number" ? ` of ${money(extra.monthly_limit)}` : "";
			parts.push({ text: `extra ${money(extra.used_credits)}${limit}`, percent: extra.utilization ?? 0 });
		}
		return parts;
	}
	if (provider === "openai-codex") {
		const claims = JSON.parse(Buffer.from(token.split(".")[1] ?? "", "base64url").toString("utf8"));
		const account = claims["https://api.openai.com/auth"]?.chatgpt_account_id;
		const usage = await getJson(CODEX_USAGE_URL, { Authorization: `Bearer ${token}`, "User-Agent": "pi", ...(account ? { "chatgpt-account-id": account } : {}) });
		const parts: UsagePart[] = [];
		for (const window of [usage.rate_limit?.primary_window, usage.rate_limit?.secondary_window]) {
			if (!window) continue;
			const hours = Math.round((window.limit_window_seconds ?? 0) / 3600);
			parts.push(share(hours === 168 ? "week" : `${hours}h`, window.used_percent));
		}
		const credits = usage.spend_control?.individual_limit;
		if (credits) parts.push(share("credits", credits.used_percent));
		return parts;
	}
	return [];
}

async function loginEmail(provider: string, token: string): Promise<string | undefined> {
	if (provider !== "anthropic") return emailFromJwt(token);
	const profile = await getJson(ANTHROPIC_PROFILE_URL, { Authorization: `Bearer ${token}`, "anthropic-beta": "oauth-2025-04-20" });
	return profile.account?.email;
}

export default function (pi: ExtensionAPI) {
	const emails = new Map<string, string>(); // token hash -> email
	const usages = new Map<string, { parts: UsagePart[]; at: number; old: boolean }>(); // token hash -> usage
	let latest = 0;
	let timer: ReturnType<typeof setInterval> | undefined;

	/** Asks for the plan usage at most once per USAGE_REFRESH_MS. A failure keeps the last numbers. */
	async function refreshUsage(provider: string, id: string, token: string): Promise<void> {
		const last = usages.get(id);
		if (last && Date.now() - last.at < USAGE_REFRESH_MS) return;
		usages.set(id, { parts: last?.parts ?? [], at: Date.now(), old: last?.old ?? false });
		try {
			usages.set(id, { parts: await planUsage(provider, token), at: Date.now(), old: false });
		} catch {
			usages.set(id, { parts: last?.parts ?? [{ text: "plan usage unavailable", percent: 0 }], at: Date.now(), old: Boolean(last) });
		}
	}

	async function update(ctx: ExtensionContext): Promise<void> {
		if (!ctx.hasUI) return;
		const run = ++latest;
		const model = ctx.model;
		const show = (owner: string, how: string, usage?: { parts: UsagePart[]; old: boolean }) => {
			if (run !== latest) return; // A newer update has started.
			const { theme } = ctx.ui;
			const dot = theme.fg("dim", " · ");
			const plan = (usage?.parts ?? []).map(({ text, percent }) => theme.fg(percent >= 90 ? "error" : percent >= 70 ? "warning" : "success", text));
			if (usage?.old) plan.push(theme.fg("dim", "(old)"));
			ctx.ui.setStatus(STATUS_KEY, [theme.fg("mdLink", clean(owner)) + dot + theme.fg("dim", how), plan.join(dot)].filter(Boolean).join(theme.fg("borderMuted", " │ ")));
		};
		if (!model) return ctx.ui.setStatus(STATUS_KEY, undefined);

		const login = ctx.modelRegistry.isUsingOAuth(model);
		const how = login ? "subs: login" : "API";
		try {
			const secret = await ctx.modelRegistry.getApiKeyForProvider(model.provider);
			if (!secret) return show("no credentials", how);
			const id = hash(secret);
			let owner: string | undefined = readLabels()[id] ?? emails.get(id);
			if (!owner && login) {
				owner = await loginEmail(model.provider, secret);
				if (owner) emails.set(id, owner);
			}
			const name = owner ?? (login ? "account unknown" : "owner not set (/account-label)");
			show(name, how, usages.get(id));
			if (login) {
				await refreshUsage(model.provider, id, secret);
				show(name, how, usages.get(id));
			}
		} catch {
			show("account lookup failed", how);
		}
	}

	// before_agent_start also picks up a /login that changed the account. Never make a prompt wait for the lookup.
	for (const event of ["session_start", "model_select", "before_agent_start", "agent_end"] as const) {
		pi.on(event, async (_e, ctx) => void update(ctx));
	}

	pi.on("session_start", async (_event, ctx) => {
		clearInterval(timer);
		if (ctx.hasUI) timer = setInterval(() => void update(ctx), USAGE_REFRESH_MS);
	});
	pi.on("session_shutdown", async () => clearInterval(timer));

	pi.registerCommand("account-label", {
		description: "Set the owner shown for the current provider's API key",
		handler: async (args, ctx) => {
			const owner = clean(args);
			const model = ctx.model;
			if (!owner || !model) return ctx.ui.notify("Usage: /account-label <owner>", "warning");
			if (ctx.modelRegistry.isUsingOAuth(model)) {
				return ctx.ui.notify(`${model.provider} uses a login, so its account is looked up`, "warning");
			}
			const secret = await ctx.modelRegistry.getApiKeyForProvider(model.provider);
			if (!secret) return ctx.ui.notify(`No API key for ${model.provider}`, "warning");
			writeFileSync(LABELS_FILE, `${JSON.stringify({ ...readLabels(), [hash(secret)]: owner }, null, 2)}\n`, { mode: 0o600 });
			await update(ctx);
		},
	});
}
