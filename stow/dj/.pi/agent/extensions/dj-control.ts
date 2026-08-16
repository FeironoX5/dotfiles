/** DJ role, settings, and food-inbox controls for the dedicated Pi profile. */

import { spawnSync } from "node:child_process";
import {
	existsSync,
	mkdirSync,
	readFileSync,
	readdirSync,
	renameSync,
	statSync,
	writeFileSync,
} from "node:fs";
import { homedir } from "node:os";
import { extname, join } from "node:path";

import type { ExtensionAPI, ExtensionCommandContext } from "@earendil-works/pi-coding-agent";

const HOME = homedir();
const CONFIG_DIR = join(process.env.XDG_CONFIG_HOME || join(HOME, ".config"), "dj");
const SETTINGS_FILE = join(CONFIG_DIR, "settings.json");
const FOOD_DIR = join(HOME, ".local", "share", "dj", "food-inbox", "pending");
const SYSTEMD_DIR = join(HOME, ".config", "systemd", "user");

const ROLES = ["auto", "planner", "tracker", "reflector", "fitness", "explorer"] as const;
const ROUTINES = ["morning", "evening", "flashback"] as const;
type RoleName = (typeof ROLES)[number];
type RoutineName = (typeof ROUTINES)[number];
type SupportedImageMime = "image/jpeg" | "image/png" | "image/webp";

interface AutomationSettings {
	enabled: boolean;
	time: string;
	day?: string;
}

interface DjSettings {
	role: RoleName;
	automation: Record<RoutineName, AutomationSettings>;
	letterboxd: { enabled: boolean; username: string };
	[key: string]: unknown;
}

const GREETINGS: Record<RoleName, string> = {
	auto: "Use DJ's automatic role selection. Greet me briefly and offer the most relevant things you can help with across planning, tracking, reflection, fitness, and exploration.",
	planner: "You are now using the Planner lens. Greet me briefly and offer morning planning, overdue-task triage, realistic timeblocking, and one clear next action.",
	tracker: "You are now using the Tracker lens. Greet me briefly and offer actual-time logging, timeline reconstruction, and plan-versus-log comparison.",
	reflector: "You are now using the Reflector lens. Greet me briefly and offer day reflection, problem-situation review, and a small behavioral experiment.",
	fitness: "You are now using the Fitness lens. Greet me briefly and offer food-photo estimation, recipe refinement, training, and recovery tracking.",
	explorer: "You are now using the Explorer lens. Greet me briefly and offer saved-link capture, local video transcription, digests, and Bookmark Flashback.",
};

function isRecord(value: unknown): value is Record<string, unknown> {
	return typeof value === "object" && value !== null && !Array.isArray(value);
}

function isRole(value: unknown): value is RoleName {
	return typeof value === "string" && ROLES.includes(value as RoleName);
}

function isTime(value: unknown): value is string {
	return typeof value === "string" && /^(?:[01]\d|2[0-3]):[0-5]\d$/.test(value);
}

function isSupportedImageMime(value: unknown): value is SupportedImageMime {
	return value === "image/jpeg" || value === "image/png" || value === "image/webp";
}

function readSettings(): DjSettings {
	const value: unknown = JSON.parse(readFileSync(SETTINGS_FILE, "utf8"));
	if (!isRecord(value) || !isRole(value.role) || !isRecord(value.automation)) {
		throw new Error("settings.json has an invalid DJ settings shape");
	}
	const automation = {} as Record<RoutineName, AutomationSettings>;
	for (const routine of ROUTINES) {
		const entry = value.automation[routine];
		if (!isRecord(entry) || typeof entry.enabled !== "boolean" || !isTime(entry.time)) {
			throw new Error(`settings.json has an invalid ${routine} automation entry`);
		}
		automation[routine] = {
			enabled: entry.enabled,
			time: entry.time,
			...(typeof entry.day === "string" ? { day: entry.day } : {}),
		};
	}
	const letterboxd = value.letterboxd;
	if (!isRecord(letterboxd) || typeof letterboxd.enabled !== "boolean" || typeof letterboxd.username !== "string") {
		throw new Error("settings.json has an invalid Letterboxd entry");
	}
	return {
		...value,
		role: value.role,
		automation,
		letterboxd: { enabled: letterboxd.enabled, username: letterboxd.username },
	};
}

function writeSettings(settings: DjSettings): void {
	const temporary = `${SETTINGS_FILE}.tmp`;
	writeFileSync(temporary, `${JSON.stringify(settings, null, 2)}\n`, { encoding: "utf8", mode: 0o600 });
	renameSync(temporary, SETTINGS_FILE);
}

