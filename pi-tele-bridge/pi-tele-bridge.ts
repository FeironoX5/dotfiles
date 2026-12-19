// pi-tele-bridge - control a running Pi session from Telegram via the `tele`
// daemon (sorokin-vladimir/tele), using only the `tele` CLI as transport.
//
// Model: each pi session (process) "listens" on a prefix it claims with the
// TUI command `/tg-listen <prefix>`. From then on, new messages in Saved
// Messages (chat "me") that start with `#tg_<prefix>` are injected into that
// session as prompts, and that session's replies are sent back to Saved
// Messages. `/tg-status` is reserved:
//   - typed in Telegram -> broadcast: every listening pi session sends its
//     status to Saved Messages;
//   - typed in pi (`/tg-status`) -> prints tele connection status in the TUI.
// Use `/tg-unlisten` (no args) to release this session's prefix and stop
// receiving Telegram prompts; `/tg-listen` (no args) reports the current state.
//
// Run errors/aborts are also relayed: when a pi answer finishes with an error
// or is aborted, a notice (with the error text when available) is sent to the
// Telegram chat, not just successfully completed answers.
//
// Loop protection: ids of messages the bridge itself sent are recorded
// (memory + state file) and skipped on later polls, so Pi's replies can never
// be re-injected as prompts.
//
// Requirements:
//   - `tele` daemon running and logged in (`tele daemon install`).
//   - `cli.account_commands: all` in the tele config that holds the account
//     (default ~/.config/tele/config.yml), otherwise `tele send` exits code 7.
//
// Config (optional JSON at ~/.pi/agent/extensions/pi-tele-bridge.json):
//   {
//     "chat": "me",            // chat `tele show`/`tele send` target
//     "defaultPrefix": "",     // prefix auto-claimed on session start ("" = none)
//     "pollSeconds": 3,
//     "plain": false,
//     "format": "markdown",   // "plain" | "markdown" -- how tele sends the text
//     "maxChunk": 4096,
//     "allowedSenders": [],
//     "markRead": false,
//     "telePath": null,
//     "teleConfig": null,
//     "stateFile": null,
//     "notify": true
//   }
//
// TUI commands registered: /tg-listen [prefix], /tg-unlisten, /tg-status
// Tool registered: send_to_telegram(text) - the agent can message you on its own.

import * as fs from "node:fs";
import * as path from "node:path";
import { execFile, spawn } from "node:child_process";
import { promisify } from "node:util";
import type { ExtensionAPI, ExtensionCommandContext, ExtensionContext } from "@earendil-works/pi-coding-agent";

const execFileP = promisify(execFile);

interface TeleMessage {
  id: number;
  out?: boolean;
  text?: string;
  sender?: string;
  reply_to?: number | null;
  [k: string]: unknown;
}

interface BridgeConfig {
  chat: string;
  defaultPrefix: string;
  pollSeconds: number;
  plain: boolean;
  format: "plain" | "markdown" | "rich";
  listStyle: "literal" | "bullet";
  maxChunk: number;
  allowedSenders: string[];
  markRead: boolean;
  telePath: string | null;
  teleConfig: string | null;
  stateFile: string;
  notify: boolean;
}

function agentExtensionsDir(): string {
  // Respect the agent dir pi actually loaded this extension from (profile
  // dirs are selected via PI_CODING_AGENT_DIR; default layout: ~/.pi/agent).
  const envDir = process.env.PI_CODING_AGENT_DIR?.trim();
  if (envDir) return path.join(envDir, "extensions");
  return path.join(require("os").homedir(), ".pi", "agent", "extensions");
}

const EXT_DIR = agentExtensionsDir();
const CONFIG_FILE = path.join(EXT_DIR, "pi-tele-bridge.json");
const STATE_FILE = path.join(EXT_DIR, "pi-tele-bridge-state.json");
const MAX_SENT_IDS = 512;
const STATUS_PREFIX = "tg-status";

const DEFAULTS: BridgeConfig = {
  chat: "me",
  defaultPrefix: "",
  pollSeconds: 3,
  plain: false,
  format: "rich",
  listStyle: "bullet",
  maxChunk: 4096,
  allowedSenders: [],
  markRead: false,
  telePath: null,
  teleConfig: null,
  stateFile: STATE_FILE,
  notify: true,
};

