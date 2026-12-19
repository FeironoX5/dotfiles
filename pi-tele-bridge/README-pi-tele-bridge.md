# pi-tele-bridge

Control a running Pi session from Telegram through your existing `tele`
daemon (sorokin-vladimir/tele). No BotFather bot: the bridge uses your own
Telegram account's **Saved Messages** (`tele show me` / `tele send me`) as
the inbox/outbox, and every message it sends itself is tagged with `--ref`
so retries are idempotent; sent message ids are recorded in
`~/.pi/profiles/a/agent/extensions/pi-tele-bridge-state.json` so they can never be
re-injected as prompts (no echo loops).

## Model (answers "which session does a message belong to?")

Each pi process/session **claims a prefix** instead of the bridge guessing:

- In the pi TUI type `/tg-listen <prefix>` — that session now listens for
  `/tg-<prefix> <prompt>` in Saved Messages and sends its replies there.
  The claim is persisted per session name in the state file, so a Pi
  restart re-registers it. Type `/tg-unlisten` (no args) to release the
  prefix and stop listening.
- `defaultPrefix` (config, default `pi`) auto-claims unnamed sessions on
  start, so `/tg-pi ...` works out of the box with no setup.
- `/tg-status` is reserved:
  - typed in **Telegram** → broadcast: every *listening* pi session posts
    its status (daemon state, prefix, cwd, watermark, last error) to
    Saved Messages;
  - typed in **pi** (`/tg-status`) → prints the tele connection + bridge
    status in the TUI.
- Routing: a message `#tg-<p> <prompt>` (or old `/tg-<p>`) is injected only by the session
  whose claimed prefix is `<p>`; `/tg-status` reaches every listening
  session; everything else is ignored.
- Multiple pi processes: give each its own session name (pi: `/name`) and
  prefix (`/tg-listen <prefix>`); two processes sharing a prefix will both
  answer — use distinct prefixes per session to avoid duplicates.

## Telegram entity formatting (`format: "markdown"`, the default)