function systemctl(...args: string[]): void {
	const result = spawnSync("systemctl", ["--user", ...args], { encoding: "utf8" });
	if (result.status !== 0) {
		throw new Error((result.stderr || result.stdout || `systemctl ${args.join(" ")} failed`).trim());
	}
}

function applyRoutine(routine: RoutineName, settings: AutomationSettings): void {
	const dropInDir = join(SYSTEMD_DIR, `dj-${routine}.timer.d`);
	mkdirSync(dropInDir, { recursive: true, mode: 0o700 });
	const day = routine === "flashback" ? `${settings.day || "Sun"} ` : "";
	writeFileSync(
		join(dropInDir, "schedule.conf"),
		`[Timer]\nOnCalendar=\nOnCalendar=${day}*-*-* ${settings.time}:00\n`,
		{ encoding: "utf8", mode: 0o600 },
	);
	systemctl("daemon-reload");
	systemctl(settings.enabled ? "enable" : "disable", settings.enabled ? "--now" : "--now", `dj-${routine}.timer`);
}

function rolePrompt(role: RoleName): string | undefined {
	if (role === "auto") return undefined;
	const path = join(CONFIG_DIR, "roles", role, "SKILL.md");
	return readFileSync(path, "utf8");
}

function latestFoodPhoto(): string | undefined {
	if (!existsSync(FOOD_DIR)) return undefined;
	return readdirSync(FOOD_DIR)
		.filter((name) => [".jpg", ".jpeg", ".png", ".webp"].includes(extname(name).toLowerCase()))
		.map((name) => join(FOOD_DIR, name))
		.sort((left, right) => statSync(right).mtimeMs - statSync(left).mtimeMs)[0];
}

function mediaType(path: string): SupportedImageMime {
	const bytes = readFileSync(path).subarray(0, 12).toString("hex");
	if (bytes.startsWith("ffd8ff")) return "image/jpeg";
	if (bytes.startsWith("89504e470d0a1a0a")) return "image/png";
	if (bytes.startsWith("52494646") && bytes.slice(16, 24) === "57454250") return "image/webp";
	throw new Error(`Unsupported food image format: ${path}`);
}

function imageContent(path: string): { type: "image"; data: string; mimeType: SupportedImageMime } {
	return {
		type: "image",
		data: readFileSync(path).toString("base64"),
		mimeType: mediaType(path),
	};
}

async function switchRole(pi: ExtensionAPI, ctx: ExtensionCommandContext, requested?: string): Promise<void> {
	const settings = readSettings();
	const direct = requested && isRole(requested.trim()) ? requested.trim() as RoleName : undefined;
	const choice = direct || await ctx.ui.select("DJ role", [...ROLES]);
	if (!choice || !isRole(choice)) return;
	settings.role = choice;
	writeSettings(settings);
	ctx.ui.setStatus("dj-role", `DJ · ${choice}`);
	await ctx.waitForIdle();
	pi.sendUserMessage(GREETINGS[choice]);
}

async function editRoutine(ctx: ExtensionCommandContext, routine: RoutineName): Promise<void> {
	const settings = readSettings();
	const current = settings.automation[routine];
	const action = await ctx.ui.select(`${routine} routine · ${current.time}`, [
		current.enabled ? "Disable" : "Enable",
		"Change time",
	]);
	if (!action) return;
	if (action === "Change time") {
		const value = await ctx.ui.input(`${routine} time (HH:MM)`, current.time);
		if (!isTime(value)) {
			ctx.ui.notify("Use 24-hour HH:MM, for example 08:30", "warning");
			return;
		}
		current.time = value;
	} else {
		current.enabled = !current.enabled;
	}
	writeSettings(settings);
	applyRoutine(routine, current);
	ctx.ui.notify(`${routine} is ${current.enabled ? `enabled at ${current.time}` : "disabled"}`, "info");
}

async function editLetterboxd(ctx: ExtensionCommandContext): Promise<void> {
	const settings = readSettings();
	const username = await ctx.ui.input("Letterboxd username (blank disables)", settings.letterboxd.username);
	if (username === undefined) return;
	settings.letterboxd.username = username.trim();
	settings.letterboxd.enabled = settings.letterboxd.username.length > 0;
	writeSettings(settings);
	ctx.ui.notify(settings.letterboxd.enabled ? "Letterboxd watcher configured" : "Letterboxd watcher disabled", "info");
}

