/**
 * statusline-pi — custom footer extension
 *
 * Line 1, this session:
 *   dir  branch ↑unpushed [changed] │ context │ $session · today $all │ 🔧 tools │ ⏱ idle
 * Line 2, the model:
 *   model [thinking] · tok/s │ account · login or API │ plan usage
 *
 * context-status.ts provides the context and account-status.ts provides the account and the plan usage.
 *
 * Additions over the original luongnv89/pi-extensions version:
 *   1. Cost tracking  — this session's cost, rebuilt from its history, plus today's cost across all saved sessions
 *   2. Tool call counter — tool results in this session, rebuilt from its history
 *   3. Idle timer — "1m ago" style time-since-last-response ticker
 */

import type { AssistantMessage } from "@earendil-works/pi-ai";
import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";
import { truncateToWidth, visibleWidth } from "@earendil-works/pi-tui";
import { execFileSync } from "node:child_process";
import { open, readdir, stat } from "node:fs/promises";
import { homedir } from "node:os";
import * as path from "node:path";

// ─── Types ────────────────────────────────────────────────────────────────────

interface GitInfo {
	branch?: string;
	changedFiles: number;
	/** Commits that are not on the upstream branch. 0 when there is no upstream. */
	unpushed: number;
}

interface ResponseSpeedAggregate {
	totalOutputTokens: number;
	totalDurationMs: number;
	responseCount: number;
}

interface CurrentResponseSpeed {
	outputTokens: number;
	durationMs: number;
	inProgress: boolean;
}

interface ResponseSpeedInfo {
	tokensPerSecond?: number;
	outputTokens: number;
	durationMs: number;
	responseCount: number;
	inProgress: boolean;
}

// ─── Constants ────────────────────────────────────────────────────────────────

const GIT_REFRESH_MS = 5_000;
const SPEED_RENDER_THROTTLE_MS = 250;
/** Status keys of context-status.ts and account-status.ts. */
const CONTEXT_STATUS = "context-status";
const ACCOUNT_STATUS = "account-status";
const TODAY_REFRESH_MS = 60_000;
const IDLE_TICK_MS = 10_000; // redraw every 10s when idle

// ─── Extension ────────────────────────────────────────────────────────────────

