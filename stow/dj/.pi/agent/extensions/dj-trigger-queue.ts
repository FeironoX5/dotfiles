/**
 * Durable DJ trigger queue.
 * Adapted from earendil-works/pi's MIT-licensed file-trigger example.
 */

import {
	existsSync,
	mkdirSync,
	readFileSync,
	readdirSync,
	renameSync,
	watch,
	type FSWatcher,
} from "node:fs";
import { homedir } from "node:os";
import { basename, join } from "node:path";

import type { ExtensionAPI, ExtensionContext } from "@earendil-works/pi-coding-agent";

const STATE_DIR = join(process.env.XDG_STATE_HOME || join(homedir(), ".local", "state"), "dj");
const PENDING_DIR = join(STATE_DIR, "pending");
const DISPATCHED_DIR = join(STATE_DIR, "dispatched");

function pendingFiles(): string[] {
	mkdirSync(PENDING_DIR, { recursive: true, mode: 0o700 });
	return readdirSync(PENDING_DIR)
		.filter((name) => name.endsWith(".md"))
		.sort()
		.map((name) => join(PENDING_DIR, name));
}

export default function djTriggerQueue(pi: ExtensionAPI) {
	let watcher: FSWatcher | undefined;
	let turnInFlight = false;
	let debounce: ReturnType<typeof setTimeout> | undefined;

	function updateStatus(ctx: ExtensionContext): void {
		if (!ctx.hasUI) return;
		const count = pendingFiles().length;
		ctx.ui.setStatus("dj-triggers", count ? `DJ · ${count} queued` : undefined);
	}

	function dispatchNext(ctx: ExtensionContext): void {
		if (turnInFlight || !ctx.isIdle()) return;
		const source = pendingFiles()[0];
		if (!source) {
			updateStatus(ctx);
			return;
		}

		try {
			const destination = join(DISPATCHED_DIR, basename(source));
			const prompt = readFileSync(source, "utf8").trim();
			renameSync(source, destination);
			if (!prompt) {
				scheduleDispatch(ctx);
				return;
			}
			turnInFlight = true;
			updateStatus(ctx);
			pi.sendUserMessage(`Scheduled DJ routine:\n\n${prompt}`);
		} catch (error) {
			turnInFlight = false;
			const destination = join(DISPATCHED_DIR, basename(source));
			if (existsSync(destination) && !existsSync(source)) {
				renameSync(destination, source);
			}
			if (ctx.hasUI) ctx.ui.notify(`DJ trigger failed: ${String(error)}`, "error");
		}
	}

	function scheduleDispatch(ctx: ExtensionContext): void {
		if (debounce) clearTimeout(debounce);
		debounce = setTimeout(() => dispatchNext(ctx), 75);
		debounce.unref?.();
	}

	pi.registerCommand("dj-triggers", {
		description: "Show and dispatch queued DJ routines",
		handler: async (_args, ctx) => {
			const count = pendingFiles().length;
			if (ctx.hasUI) {
				ctx.ui.notify(count ? `${count} DJ routine(s) queued` : "No DJ routines queued", "info");
			}
			dispatchNext(ctx);
		},
	});

	pi.on("session_start", (_event, ctx) => {
		watcher?.close();
		mkdirSync(PENDING_DIR, { recursive: true, mode: 0o700 });
		mkdirSync(DISPATCHED_DIR, { recursive: true, mode: 0o700 });
		turnInFlight = false;
		watcher = watch(PENDING_DIR, () => scheduleDispatch(ctx));
		updateStatus(ctx);
		scheduleDispatch(ctx);
	});

	pi.on("agent_end", (_event, ctx) => {
		turnInFlight = false;
		scheduleDispatch(ctx);
	});

	pi.on("session_shutdown", () => {
		watcher?.close();
		watcher = undefined;
		if (debounce) clearTimeout(debounce);
	});
}