function showStatus(ctx: ExtensionCommandContext): void {
	const settings = readSettings();
	const foodToken = existsSync(join(HOME, ".config", "secrets", "dj_telegram_bot_token"));
	const foodUser = existsSync(join(HOME, ".config", "secrets", "dj_telegram_user_id"));
	const timers = ROUTINES.map((name) => `${name}: ${settings.automation[name].enabled ? settings.automation[name].time : "off"}`).join(" · ");
	ctx.ui.notify(`role: ${settings.role}\n${timers}\nTelegram food: ${foodToken && foodUser ? "ready" : "needs token + user ID"}\nLetterboxd: ${settings.letterboxd.enabled ? settings.letterboxd.username : "off"}`, "info");
}

async function settingsMenu(ctx: ExtensionCommandContext): Promise<void> {
	const choice = await ctx.ui.select("DJ settings", [
		"Morning routine",
		"Evening routine",
		"Bookmark Flashback",
		"Letterboxd",
		"Integration status",
	]);
	if (choice === "Morning routine") await editRoutine(ctx, "morning");
	if (choice === "Evening routine") await editRoutine(ctx, "evening");
	if (choice === "Bookmark Flashback") await editRoutine(ctx, "flashback");
	if (choice === "Letterboxd") await editLetterboxd(ctx);
	if (choice === "Integration status") showStatus(ctx);
}

export default function djControl(pi: ExtensionAPI): void {
	pi.registerCommand("dj", {
		description: "Open DJ controls",
		handler: async (_args, ctx) => {
			const choice = await ctx.ui.select("DJ", ["Switch role", "Settings", "Analyze latest food photo", "Status"]);
			if (choice === "Switch role") await switchRole(pi, ctx);
			if (choice === "Settings") await settingsMenu(ctx);
			if (choice === "Analyze latest food photo") {
				const photo = latestFoodPhoto();
				if (!photo) {
					ctx.ui.notify("No pending Telegram food photo", "warning");
					return;
				}
				await ctx.waitForIdle();
				pi.sendUserMessage([
					{ type: "text", text: `Estimate the food in this explicitly selected photo conservatively. Give a calorie range and assumptions, ask me to correct them, and write to Zotero myself/physical only after I confirm. Pending file: ${photo}` },
					imageContent(photo),
				]);
			}
			if (choice === "Status") showStatus(ctx);
		},
	});

	pi.registerCommand("dj-role", {
		description: "Switch DJ role and receive a role greeting",
		handler: async (args, ctx) => switchRole(pi, ctx, args),
	});

	pi.registerCommand("dj-settings", {
		description: "Manage DJ schedules and integrations",
		handler: async (_args, ctx) => settingsMenu(ctx),
	});

	pi.registerCommand("dj-food", {
		description: "Analyze the latest queued Telegram food photo",
		handler: async (_args, ctx) => {
			const photo = latestFoodPhoto();
			if (!photo) {
				ctx.ui.notify("No pending Telegram food photo", "warning");
				return;
			}
			await ctx.waitForIdle();
			pi.sendUserMessage([
				{ type: "text", text: `I explicitly want calorie estimation for this latest Telegram food photo. Estimate conservatively, state assumptions, and wait for my correction before saving it under Zotero myself/physical. Pending file: ${photo}` },
				imageContent(photo),
			]);
		},
	});

	pi.on("context", (event) => {
		for (const message of event.messages) {
			if (message.role !== "user" || typeof message.content === "string") continue;
			for (let index = 0; index < message.content.length; index += 1) {
				const candidate: unknown = message.content[index];
				if (!isRecord(candidate) || candidate.type !== "image") continue;
				if (typeof candidate.data === "string" && isSupportedImageMime(candidate.mimeType)) continue;
				const source = candidate.source;
				if (!isRecord(source) || source.type !== "base64") continue;
				if (typeof source.data !== "string" || !isSupportedImageMime(source.mediaType)) continue;
				message.content[index] = {
					type: "image",
					data: source.data,
					mimeType: source.mediaType,
				};
			}
		}
		return { messages: event.messages };
	});

	pi.on("session_start", (_event, ctx) => {
		try {
			ctx.ui.setStatus("dj-role", `DJ · ${readSettings().role}`);
		} catch (error: unknown) {
			ctx.ui.notify(`DJ settings failed: ${error instanceof Error ? error.message : String(error)}`, "error");
		}
	});

	pi.on("before_agent_start", (event) => {
		const settings = readSettings();
		const prompt = rolePrompt(settings.role);
		if (!prompt) return;
		return { systemPrompt: `${event.systemPrompt}\n\nThe user explicitly selected this DJ role for the current turn:\n\n${prompt}` };
	});
}