export default function statuslinePiExtension(pi: ExtensionAPI) {
	let enabled = true;

	// Git state
	let gitInfo: GitInfo = { changedFiles: 0, unpushed: 0 };
	let lastGitRefresh = 0;

	// Response speed tracking
	let completedResponseSpeed = createEmptyAggregate();
	let responseStartMs: number | undefined;
	let liveOutputTokenEstimate = 0;
	let lastSpeedRender = 0;
	let responseSpeed: ResponseSpeedInfo | undefined;

	// === Feature 1: cost tracking ===
	let sessionCost = 0; // cumulative USD
	const todaySpend = createTodaySpend();
	let todayCost: number | undefined;
	let todayTimer: ReturnType<typeof setInterval> | undefined;

	// === Feature 2: tool call counter ===
	let toolCallCount = 0;

	// === Feature 3: idle timer ===
	let lastResponseEndMs: number | undefined;
	let idleTimer: ReturnType<typeof setInterval> | undefined;

	// Render plumbing
	let requestRenderFn: (() => void) | undefined;
	let gitRefreshTimer: ReturnType<typeof setInterval> | undefined;

	// ── Lifecycle ──────────────────────────────────────────────────────────────

	pi.on("session_start", async (_event, ctx) => {
		if (!ctx.hasUI) return;
		mount(ctx);
	});

	pi.on("session_shutdown", async () => {
		cleanup();
	});

	// ── Speed + cost tracking ──────────────────────────────────────────────────

	pi.on("message_start", async (event) => {
		if (event.message.role !== "assistant") return;
		responseStartMs = Date.now();
		liveOutputTokenEstimate = 0;
		responseSpeed = getAverageResponseSpeed(completedResponseSpeed, {
			outputTokens: 0,
			durationMs: 0,
			inProgress: true,
		});
		requestRender();
	});

	pi.on("message_update", async (event) => {
		if (event.message.role !== "assistant" || responseStartMs === undefined) return;
		const streamEvent = event.assistantMessageEvent;
		if (
			streamEvent.type === "text_delta" ||
			streamEvent.type === "thinking_delta" ||
			streamEvent.type === "toolcall_delta"
		) {
			liveOutputTokenEstimate += estimateTokens(streamEvent.delta);
		}
		responseSpeed = getAverageResponseSpeed(completedResponseSpeed, {
			outputTokens: Math.round(liveOutputTokenEstimate),
			durationMs: Date.now() - responseStartMs,
			inProgress: true,
		});
		throttledSpeedRender();
	});

	pi.on("message_end", async (event) => {
		if (event.message.role !== "assistant") {
			requestRender();
			return;
		}

		const durationMs = responseStartMs === undefined ? 0 : Date.now() - responseStartMs;
		const outputTokens =
			event.message.usage?.output ||
			estimateAssistantOutputTokens(event.message) ||
			Math.round(liveOutputTokenEstimate);

		if (responseStartMs !== undefined) {
			completedResponseSpeed = addCompletedSpeed(completedResponseSpeed, outputTokens, durationMs);
		}
		responseSpeed = getAverageResponseSpeed(completedResponseSpeed);
		responseStartMs = undefined;
		liveOutputTokenEstimate = 0;

		// === Feature 1: accumulate cost from this message ===
		const msgCost = (event.message as AssistantMessage).usage?.cost?.total ?? 0;
		sessionCost += msgCost;

		requestRender();
	});

	// === Feature 2: count tool executions ===
	pi.on("tool_execution_start", async () => {
		toolCallCount++;
		requestRender();
	});

	// === Feature 3: mark last-response time at turn_end ===
	pi.on("turn_end", async () => {
		lastResponseEndMs = Date.now();
		requestRender();
	});

	pi.on("tool_result", async (_event, ctx) => {
		refreshGit(ctx.cwd, true);
		requestRender();
	});

	pi.on("model_select", async () => {
		resetResponseSpeed();
		requestRender();
	});

	pi.on("thinking_level_select", async () => {
		resetResponseSpeed();
		requestRender();
	});

	// ── Commands ───────────────────────────────────────────────────────────────

	pi.registerCommand("statusline-pi", {
		description: "Toggle the statusline footer",
		handler: async (_args, ctx) => {
			if (!ctx.hasUI) return;
			enabled = !enabled;
			if (enabled) {
				mount(ctx);
				ctx.ui.notify("statusline-pi enabled", "info");
			} else {
				unmount(ctx);
				ctx.ui.notify("statusline-pi disabled", "info");
			}
		},
	});

	pi.registerCommand("statusline-refresh", {
		description: "Force-refresh statusline git data",
		handler: async (_args, ctx) => {
			refreshGit(ctx.cwd, true);
			requestRender();
			ctx.ui.notify("statusline refreshed", "info");
		},
	});

	// ── Mount / unmount ────────────────────────────────────────────────────────

	function mount(ctx: ExtensionContext): void {
		if (!enabled || !ctx.hasUI) return;

		refreshGit(ctx.cwd, true);

		// A reload or a resume starts this extension again, so count from the session's history.
		sessionCost = 0;
		toolCallCount = 0;
		for (const entry of ctx.sessionManager.getEntries()) {
			if (entry.type !== "message") continue;
			if (entry.message.role === "assistant") sessionCost += entry.message.usage?.cost?.total ?? 0;
			else if (entry.message.role === "toolResult") toolCallCount++;
		}

		ctx.ui.setFooter((tui, theme, footerData) => {
			const unsubBranch = footerData.onBranchChange(() => {
				refreshGit(ctx.cwd, true);
				tui.requestRender();
			});

			requestRenderFn = () => tui.requestRender();

			return {
				dispose() {
					unsubBranch();
					requestRenderFn = undefined;
				},
				invalidate() {
					tui.requestRender();
				},
				render(width: number): string[] {
					const dir = path.basename(ctx.cwd) || ctx.cwd;
					const branch = gitInfo.branch ?? footerData.getGitBranch?.() ?? "no-git";

					const statuses = new Map(footerData.getExtensionStatuses?.() ?? []);
					const context = statuses.get(CONTEXT_STATUS);
					const account = statuses.get(ACCOUNT_STATUS);
					statuses.delete(CONTEXT_STATUS);
					statuses.delete(ACCOUNT_STATUS);

					const sep = theme.fg("borderMuted", " │ ");
					const join = (segments: (string | null | undefined)[]) => segments.filter(Boolean).join(sep);

					const session = join([
						`${theme.fg("mdLink", dir)}  ${formatGitSection(theme, branch, gitInfo)}`,
						context,
						formatCostSection(theme, sessionCost, todayCost),
						formatToolCount(theme, toolCallCount),
						formatIdleSection(theme, lastResponseEndMs),
					]);

					const speed = `${theme.fg("dim", " · ")}${formatSpeedSection(theme, responseSpeed)}`;
					let model = join([formatModelName(ctx, pi, theme, true) + speed, account]);
					// Drop the provider first when space is tight, so the plan usage stays visible.
					if (visibleWidth(model) > width) model = join([formatModelName(ctx, pi, theme, false) + speed, account]);

					// Statuses of other extensions get a line each.
					return [session, model, ...statuses.values()].map((line) => truncateToWidth(line, width));
				},
			};
		});

		// Git polling
		if (gitRefreshTimer) clearInterval(gitRefreshTimer);
		gitRefreshTimer = setInterval(() => {
			refreshGit(ctx.cwd);
			requestRender();
		}, GIT_REFRESH_MS);

		// Today's cost across all sessions
		const refreshToday = async () => {
			try {
				todayCost = await todaySpend();
				requestRender();
			} catch {
				// Keep the last value. The next tick tries again.
			}
		};
		if (todayTimer) clearInterval(todayTimer);
		todayTimer = setInterval(() => void refreshToday(), TODAY_REFRESH_MS);
		void refreshToday();

		// === Feature 3: idle timer ===
		if (idleTimer) clearInterval(idleTimer);
		idleTimer = setInterval(() => {
			if (lastResponseEndMs !== undefined) requestRender();
		}, IDLE_TICK_MS);
	}

	function unmount(ctx: ExtensionContext): void {
		cleanup();
		ctx.ui.setFooter(undefined);
	}

	function cleanup(): void {
		if (gitRefreshTimer) clearInterval(gitRefreshTimer);
		if (idleTimer) clearInterval(idleTimer);
		if (todayTimer) clearInterval(todayTimer);
		todayTimer = undefined;
		gitRefreshTimer = undefined;
		idleTimer = undefined;
		requestRenderFn = undefined;
	}

	// ── Helpers ────────────────────────────────────────────────────────────────

	function requestRender(): void {
		requestRenderFn?.();
	}

	function throttledSpeedRender(): void {
		const now = Date.now();
		if (now - lastSpeedRender < SPEED_RENDER_THROTTLE_MS) return;
		lastSpeedRender = now;
		requestRender();
	}

	function resetResponseSpeed(): void {
		responseSpeed = undefined;
		completedResponseSpeed = createEmptyAggregate();
		responseStartMs = undefined;
		liveOutputTokenEstimate = 0;
		lastSpeedRender = 0;
	}

	function refreshGit(cwd: string, force = false): void {
		const now = Date.now();
		if (!force && now - lastGitRefresh < GIT_REFRESH_MS) return;
		lastGitRefresh = now;

		const branch = runGit(cwd, ["branch", "--show-current"]) || runGit(cwd, ["rev-parse", "--abbrev-ref", "HEAD"]);
		const porcelain = runGit(cwd, ["status", "--porcelain"]);
		const changedFiles = porcelain ? porcelain.split("\n").filter((l) => l.trim()).length : 0;

		const unpushed = Number(runGit(cwd, ["rev-list", "--count", "@{upstream}..HEAD"])) || 0;

		gitInfo = { branch: branch || undefined, changedFiles, unpushed };
	}
}