function loadConfig(): BridgeConfig {
  let file: Record<string, unknown> = {};
  try {
    file = JSON.parse(fs.readFileSync(CONFIG_FILE, "utf8"));
  } catch {
    // No config file or invalid JSON - use defaults.
  }
  return { ...DEFAULTS, ...file, stateFile: file.stateFile ?? STATE_FILE, listStyle: file.listStyle ?? DEFAULTS.listStyle };
}

interface BridgeState {
  lastSeenId: number;
  sentIds: number[];
  prefixes: Record<string, string>;
}

function loadState(stateFile: string): BridgeState {
  try {
    const s = JSON.parse(fs.readFileSync(stateFile, "utf8"));
    return {
      lastSeenId: typeof s.lastSeenId === "number" ? s.lastSeenId : 0,
      sentIds: Array.isArray(s.sentIds) ? s.sentIds.filter((n: unknown) => typeof n === "number") : [],
      prefixes: (typeof s.prefixes === "object" && s.prefixes !== null) ? s.prefixes : {},
    };
  } catch {
    return { lastSeenId: 0, sentIds: [], prefixes: {} };
  }
}

function saveState(stateFile: string, st: BridgeState): void {
  try {
    fs.writeFileSync(stateFile, JSON.stringify(st), "utf8");
  } catch {
    // Best-effort persistence.
  }
}

function findTele(preferred: string | null): string {
  if (preferred && fs.existsSync(preferred)) return preferred;
  const candidates = [
    "/usr/bin/tele",
    path.join(require("os").homedir(), ".local", "bin", "tele"),
  ];
  for (const c of candidates) if (fs.existsSync(c)) return c;
  return "tele";
}

/** "#tg_<prefix> <prompt>" -> { prefix: "pi", prompt: "list files" } or null. */
function matchTgPrefix(text: string): { prefix: string; prompt: string } | null {
  const t = text.trim();
  const m = /^#?(tg_([A-Za-z0-9_]+))(?:\s+(.*))?$/.exec(t);
  if (!m) return null;
  return { prefix: m[2], prompt: m[3] ?? "" };
}

function isStatusBroadcast(text: string): boolean {
  return /^\/?tg-status(\s|$)/.test(text.trim());
}

async function teleShow(cfg: BridgeConfig, telePath: string, limit = 200): Promise<TeleMessage[]> {
  const args = ["show", cfg.chat, "--limit", String(limit), "--json"];
  if (cfg.teleConfig) args.push("--config", cfg.teleConfig);
  if (cfg.markRead) args.push("--mark-read");
  const out: string = await new Promise<string>((resolve) => {
    let stdout = "";
    let finished = false;
    const finish = () => {
      if (finished) return;
      finished = true;
      clearTimeout(timer);
      try { child.kill(); } catch {}
      resolve(stdout);
    };
    const timer = setTimeout(finish, 8000).unref();
    const child = spawn(telePath, args, { stdio: ["pipe", "pipe", "pipe"] });
    child.unref();
    child.on("error", finish);
    child.stdout.on("data", (d: Buffer) => { stdout += d.toString("utf8"); });
    child.on("close", finish);
    child.stdin.on("error", () => {});
  });
  const msgs: TeleMessage[] = [];
  for (const line of out.split("\n")) {
    const t = line.trim();
    if (!t) continue;
    try {
      const m = JSON.parse(t);
      if (typeof m.id === "number") msgs.push(m as TeleMessage);
    } catch {
      // Skip non-JSON noise.
    }
  }
  return msgs;
}