The bridge sends pi answers to Telegram as [message entities](https://core.telegram.org/api/entities):
when `format` is not `"plain"`, common markdown emphasis is converted to `tele`'s markup dialect and
`tele send` runs without `--plain`, so `tele` emits the corresponding `MessageEntity` set
(tele's outgoing pipeline is `internal/markup/markup.go` + `cmd/tele/send.go`; see tele issue #152).

Converts to entities (tele markup dialect):
- `**bold**` -> bold
- `*italic*` and `_italic_` -> italic (tele's italic marker is `__italic__`)
- `__bold__` -> bold (tele's bold marker is `**bold**`)
- `~~strike~~`, `++underline++` -> strikethrough / underline
- `` `code` `` -> inline code entity
- ```` ```lang\n...\n``` ```` -> pre entity (language is kept)
- `[label](https://...)` -> text_url entity (hidden URL)
- `||spoiler||` -> spoiler / "invisible message" text (Telegram's tap-to-reveal). The bridge
  preserves it verbatim (and protects it inside code/pre). `tele`'s outgoing markup parser does not
  yet emit `MessageEntitySpoiler` (tele issue #27, deferred), so it renders as literal `||spoiler||`
  until `tele` grows `||` support. Outline patch for `tele` (internal/markup/markup.go):
  - add `{"||", "spoiler"}` to `markers`; add `"spoiler"` to `renderable()`;
  - `openTok`/`closeTok` return `"||"` for `text_url` only, else `tokFor` (already works for `||`);
  - add `|` to the `escapable` runes so `\|` escapes.
  Rebuild `tele`, then `format: "markdown"` sends real spoiler entities with no bridge change.

Stays literal text (tele's outgoing parser does not implement these; matches tele issue #27 scope / deferred):
- `#` headings, `1.` numbered lines, `>` blockquotes
   (these are not MessageEntity types; Telegram only renders them as real lists/quotes for the new
   rich/formatted message type, which `tele send` cannot compose yet -- tele issue #308 is receive-only).
- `-` / `*` / `+` bullets: stay raw on the wire; cosmetic `listStyle: "bullet"` (default) rewrites
   them to glyph bullets (`• x`) and blockquotes to a `│` line for plain clients.
- emphasis edge cases like `***bold italic***`

Set `format: "plain"` (or `plain: true`) to send the text exactly as-is with `--plain`.

## Running it

The extension loads when pi starts with the `-e` flag (auto-discovery of
the global extensions dir was not honored on this install/print mode, so
pass it explicitly):

```
pi -e ~/.pi/profiles/a/agent/extensions/pi-tele-bridge.ts
```

Keep that terminal open — the bridge only polls while the pi process runs.
Handy alias for `~/.bashrc` / `~/.zshrc`:

```
alias pi-tele='pi -e ~/.pi/profiles/a/agent/extensions/pi-tele-bridge.ts'
```

## Requirements

- `tele` daemon running and logged in: `tele daemon install` (on this host
  it runs as `tele.service`, logged in as @lostinwinelands).
- `cli.account_commands: all` in the tele config that holds the account
  (default `~/.config/tele/config.yml`), otherwise `tele send` exits 7.
  (Already added on this host.)

## Files

- `~/.pi/profiles/a/agent/extensions/pi-tele-bridge.ts` — the extension.
- `~/.pi/profiles/a/agent/extensions/pi-tele-bridge.json` — optional config:
  `chat` (default `me`), `defaultPrefix` (default `pi`),
  `pollSeconds` (default 3), `plain` (default false; send text as-is with `--plain`),
  `format` (`"plain"` | `"markdown"`, default `"markdown"` -- how `tele` sends the text;
  markdown converts common markdown emphasis to `tele` markup, which `tele` sends as
  Telegram message entities, see https://core.telegram.org/api/entities),
  `listStyle` (`"literal"` | `"bullet"`, default `"bullet"` -- cosmetic only; `- x` lines become
  `• x` and `> x` becomes `│ x` for clients that don't render Telegram's rich lists; "literal" keeps
  raw markdown; fenced/inline code is never rewritten),
  `maxChunk` (4096), `allowedSenders` (chat handles; empty = any),
  `markRead` (false), `telePath`, `teleConfig`, `notify`.
- `~/.pi/profiles/a/agent/extensions/pi-tele-bridge-state.json` — runtime state
  (last seen message id, sent message ids, claimed prefixes). Safe to
  delete; the next session starts from the newest message instead.

## Usage

1. Start pi: `pi -e ~/.pi/profiles/a/agent/extensions/pi-tele-bridge.ts` — the TUI
   greets you: `pi-tele-bridge: listening on: /tg-pi in me`. To use a
   different prefix type `/tg-listen work`.
2. In Telegram → Saved Messages:
   - `#tg-pi list files here` → injected into that pi session; the reply
     lands in Saved Messages as it is generated.
   - `#tg-status` → every listening session posts its status.
   - `#tg-work <prompt>` with no text after the prefix → usage help.
3. In pi TUI:
   - `/tg-status` → tele daemon / connection status printed in the TUI.
   - `/tg-listen` (no args) → shows this session's current listener.
   - `/tg-unlisten` (no args) → releases this session's prefix (stops listening).
   - The agent can also message you on its own via `send_to_telegram`.

## Notes

- Only messages that arrive while a pi session is actually listening are
  injected; on startup the watermark jumps to the newest message so
  existing history is never re-injected.
- On process exit the bridge advances the watermark without injecting, so
  messages that arrived during shutdown are skipped after a restart
  (resend them in Telegram if needed).
- Run errors/aborts are relayed too: if a pi answer finishes with an error
  (`stopReason: error`/`aborted`) the error text is sent to the Telegram
  chat, and an `agent_settled` abort notice is sent when a run aborts
  without producing an error message. `/tg-unlisten` clears this session's
  persisted prefix claim.
- If the tele daemon loses its Telegram connection, `tele show` keeps
  reading the local DB (polling/injection keeps working) and `tele send`
  queues replies in tele's outbox — they deliver when the daemon
  reconnects. Check with `tele daemon status` (must say `Telegram: up`);
  restart with `systemctl --user restart tele.service`.