// ─── Segment formatters ───────────────────────────────────────────────────────

function formatGitSection(theme: ExtensionContext["ui"]["theme"], branch: string, { changedFiles, unpushed }: GitInfo): string {
	const branchText = theme.fg("mdLink", branch) + (unpushed > 0 ? theme.fg("warning", ` ↑${unpushed}`) : "");
	const changesColor = changedFiles > 0 ? "warning" : "dim";
	return `${branchText} ${theme.fg(changesColor, `[${changedFiles}]`)}`;
}

function formatSpeedSection(theme: ExtensionContext["ui"]["theme"], speed: ResponseSpeedInfo | undefined): string {
	if (!speed) return theme.fg("dim", "-- tok/s");
	const speedText = speed.tokensPerSecond === undefined ? "--" : formatTokPerSec(speed.tokensPerSecond);
	const suffix = speed.inProgress ? "…" : "";
	return theme.fg(getSpeedColor(speed), `${speedText} tok/s${suffix}`);
}

// === Feature 1: cost segment ===
function formatCostSection(theme: ExtensionContext["ui"]["theme"], cost: number, today: number | undefined): string {
	const color = cost < 5 ? "success" : cost < 20 ? "warning" : "error";
	const session = theme.fg(cost === 0 ? "dim" : color, `$${cost.toFixed(2)}`);
	return today === undefined ? session : `${session}${theme.fg("dim", ` · today $${today.toFixed(2)}`)}`;
}