// toTeleMarkup converts CommonMark-ish emphasis into `tele`'s markup dialect, which
// `tele send` (without --plain) turns into Telegram message entities
// (core.telegram.org/api/entities): *italic* / _italic_ / __bold__ -> tele tags,
// **bold**, ~~strike~~, `code`, ```pre``` and [text](url) are tele-native.
// Fenced blocks, inline code and existing **bold**/__bold__ spans are masked so
// their contents are never rewritten; tele's own parser is total, so anything
// unbalanced degrades to literal text instead of breaking the send.
function toTeleMarkup(src: string, listStyle: string): string {
  const keep: string[] = [];
  const underscoreBold: string[] = [];
  let s = src.replace(/```[\s\S]*?```/g, (m) => {
    keep.push(m);
    return "\u0001K" + (keep.length - 1) + "\u0001";
  });
  s = s.replace(/`[^`\n]*`/g, (m) => {
    keep.push(m);
    return "\u0001K" + (keep.length - 1) + "\u0001";
  });
  s = s.replace(/\*\*(?=\S)(.+?)(?<=\S)\*\*/g, (m) => {
    keep.push(m);
    return "\u0001K" + (keep.length - 1) + "\u0001";
  });
  s = s.replace(/__(?=\S)(.+?)(?<=\S)__/g, (_m, inner: string) => {
    underscoreBold.push(inner);
    return "\u0001U" + (underscoreBold.length - 1) + "\u0001";
  });
  s = s.replace(/_(?!_)(?=\S)(.+?)(?<=\S)_(?!_)/g, "__$1__");
  s = s.replace(/\*(?=\S)(.+?)(?<=\S)\*/g, "__$1__");
  // cosmetic plain-text list rendering: Telegram's *rendered* lists/headings/blockquotes are a
  // rich-message type tele's entity send cannot emit, so literal `- x` / `1. x` / `> x` lines
  // would stay raw. listStyle "bullet" (default for format:markdown) rewrites `- x` into glyph
  // bullets and `> x` into a bar line so plain clients still show something list-like. Runs on the
  // masked text so fenced/inline code (and any listy text inside) stays literal. "literal" keeps raw markdown.
  if (listStyle === "bullet") {
    s = s.replace(/^([ \t]*)([-*+])[ \t]+(.*)$/gm, (_m, ind: string, _d: string, body: string) => ind + "\u2022" + (body ? " " + body : ""));
    s = s.replace(/^([ \t]*)>([ \t]?)(.*)$/gm, (_m, ind: string, _sp: string, body: string) => ind + "\u2502" + (body ? " " + body : ""));
  }
  s = s.replace(/\u0001K(\d+)\u0001/g, (_m, d: string) => keep[+d]);
  s = s.replace(/\u0001U(\d+)\u0001/g, (_m, d: string) => "**" + underscoreBold[+d] + "**");
  return s;
}

async function teleSendChunk(cfg: BridgeConfig, telePath: string, text: string, ref: string, mode: string): Promise<number | null> {
  const args = ["send", cfg.chat, "--ref", ref, "--json", "--timeout", "15s"];
  if (mode === "rich") args.push("--rich-md");
  else if (mode === "plain" || cfg.format === "plain" || cfg.plain === true) args.push("--plain");
  if (cfg.teleConfig) args.push("--config", cfg.teleConfig);
  // Pass the text on stdin so no shell quoting/escaping problems arise.
  return new Promise((resolve) => {
    let done = false;
    let stdout = "";
    const child = spawn(telePath, args, { stdio: ["pipe", "pipe", "pipe"] });
    child.unref();
    const timer = setTimeout(() => {
      if (!done) {
        done = true;
        try { child.kill(); } catch {}
        resolve(extractMessageId(stdout));
      }
    }, 12000).unref();
    child.on("error", () => {
      if (!done) {
        done = true;
        clearTimeout(timer);
        resolve(null);
      }
    });
    child.stdout.on("data", (d: Buffer) => { stdout += d.toString("utf8"); });
    child.on("close", (code) => {
      if (!done) {
        done = true;
        clearTimeout(timer);
        if (code === 0 || code === 75) resolve(extractMessageId(stdout));
        else resolve(null);
      }
    });
    child.stdin.on("error", () => {});
    child.stdin.write(text);
    child.stdin.end();
  });
}

function extractMessageId(stdout: string): number | null {
  const lines = stdout.trim().split("\n").filter(Boolean);
  for (let i = lines.length - 1; i >= 0; i--) {
    try {
      const j = JSON.parse(lines[i]);
      if (typeof j.message_id === "number") return j.message_id;
      if (typeof j.id === "number") return j.id;
    } catch {
      // Not a JSON line; keep looking.
    }
  }
  return null;
}

function chunkText(text: string, maxChunk: number): string[] {
  if (text.length <= maxChunk) return [text];
  const chunks: string[] = [];
  let rest = text;
  while (rest.length > 0) {
    if (rest.length <= maxChunk) {
      chunks.push(rest);
      break;
    }
    let cut = rest.lastIndexOf("\n", maxChunk);
    if (cut <= 0) cut = rest.lastIndexOf(" ", maxChunk);
    if (cut <= 0) cut = maxChunk;
    chunks.push(rest.slice(0, cut));
    rest = rest.slice(cut).trimStart();
  }
  return chunks;
}

/** Quick tele reachability + account line for /tg-status. */
async function teleConnectionStatus(telePath: string): Promise<string> {
  try {
    const { stdout } = await execFileP(telePath, ["daemon", "status"], { encoding: "utf8", timeout: 8000 });
    const lines = stdout.split("\n").map((l) => l.trim()).filter(Boolean);
    const daemon = lines.find((l) => /^tele\s+/.test(l)) ?? lines[0] ?? "daemon not reachable";
    return "daemon: " + daemon;
  } catch {
    return "daemon: not reachable (tele daemon status failed)";
  }
}

export default function (pi: ExtensionAPI) {
  const cfg = loadConfig();
  const telePath = findTele(cfg.telePath);
  let started = false;
  let sessionName = "";
  let prefix: string | null = null; // prefix this session listens on (null = not listening)
  const st = loadState(cfg.stateFile);
  const diskPrefixes = { ...st.prefixes }; // other sessions' claims loaded from disk
  let watermark = st.lastSeenId;
  const sentIds = new Set<number>(st.sentIds);
  let timer: NodeJS.Timeout | null = null;
  let lastError: string | null = null;
  let lastPoll: string | null = null;
  let emittedErrorNotice = false;
  const injectedIds = new Set<number>();
  const broadcastSeen = new Set<number>();
  let sendQueue: Promise<void> = Promise.resolve();
  let notifySent = false;
  let shuttingDown = false;
  let dirtyState = false;

  // Read the on-disk prefixes map so persisting this session does not clobber
  // claims made by other pi processes running concurrently.
  function readDiskPrefixes(): Record<string, string> {
    try {
      return loadState(cfg.stateFile).prefixes ?? {};
    } catch {
      return {};
    }
  }

  function persistState(): void {
    if (!dirtyState) return;
    const onDisk = readDiskPrefixes();
    onDisk[sessionName] = prefix ?? "";
    saveState(cfg.stateFile, {
      lastSeenId: watermark,
      sentIds: Array.from(sentIds).slice(-MAX_SENT_IDS),
      prefixes: onDisk,
    });
    // mirror back so later in-memory reads see our own key too
    Object.assign(diskPrefixes, onDisk);
    dirtyState = false;
  }

  function setPrefix(newPrefix: string | null): void {
    prefix = newPrefix;
    dirtyState = true;
    persistState();
  }

  function markSent(id: number | null): void {
    if (id === null || sentIds.has(id)) return;
    sentIds.add(id);
    dirtyState = true;
    persistState();
  }

  function listenerLine(): string {
    return prefix ? "listening on: /tg-" + prefix + " in " + cfg.chat : "not listening (use /tg-listen <prefix>)";
  }

  function listenerVis(): string {
    return prefix ? "listening on: #tg_" + prefix + " in " + cfg.chat : "not listening (use #tg_<prefix> in the Telegram chat)";
  }

  /** Short informational badge naming the sending session + listener. One line. */
  function shortDir(): string {
    try {
      const c = process.cwd();
      const h = (typeof process.env.HOME === "string" && process.env.HOME) || "";
      return h && c.startsWith(h) ? "~" + c.slice(h.length) : c;
    } catch { return ""; }
  }
  // Compact one-line source badge: bridge · session · ~dir · /tg-prefix.
  function sessionBadge(ctx: any): string {
    let who = sessionName || "";
    if (!who) {
      try {
        const f = ctx?.sessionManager && typeof ctx.sessionManager.getSessionFile === "function" ? (ctx.sessionManager.getSessionFile() ?? "") : "";
        who = f ? path.basename(f) : "";
      } catch {}
      if (!who) who = "ephemeral";
    }
    const list = prefix ?? "none";
    const cwd = shortDir();
    return "pi-tele-bridge \u00b7 " + who + (cwd ? " \u00b7 " + cwd : "") + " \u00b7 #tg_" + list;
  }

  /** Compose a status message to send to Telegram (broadcast or manual). */
  async function composeStatus(ctx: any): Promise<string> {
    const conn = await teleConnectionStatus(telePath);
    return (
      "pi-tele-bridge status\n" +
      "  session: " + (sessionName || "(unnamed)") + " (cwd " + process.cwd() + ")\n" +
      "  " + sessionBadge(ctx) + "\n" +
      "  " + listenerVis() + "\n" +
      "  chat: " + cfg.chat + "\n" +
      "  " + conn + "\n" +
      "  watermark (last seen id): " + watermark + "\n" +
      "  last poll: " + (lastPoll ?? "never") + "\n" +
      "  last error: " + (lastError ?? "none")
    );
  }

  pi.registerCommand("tg-listen", {
    description: "Claim a Telegram prefix: listen for /tg-<prefix> in Saved Messages",
    handler: async (args, ctx) => {
      const arg = (args ?? "").trim();
      if (!arg) {
        ctx.ui.notify("pi-tele-bridge: " + listenerLine() + " | session: " + (sessionName || "(unnamed)"), "info");
        return;
      }
      const clean = arg.replace(/^\/?tg-/, "").replace(/\s+/g, "");
      if (!/^[a-zA-Z0-9_-]+$/.test(clean)) {
        ctx.ui.notify("pi-tele-bridge: invalid prefix " + JSON.stringify(arg) + " - use letters, digits, _ or -", "warning");
        return;
      }
      setPrefix(clean);
      pi.appendEntry("pi-tele-bridge-listen", { prefix: clean, chat: cfg.chat });
      ctx.ui.notify(
        "pi-tele-bridge: listening for /tg-" + clean + " in " + cfg.chat +
          " (session " + (sessionName || "(unnamed)") + "). Replies go there.",
        "info",
      );
    },
  });

  pi.registerCommand("tg-unlisten", {
    description: "Release this session's Telegram prefix (stop listening for /tg-<prefix>)",
    handler: async (_args, ctx) => {
      if (prefix === null) {
        ctx.ui.notify("pi-tele-bridge: " + listenerLine() + " | session: " + (sessionName || "(unnamed)"), "info");
        return;
      }
      const stopped = prefix;
      setPrefix(null);
      pi.appendEntry("pi-tele-bridge-unlisten", { prefix: stopped, chat: cfg.chat });
      ctx.ui.notify(
        "pi-tele-bridge: stopped listening (was /tg-" + stopped + ") in " + cfg.chat +
          " (session " + (sessionName || "(unnamed)") + ").",
        "info",
      );
    },
  });

  pi.registerCommand("tg-status", {
    description: "Show tele connection + bridge status",
    handler: async (_args, ctx) => {
      const conn = await teleConnectionStatus(telePath);
      ctx.ui.notify(
        "pi-tele-bridge status\n" +
          "  session: " + (sessionName || "(unnamed)") + " (cwd " + process.cwd() + ")\n" +
          "  " + listenerLine() + "\n" +
          "  chat: " + cfg.chat + "\n" +
          "  " + conn + "\n" +
          "  watermark (last seen id): " + watermark + "\n" +
          "  tele: " + telePath,
        "info",
      );
    },
  });

  pi.registerCommand("tg-format", {
    description: "Show the outbound send format (plain text vs Telegram entities)",
    handler: async (_args, ctx) => {
      const entitiesOn = !(cfg.format === "plain" || cfg.plain === true);
      ctx.ui.notify(
        "pi-tele-bridge send format\n" +
          "  format: " + cfg.format + "\n" +
          "  plain: " + cfg.plain + "\n" +
          "  telegram entities: " + (entitiesOn ? "on (tele runs without --plain; markup -> MessageEntity)" : "off (--plain passed, text sent as-is)") + "\n" +
          "  " + listenerLine(),
        "info",
      );
    },
  });

  pi.registerTool({
    name: "send_to_telegram",
    label: "Send to Telegram",
    description:
      "Send a text message to the Telegram chat configured for pi-tele-bridge (" +
      cfg.chat + "). Use this to proactively message the user from the agent.",
    parameters: {
      type: "object",
      properties: { text: { type: "string", description: "Text to send" } },
      required: ["text"],
      additionalProperties: false,
    } as never,
    async execute(_toolCallId: string, params: { text: string }, _signal: AbortSignal | undefined, _onUpdate: unknown, _ctx: unknown) {
      const text = (params?.text ?? "").toString();
      if (!text.trim()) return { content: [{ type: "text", text: "Nothing to send." }], details: {} };
      let sent = false;
      let sentId: number | null = null;
      await enqueueSend(async () => {
        [sent, sentId] = await sendToChat(text, "tool-" + Date.now());
      });
      if (sentId !== null) markSent(sentId);
      return {
        content: [{ type: "text", text: sent ? "Sent to Telegram." : "Failed to send to Telegram." }],
        details: { sent },
      };
    },
  });

  function enqueueSend(fn: () => Promise<void>): Promise<void> {
    sendQueue = sendQueue.then(fn).catch(() => {});
    return sendQueue;
  }

  async function sendToChat(text: string, refBase: string): Promise<[boolean, number | null]> {
    // Send attempts in degradation order by format. Each attempt gets its own
    // ref so tele's ref-dedup can never double-send when a chunk is retried or
    // we fall back. rich (tele --rich-md, layer-227 markdown) first; then the
    // markup-entities dialect (format "markdown"); then plain --plain. A
    // non-zero tele exit (e.g. --rich-md unknown on stock tele, premium
    // block, limit error) drops to the next attempt instead of losing text.
    const modes: string[] =
      cfg.format === "rich" ? ["rich", "markdown", "plain"]
      : cfg.format === "markdown" ? ["markdown", "plain"]
      : ["plain"];
    let fallbackId: number | null = null;
    for (let ti = 0; ti < modes.length; ti++) {
      const mode = modes[ti];
      const prepared = mode === "markdown" ? toTeleMarkup(text, cfg.listStyle || "literal") : text;
      const chunks = chunkText(prepared, cfg.maxChunk);
      let allOk = true;
      let attemptId: number | null = null;
      for (let i = 0; i < chunks.length; i++) {
        const ref = chunks.length > 1 ? `${refBase}-${ti}-${i}` : `${refBase}-${ti}`;
        const id = await teleSendChunk(cfg, telePath, chunks[i], ref, mode);
        if (id === null) { allOk = false; break; }
        attemptId = id;
      }
      if (allOk) return [true, attemptId];
      fallbackId = attemptId;
    }
    return [false, fallbackId];
  }

  async function handleBroadcast(m: TeleMessage, ctx: ExtensionAPI): Promise<void> {
    if (prefix === null) return; // not a listening session - stay quiet
    if (broadcastSeen.has(m.id)) return;
    broadcastSeen.add(m.id);
    // Broadcast /tg-status: every listening session sends its status.
    const status = await composeStatus(ctx);
    enqueueSend(async () => {
      const [ok, id] = await sendToChat(status, "status-" + m.id);
      if (id !== null) markSent(id);
      if (!ok) lastError = "tele send failed for status broadcast " + m.id;
      try { ctx.ui.notify("Telegram /tg-status broadcast answered.", "info"); } catch {}
    });
  }

  async function processMessages(msgs: TeleMessage[], ctx: ExtensionAPI): Promise<number> {
    let maxId = watermark;
    const newMsgs = msgs.filter((m) => m.id > watermark);
    for (const m of newMsgs) {
      if (m.id > maxId) maxId = m.id;
      if (sentIds.has(m.id)) continue; // messages this bridge sent - never re-inject
      if (!m.text) continue;
      const sender = m.sender ?? "";
      if (cfg.allowedSenders.length > 0 && !cfg.allowedSenders.includes(sender)) continue;
      const text = m.text.trim();
      if (isStatusBroadcast(text)) {
        await handleBroadcast(m, ctx);
        continue;
      }
      if (prefix === null) continue; // this session is not listening for prompts
      const hit = matchTgPrefix(text);
      if (!hit || hit.prefix !== prefix) continue; // not this session's prefix
      const prompt = hit.prompt;
      if (!prompt) {
        // "/tg-<prefix>" with no text: usage help (no agent turn).
        enqueueSend(async () => {
          const [ok, id] = await sendToChat(
            "#tg_" + prefix + " <prompt> - routes a prompt to this pi session (" +
              (sessionName || "unnamed") + "). Replies arrive here. /tg-status broadcasts status. /tg-unlisten stops listening.",
            "help-" + m.id,
          );
          if (id !== null) markSent(id);
          if (!ok) lastError = "tele send failed for help message " + m.id;
        });
        continue;
      }
      if (!injectedIds.has(m.id)) {
        injectedIds.add(m.id);
        try {
          ctx.ui.notify("Telegram /tg-" + prefix + " #" + m.id + " -> agent: " + prompt.slice(0, 80), "info");
          if (ctx.isIdle?.()) {
            pi.sendUserMessage(prompt);
          } else {
            // Queue behind whatever the agent is currently doing.
            pi.sendUserMessage(prompt, { deliverAs: "followUp" });
          }
          pi.appendEntry("pi-tele-bridge-in", { chat: cfg.chat, telegramMessageId: m.id, prefix: hit.prefix, prompt });
        } catch (e) {
          lastError = String(e);
        }
      }
    }
    return maxId;
  }

  let firstPoll = true;

  async function pollOnce(ctx: ExtensionAPI): Promise<void> {
    let msgs: TeleMessage[];
    try {
      msgs = await teleShow(cfg, telePath);
      lastError = null;
    } catch (e: any) {
      lastError = "tele show failed: " + (e?.message ?? String(e));
      if (!notifySent) {
        notifySent = true;
        try { ctx.ui.notify("pi-tele-bridge: " + lastError, "warning"); } catch {}
      }
      return;
    }
    lastPoll = new Date().toISOString();
    if (msgs.length === 0) return;
    const newest = msgs[msgs.length - 1].id;
    let nextWatermark = Math.max(watermark, newest);
    if (firstPoll) {
      // First poll of this session: do not flood with pre-existing history;
      // only messages that arrive AFTER this session started are injected.
      // (Also skips messages that arrived while no pi process was listening.)
      firstPoll = false;
      watermark = newest;
      dirtyState = true;
      persistState();
      return;
    }
    const maxId = await processMessages(msgs, ctx);
    nextWatermark = Math.max(watermark, maxId, newest);
    watermark = nextWatermark;
    dirtyState = true;
    persistState();
  }

  pi.on("session_start", async (_event, ctx) => {
    if (started) return;
    started = true;
    sessionName = (ctx.sessionManager && typeof ctx.sessionManager.getSessionName === "function")
      ? (ctx.sessionManager.getSessionName() ?? "")
      : "";

    // Prefix claim on load: config defaultPrefix wins. Old state files can
    // carry stale junk ("1"/"2") under the unnamed-session key; /tg-listen can
    // still switch a prefix live in a session. "pi"/"tg_pi"/"#tg-pi" -> "pi".
    const cleanDefault = (cfg.defaultPrefix || "").replace(/^#?tg[_-]?/, "").trim();
    if (cfg.defaultPrefix && cleanDefault) {
      prefix = cleanDefault;
      dirtyState = true;
    } else {
      const restored = readDiskPrefixes()[sessionName];
      if (typeof restored === "string" && restored) { prefix = restored; dirtyState = true; }
    }
    // Per-process opt-out of auto-claim (leave the canonical "pi" claim to the
    // user's foreground pi when several pi sessions load this bridge). Commands
    // like /tg-listen still work in that session.
    if (process.env.PI_TELE_BRIDGE_NO_LISTEN === "1") { prefix = null; dirtyState = true; }
    // In non-UI (print) mode the bridge stays inert: no timer, no tele
    // calls, nothing that could delay pi startup or exit.
    if (ctx.hasUI) {
      try {
        const entitiesOn = !(cfg.format === "plain" || cfg.plain === true);
        ctx.ui.notify("pi-tele-bridge: " + listenerLine() + " | session " + (sessionName || "(unnamed)") + " | format: " + cfg.format + " plain: " + cfg.plain + " telegram-entities: " + (entitiesOn ? "on" : "off"), "info");
      } catch {}
      // First poll runs detached so a slow/unreachable tele daemon never
      // blocks pi startup; it just schedules the watermark init.
      pollOnce(ctx).catch(() => {});
      timer = setInterval(() => {
        pollOnce(ctx).catch(() => {});
      }, cfg.pollSeconds * 1000).unref();
    } else {
      if (dirtyState) persistState();
    }
  });

  pi.on("message_end", async (event, ctx) => {
    const msg: any = event?.message;
    if (!msg || msg.role !== "assistant") return;
    // Only relay assistant output when this session is listening (has a prefix).
    if (prefix === null) return;
    const stopReason = msg.stopReason ?? "stop";
    const errorMessage = typeof msg.errorMessage === "string" ? msg.errorMessage : null;
    const isError = stopReason === "error" || stopReason === "aborted" || !!errorMessage;
    const parts = Array.isArray(msg.content) ? msg.content : [];
    const texts = parts
      .filter((p: any) => p && p.type === "text" && typeof p.text === "string" && p.text)
      .map((p: any) => p.text);
    const text = texts.join("\n").trim();
    let out: string;
    if (isError) {
      const head =
        stopReason === "aborted"
          ? "pi run aborted."
          : errorMessage
            ? "pi run error: " + errorMessage
            : "pi run error (stopReason: " + stopReason + ").";
      out = (text ? head + "\n\n" + text : head) + "\n\n" + sessionBadge(ctx);
    } else {
      if (!text) return; // nothing to relay for a clean finish
      out = text + "\n\n" + sessionBadge(ctx);
    }
    if (isError) emittedErrorNotice = true;
    // Fire-and-forget so pi never blocks on telegram, especially in print mode.
    setImmediate(() => {
      enqueueSend(async () => {
        const [ok, id] = await sendToChat(out, (isError ? "err-" : "out-") + (msg.id ?? Date.now()));
        if (id !== null) markSent(id);
        if (!ok) lastError = "tele send failed for assistant message " + (msg.id ?? "?");
      }).catch(() => {});
    }).unref();
  });

  pi.on("turn_start", (_event: any, _ctx: any) => {
    emittedErrorNotice = false;
  });

  pi.on("agent_settled", async (event: any, ctx: any) => {
    if (prefix === null) return; // not a listening session - stay quiet
    if (!event?.aborted) return;
    if (emittedErrorNotice) return; // already relayed via message_end for this run
    emittedErrorNotice = true;
    // A run aborted without producing an assistant error message (e.g.
    // Escape): make sure the user sees it on Telegram too.
    const notice = "pi run aborted (agent_settled).\n\n" + sessionBadge(ctx);
    setImmediate(() => {
      enqueueSend(async () => {
        const [ok, id] = await sendToChat(notice, "abort-" + Date.now());
        if (id !== null) markSent(id);
        if (!ok) lastError = "tele send failed for aborted run notice";
      }).catch(() => {});
    }).unref();
  });

  process.on("exit", () => {
    if (timer !== null) clearInterval(timer);
    if (dirtyState) { try { saveState(cfg.stateFile, { lastSeenId: watermark, sentIds: Array.from(sentIds).slice(-MAX_SENT_IDS), prefixes: readDiskPrefixes() } as any); } catch {} }
  });

  pi.on("session_shutdown", () => {
    shuttingDown = true;
    if (timer !== null) {
      clearInterval(timer);
      timer = null;
    }
    // Detached: never blocks exit on an unreachable tele daemon.
    (async () => {
      try {
        const msgs = await teleShow(cfg, telePath);
        if (msgs.length > 0) {
          watermark = Math.max(watermark, msgs[msgs.length - 1].id);
          dirtyState = true;
        }
      } catch {
        // Daemon unavailable at exit; harmless (sentIds + prefix guard remain).
      }
      persistState();
    })().catch(() => {});
  });
}