// === Feature 2: tool counter segment ===
function formatToolCount(theme: ExtensionContext["ui"]["theme"], count: number): string {
	return theme.fg("dim", `🔧 ${count}`);
}

// === Feature 3: idle time segment ===
function formatIdleSection(theme: ExtensionContext["ui"]["theme"], lastMs: number | undefined): string | null {
	if (lastMs === undefined) return null;
	const elapsed = Date.now() - lastMs;
	const text = formatElapsed(elapsed);
	const color = elapsed < 60_000 ? "success" : elapsed < 300_000 ? "dim" : "muted";
	return theme.fg(color, `⏱ ${text}`);
}

function formatModelName(
	ctx: ExtensionContext,
	pi: ExtensionAPI,
	theme: ExtensionContext["ui"]["theme"],
	withProvider: boolean,
): string {
	const provider = withProvider ? ctx.model?.provider : undefined;
	const model = ctx.model?.id ? ctx.model.id.replace(/^models\//, "") : "no-model";
	const supportsReasoning = ctx.model?.reasoning ?? false;
	const thinking = pi.getThinkingLevel?.() ?? "off";
	const thinkingDisplay = thinking !== "off" ? thinking : supportsReasoning ? "T" : "–";
	const modelPart = provider ? `${provider}/${model}` : model;
	return theme.fg("mdLink", `${modelPart} [${thinkingDisplay}]`);
}

// ─── Response speed ───────────────────────────────────────────────────────────

function createEmptyAggregate(): ResponseSpeedAggregate {
	return { totalOutputTokens: 0, totalDurationMs: 0, responseCount: 0 };
}

function addCompletedSpeed(
	agg: ResponseSpeedAggregate,
	outputTokens: number,
	durationMs: number,
): ResponseSpeedAggregate {
	if (outputTokens <= 0 || durationMs <= 0) return agg;
	return {
		totalOutputTokens: agg.totalOutputTokens + outputTokens,
		totalDurationMs: agg.totalDurationMs + durationMs,
		responseCount: agg.responseCount + 1,
	};
}

function getAverageResponseSpeed(
	completed: ResponseSpeedAggregate,
	current?: CurrentResponseSpeed,
): ResponseSpeedInfo | undefined {
	const hasCurrentData = current !== undefined && current.outputTokens > 0 && current.durationMs > 0;
	const outputTokens = completed.totalOutputTokens + (hasCurrentData ? current.outputTokens : 0);
	const durationMs = completed.totalDurationMs + (hasCurrentData ? current.durationMs : 0);
	const inProgress = current?.inProgress ?? false;
	const tokensPerSecond = calcTokPerSec(outputTokens, durationMs);
	if (tokensPerSecond === undefined && !inProgress) return undefined;
	return {
		tokensPerSecond,
		outputTokens,
		durationMs,
		responseCount: completed.responseCount + (hasCurrentData ? 1 : 0),
		inProgress,
	};
}

function calcTokPerSec(tokens: number, durationMs: number): number | undefined {
	if (tokens <= 0 || durationMs <= 0) return undefined;
	return tokens / (durationMs / 1000);
}

function formatTokPerSec(n: number): string {
	return n < 100 ? n.toFixed(1) : Math.round(n).toString();
}

function getSpeedColor(speed: ResponseSpeedInfo): "success" | "warning" | "error" | "dim" {
	const t = speed.tokensPerSecond;
	if (t === undefined || t <= 0) return "dim";
	if (t >= 20) return "success";
	if (t >= 5) return "warning";
	return "error";
}

// ─── Token estimation ─────────────────────────────────────────────────────────

function estimateTokens(text: string): number {
	return Math.max(1, text.length / 4);
}

function estimateAssistantOutputTokens(
	message: { content: Array<{ type: string; text?: string; thinking?: string; arguments?: unknown }> },
): number {
	let chars = 0;
	for (const b of message.content) {
		if (b.type === "text") chars += b.text?.length ?? 0;
		else if (b.type === "thinking") chars += b.thinking?.length ?? 0;
		else if (b.type === "toolCall") chars += JSON.stringify(b.arguments ?? {}).length;
	}
	return Math.ceil(chars / 4);
}

// ─── Idle time formatting ─────────────────────────────────────────────────────

function formatElapsed(ms: number): string {
	const s = Math.floor(ms / 1000);
	if (s < 60) return `${s}s ago`;
	const m = Math.floor(s / 60);
	if (m < 60) return `${m}m ago`;
	const h = Math.floor(m / 60);
	return `${h}h ago`;
}

// ─── Git ──────────────────────────────────────────────────────────────────────

function runGit(cwd: string, args: string[]): string {
	try {
		return execFileSync("git", args, {
			cwd,
			encoding: "utf8",
			stdio: ["ignore", "pipe", "ignore"],
			timeout: 2_000,
		}).trim();
	} catch {
		return "";
	}
}

// ─── Today's cost ─────────────────────────────────────────────────────────────

/**
 * Returns a function that adds up today's cost, in local time, across every saved session.
 * Session files only grow, so each call reads only the bytes that are new since the last one.
 */
function createTodaySpend(): () => Promise<number> {
	const root = path.join(process.env.PI_CODING_AGENT_DIR ?? path.join(homedir(), ".pi", "agent"), "sessions");
	let day = 0;
	let total = 0;
	let offsets = new Map<string, number>();
	let seen = new Set<string>(); // A forked session copies entries, so count each one once.
	let running: Promise<number> | undefined;

	async function scan(): Promise<number> {
		const midnight = new Date().setHours(0, 0, 0, 0);
		if (midnight !== day) {
			day = midnight;
			total = 0;
			offsets = new Map();
			seen = new Set();
		}
		for (const name of await readdir(root, { recursive: true })) {
			if (!name.endsWith(".jsonl")) continue;
			const file = path.join(root, name);
			const info = await stat(file).catch(() => undefined);
			const offset = offsets.get(file) ?? 0;
			if (!info || info.mtimeMs < midnight || info.size <= offset) continue;
			const handle = await open(file, "r");
			try {
				const buffer = Buffer.alloc(info.size - offset);
				const { bytesRead } = await handle.read(buffer, 0, buffer.length, offset);
				const end = buffer.subarray(0, bytesRead).lastIndexOf(10) + 1; // Leave a half-written line for next time.
				offsets.set(file, offset + end);
				for (const line of buffer.toString("utf8", 0, end).split("\n")) {
					if (!line.includes('"role":"assistant"')) continue;
					let entry: { id?: string; timestamp?: string; message?: { role?: string; usage?: AssistantMessage["usage"] } };
					try {
						entry = JSON.parse(line);
					} catch {
						continue;
					}
					if (entry.message?.role !== "assistant" || Date.parse(entry.timestamp ?? "") < midnight) continue;
					const key = `${entry.id} ${entry.timestamp}`;
					if (seen.has(key)) continue;
					seen.add(key);
					total += entry.message.usage?.cost?.total ?? 0;
				}
			} finally {
				await handle.close();
			}
		}
		return total;
	}

	return () => (running ??= scan().finally(() => (running = undefined)));
}
