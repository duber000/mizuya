# Changelog

All notable changes to mizuya. Versions are git tags (`vX.Y.Z`); the Docker
workflow builds images on tag push.

## 0.6.0 — 2026-12-01

### Added
- **Observation-level `contradicts` edges** (bd-49ab36bc9f2e): new `contradict`
  CLI command and MCP tool records that one observation contradicts another —
  live tension between two visible beliefs, distinct from `supersedes` (a
  correction that retires the old fact). Stored in a new `observation_links`
  table (FK'd to `observations(id)` with `ON DELETE CASCADE`, PK-deduped on
  `(src, rel, dst)` so writes are idempotent; cross-entity links allowed;
  unknown endpoints and self-links refused). Every `ObsRow` in `context` /
  `get_context` / `search-observations` / `search_observations` gains
  additive `contradicts` / `contradicted_by` arrays (always arrays,
  newest-first by the linked observation's `at`) so consumers render
  conflict links without re-running detection at read time; links survive
  `supersedes` / `hide_superseded` on either side. Contract additions are
  additive-only — see `docs/output-contract.md`.

## 0.5.0 — 2026-11-27

### Breaking
- **MCP `attach_media` now returns the `AttachResult` JSON object** (the
  same shape as `attach --json`: `status`, `entity_id`, `media_id`, `kind`,
  `mime`, `path`, `sha256`, `bytes`, `redacted`, `bytes_scanned`,
  `embed_deferred`) instead of short confirmation text — completing the
  structured-JSON-everywhere contract for MCP tools. The `[bytes unscanned]`
  honesty marker lives on as `bytes_scanned: false` (always). On
  `already-attached`, nothing was stored; `redacted` refers to the discarded
  candidate text. See `docs/output-contract.md` (contract notes).

### Fixed
- **New rows no longer carry legacy pre-ISO timestamps in upgraded
  databases.** `CREATE TABLE IF NOT EXISTS` never rewrote the legacy
  column DEFAULTs (entities/relations: `datetime('now')`;
  observations/entity_history/media: space-separated `strftime`), so rows
  written between service opens were stored in the legacy shape —
  violating the ISO 8601 contract and sorting *older* than any `T`-stamped
  row in newest-first reads. The INSERTs now set ISO 8601 stamps
  explicitly; `migrateTimestamps` still rewrites legacy rows on open.
- **Hybrid search no longer hard-fails on invalid FTS5 queries.** Callers
  pass arbitrary natural language (e.g. `town-builder`, `kibigia.org`),
  which is not always valid FTS5; a `MATCH` error used to abort the whole
  search even though the vector leg could have answered. `hybridSearch`
  now retries a failed MATCH with a sanitized token query (alphanumeric
  runs, double-quoted, OR-joined — always valid FTS5), and if that also
  fails, degrades to vector-only results instead of erroring. Queries
  with no tokenizable characters skip the FTS leg entirely. Invalid
  `--since`/`--until` filters are still errors (now validated up front,
  before either ranker), and if both rankers fail the error is surfaced
  rather than reported as an empty success.

### Added
- **`snapshot` and `verify` subcommands** for backups. `mizuya snapshot
  --out <file.tar.gz>` takes an online, consistent snapshot of the live
  database (`VACUUM INTO` through the normal connection pool — no service
  stop, no `-wal`/`-shm` copying, compacted for free) and bundles it with
  `<db dir>/assets/` (media bytes) into a single `.tar.gz` containing
  `mizuya.db` at its root. The archive is built in a temp file next to
  `--out` and renamed into place (never a partial archive), created
  mode 0600, and `--out` must not already exist. The printed line is
  sha256sum-compatible (`<sha256>  <path>`); `--json` prints
  `{"path","sha256","bytes"}`. `mizuya verify <file.tar.gz>` unpacks the
  archive to a temp dir (rejecting absolute paths and `..` members),
  opens the snapshot read-only with mizuya's extension set (vec1/FTS5/
  spellfix1; no `initDB` — the snapshot is never migrated by verify),
  runs `PRAGMA integrity_check`, prints sanity counts (entities,
  observations, relations, embeddings_vec), probes the vec tables, and
  fails non-zero on any problem — including a snapshot that restores to
  an empty database. See `docs/BACKUP.md` for the snapshot → encrypt +
  upload → restore procedure.

## 0.4.0 — 2026-11-26

### Breaking
- **MCP `add_observation` and `relate` now return structured JSON objects**
  instead of `observed: ...` / `related: ...` confirmation text.
  `add_observation` returns `{"status","id" (entity id),"observation_id",
  "entity_id","text","source","at","supersedes","redacted"}` — `observation_id`
  is the handle to pass as `supersedes` on a later correction (previously the
  id was not programmatically available over MCP). `relate` returns
  `{"status":"related","src","rel","dst"}`. `attach_media` is unchanged.
- **`hide_superseded` now defaults to true** on both surfaces. The CLI gained
  `--show-superseded` to include superseded observations; the MCP
  `hide_superseded` argument is optional (omit/`true` = hide, `false` =
  include, flagged via `superseded_by`).
- **`supersedes` / `superseded_by` serialize as `null`, not `""`**, when
  absent (ObsRow and ObsWrite) — no more sentinel-empty-string checks in
  consumers.
- **All timestamps are ISO 8601 UTC** (`...T...Z`): second precision for
  `entities`/`relations`, millisecond for `observations.at`,
  `entity_history.changed_at`, `media.at`. `initDB` rewrites pre-ISO stamps
  (space separator) in place on first open — idempotent.
- **MCP `upsert_entity` rejects a tag containing a comma** with a clear error
  (tags are a JSON array over MCP; the CLI keeps its comma-separated list).
  Previously a comma in a tag silently produced one tag with commas.

### Added
- **`search_observations` MCP tool and `search-observations` CLI command**:
  literal, case-insensitive substring search over observation texts,
  newest-first, with optional `entity_id` narrowing and `limit`. `%`/`_` in
  the query match literally. This is the lookup that yields the
  `observation_id` to pass as `supersedes`.
- **Entity soft-delete (`archive` / `unarchive` CLI, `archive_entity` MCP
  tool)**: archived entities are hidden from `list`, `search` (hybrid,
  regex, FTS), `similar`, `drift`, fuzzy-id suggestions, and context
  neighbor lists; `context`/`get_context`/`entity://{id}` refuse them with
  an unarchive hint. The row, observations, relations, and history are
  kept; writes to an archived entity are allowed; archiving does not bump
  `updated_at` or append a history row; fuzzy-id suggestions are
  refreshed so archived ids are never suggested.
- **`observe --json` gains `observation_id`, `entity_id`, `source`, `at`,
  `supersedes`** (its `id` key remains the entity id).
- **Source labels are normalized** (lowercase, trimmed; empty →
  `conversation`) on every write path; conventional vocabulary documented
  (`user`, `session`, `retro`, `conversation`).
- **Agent skill**: `skills/mizuya/` (generated by `kukicha pack .` from the
  `skill Mizuya` block in `main.kuki`) — install with
  `kukicha skills add duber000/mizuya`.
- **MCP over streamable HTTP.** `mizuya mcp --http 127.0.0.1:8765` serves the
  same 10 tools over the go-sdk's stateless streamable HTTP transport
  (protocol 2026-07-28), so the server can run as a daemon that several
  clients reach by URL; stdio remains the default. HTTP mode is fail-closed:
  it requires a bearer token (`MIZUYA_MCP_TOKEN`, or a 0600 file via
  `--token-file` / `MIZUYA_MCP_TOKEN_FILE` — systemd `LoadCredential` works),
  refuses weak (<32-char) tokens and group/other-readable token files, and a
  non-loopback bind needs `--allow-remote`. Tokens are compared in constant
  time and never logged; `WriteTimeout` is raised to 5 min so a cold
  embedding-model load cannot cut a response. See README "HTTP transport".

### Fixed
- **`similar` KNN with filters could return fewer than k hits** (and, with
  `threshold`, mis-ranked the percentile): the index was queried with
  `LIMIT k` and the archived/type/tag/date filters applied afterwards, so
  filtered-out rows consumed the limit. `similar()` now fetches the full
  candidate set and filters before truncating (the vec1 index is
  brute-force anyway, so this costs nothing).
- **`search-observations` LIKE escaping**: `%`/`_` in the query are matched
  literally (`ESCAPE '\'`).
- Startup migration of the legacy `vec1(vector, entity_id, model, dim, vec_raw)`
  layout was silently skipped: the layout probe matched DDL text, and the
  legacy column list contains the current one as a prefix. Layouts are now
  detected by their columns, and the migration tests assert the resulting
  schema and the round-tripped vector values (they previously passed against
  the un-migrated layout).
- Startup no longer opens a write transaction when the vector store is already
  current, and a leftover `embeddings_vec_migrate` table no longer blocks
  `initDB`.

### Documentation
- `similar` `threshold` documented precisely: integer 1–100, closest N
  percentile of cosine distances after filters, 100 = every stored entity,
  overrides `limit`; out-of-range values rejected.
- Redaction rule documented (what is gated, fail-closed behavior, ids
  refuse, `redacted` counts in echoes, stderr WARN with detector names
  only, stored echo is post-redaction); MCP tags JSON-array grammar
  documented alongside the CLI's comma-separated one.

## 0.3.1 — 2026-11-22

### Fixes
- Docker release images now move the compiler's `/src` output to `/mizuya`.
  Kukicha names its executable after the build directory, so the `v0.3.0`
  image workflow failed after a successful compile.
- The CLI and MCP server now report version `0.3.1` (previously `0.2.0`).

## 0.3.0 — 2026-11-22

### Breaking
- **The default embedding provider is now Ollama serving
  `embeddinggemma-2:740m`** — previously the deterministic hash fallback
  (offline, 64-d). Out-of-box behavior changes: writes now attempt a
  localhost:11434 embed (a couple of seconds each, cached after first
  use), multimodal is on by default (`attach`, `similar --media`,
  `similar-media`/`similar_media` work with zero configuration after one
  `ollama pull embeddinggemma-2:740m`), and existing vector stores must
  run `mizuya reembed` once (64→768-d; mixed stores are refused by the
  dim guards). Unreachable/missing model degrades to writes-commits-with
  a stderr WARN deferral — never a blocked write. The offline escape
  hatch is now `MIZUYA_EMBED_PROVIDER=hash` (previously the default).
  `MIZUYA_EMBED_MODEL` for `ollama` now defaults to
  `embeddinggemma-2:740m` (was `nomic-embed-text`). Unit tests and the
  labeled recall harness are hermetic (pin `hash` when the env doesn't
  override). Internal users only.

### Safety
- Secret gate extended to every stored free-text field: entity name,
  summary, and tags; observation text and its `source` label; relation
  labels; OKF front-matter fields. A secret detected in the entity id
  refuses the upsert outright (ids are referential keys — relations,
  history, FTS, `entity://` URIs — and are never rewritten in place).
  Scanner errors refuse the write, as before.
- `observe`/`add_observation` echo the stored (redacted) text instead of
  the raw input; upserts redact the stored entity (the redacted record
  is what `--json` returns). stderr `WARN` fires for every redacted
  field with detector names only.
- Entity `type` is validated (and lowercased) at the CLI and MCP
  boundaries — an unknown `--type` / `upsert_entity` `type` fails as a
  usage error instead of being stored verbatim.
- `prune-history` with both `--keep` and `--before` now prunes only
  versions breaking **both** bounds (union retention): a recent version
  is no longer dropped just because it ranks beyond `--keep`. Pinned by
  `TestPruneHistoryKeepAndBeforeUnion`; `docs/STORAGE.md` documents the
  semantics.
- Invalid `--since`/`--until`/`--as-of`/`--threshold` values are usage
  errors (exit 2), matching the output contract.
- Dockerfile pins kukicha `v0.86.12`, matching the compiler and vendored
  stdlib.

### Media attachments (embeddinggemma-2)
- New `attach` command and 7th MCP tool `attach_media`: stores image and
  audio files sha256-addressed under `<db dir>/assets/` (bytes deduped,
  never secret-scanned — every output marks `[bytes unscanned]` and
  `media.scanned` is always 0), links them to an existing entity or
  auto-creates a content-addressed media-native entity (`type: media`,
  id `media-<sha256[:12]>`; re-attaching the same bytes is idempotent).
  The caption passes the same fail-closed secret gate as observations.
- Media embeddings are one 768-d unit-norm vector per attachment in a new
  `media_vec` vec1 table + `media_raw` side store (the entity-embedding
  contract is untouched); a provider outage defers the vector instead of
  failing the write, same fail-soft contract as entity re-embeds.
- Validated end-to-end with Ollama `embeddinggemma-2:740m` (object input
  `{"image"|"audio": b64}` via `/v1/embeddings`): `context`/`get_context`
  and the `entity://{id}` resource now list newest-first `attachments`
  (additive-optional in the contract); `similar --media <file>` queries
  the shared text/image/audio space against entity embeddings (refuses
  when the stored text vectors were built with a different
  provider/dimension). Video ingest arrived in the follow-up entry below
  (sampled keyframes, mean-pooled — the multimodal API takes no video key).
- Video attachments: `attach --file clip.mp4` frame-samples with ffmpeg
  (≤10 evenly spaced frames, ~1 fps for short clips) and mean-pools into
  one vector on the attachment; `similar --media` and `similar-media`/
  `similar_media` accept a video query the same way. `reembed`
  re-derives video vectors through the same extraction path (verified
  end-to-end). Requires ffmpeg/ffprobe in PATH; without it, video attach
  fails fast with a clear error and nothing is stored.
- Bug fix: `MIZUYA_EMBED_MODEL` values containing a colon (Ollama tags
  like `embeddinggemma-2:740m`) were split into provider/model by the
  client builder; the model is now passed through verbatim.
- New `similar-media` command and 8th MCP tool `similar_media`:
  KNN over the `media_vec` index with the query embedded via the
  configured provider (dim-guarded against `media_raw`); returns
  attachments (id, entity_id, kind, caption, distance) — the "which
  screenshot/audio is this like?" query. Verified end-to-end with
  Ollama (identical file ranks distance 0).
- New `reembed` command (all-or-nothing, one transaction): rebuilds
  `embeddings_vec` with the configured provider — and
  `media_vec`/`media_raw` when a provider is set — for switching
  embedding models/dimensions. Every vector is computed before the store
  drops, so a provider outage aborts with nothing modified; `content_hash`
  advances to match. `similar --media` points here on dim mismatch.
  TestLabeledRecall recall@5 = 1.00 with embeddinggemma-2:740m.

### Removed
- Entity vectors no longer duplicate storage in `embeddings_raw`. vec1 now
  carries `model` and `dim` metadata alongside the vector; `similar --id`
  reads the vector directly. Startup migrates both historical vec1 layouts
  transactionally and drops the obsolete side table, halving entity vector
  storage. `media_raw` remains until media receives the same migration.
- `distill` — it shelled out to an `openwiki -p` run, and the openwiki
  tool/ecosystem is gone. The `observations.distilled` column, the
  `drift` exclusion for `distilled = 1` rows, and the
  `idx_observations_distilled` index are kept so existing databases
  behave identically (nothing sets the flag anymore).
  `--openwiki-cmd` (a dead flag, validated but never used) went with it.

### Housekeeping
- MCP resources and the completion handler now open the database through
  the same self-initializing, extension-registering pool as every tool
  (`openMCPPool`); the bare `sqlite.OpenPath` path is gone. The server
  also exposes two resources, now documented in the README and
  `docs/output-contract.md`: `entity://list` (Entity[] snapshot) and
  `entity://{id}` (the shallow `get_context` payload).
- Removed unreferenced helpers: `deleteEntity`, `deleteObservation`,
  `unrelate`, `addTag`, `openDB` (no callers in code, tests, or CLI).

### OKF bundle import
- New `import-okf <dir> [--bundle docs]` command imports an OKF v0.2
  knowledge bundle into entities + `references` edges: one entity per
  concept doc (slug = bundle-relative path minus `.md`, e.g.
  `reference/ARCHITECTURE`), root `index.md`/`log.md` skipped per SPEC
  §8/§9. Idempotent; summaries pass the fail-closed secret gate.
  `import-openwiki` remains as a deprecated alias (`--bundle openwiki`).
- Front-matter parsing now binds OKF wire keys natively — the old
  `entityType as "type"` alias transpiled to a json tag that yaml.v3
  ignores, so `type:` was silently dropped; `type: Tool` now maps to
  entity type `tool`.
- Imported entities are tagged `okf` + front-matter `type` + section dir
  (`guides`/`reference`/...) + `status:<status>` + front-matter tags.
- Markdown link resolution uses path cleaning (`../` segments) instead of
  string stripping. `--json` shape unchanged:
  `{"status": "imported", "entities": N, "links": N}` (output contract).

### Fixes
- `upsert` text mode echoed the raw `--name` it had just redacted and
  stored (secret leak onto stdout for anyone piping the confirmation).
  It now prints the stored (redacted) name, and appends the same
  `(redacted N secret(s))` suffix `observe` uses. `upsertEntity` returns
  the redaction count (name + summary + tags), mirroring `addObservation`.
- `observe`/`upsert` committed the row, then exited 1 when the embedding
  provider was unreachable (`cannot refresh embedding`) — a retry trap for
  an append-only store, newly reachable since `MIZUYA_EMBED_*` is bound
  from the environment. Both commands (and the MCP `add_observation` /
  `upsert_entity` tools) now report success: exit 0 / non-error tool
  result, a stderr `WARN`, and — in CLI `--json` — additive
  `"embedding": "deferred"` / `"embedding_error": string` keys. The write
  committed, the stored content hash only advances on a successful
  refresh, and the vector lands on a later touch. The `add_observation`
  confirmation text appends `(embedding deferred)`; `upsert_entity`
  returns the plain `Entity` (deferral on stderr only). See
  `docs/output-contract.md`.

## 0.2.0 — 2026-11-05

First tagged release (0.1.0 was never tagged). Adopts the core lessons from
huggingface/funes plus consumer (foamy/courier) feedback:

### Append-only beliefs, read-time synthesis
- `entity_history` append-only version log: every `upsert` appends the
  post-update state in the same transaction; no-op upserts don't spam it.
- `observations.supersedes`: a correcting observation links to the one it
  replaces (`observe --supersedes`, MCP `add_observation supersedes`).
  `ObsRow` gains `superseded_by` (inverse link) so stale facts are visibly
  flagged; `context --hide-superseded` / MCP `hide_superseded` filter them.
- Time-travel reads: `--since/--until` on `search`/`context`/`similar`
  (CLI + MCP), `context --as-of YYYY-MM-DD`.
- `drift` reworked onto the history log; superseded observations excluded
  unless `--include-superseded`.
- `prune-history --keep N [--before YYYY-MM-DD] [--dry-run]`: the
  deliberate-deletion exception; newest version per entity always kept.
  Retention policy in `docs/STORAGE.md`.
- Search/similar hits carry `updated_at` + RRF `score`.

### Contracts & ergonomics
- `docs/output-contract.md`: stable `--json` shape of every command
  (additive-only rule), observations pinned newest-first, enforced by
  `contract_test.kuki`.
- Text-mode search/similar print a ready-to-run `→ context --id <id>
  --history` drill-down line per hit.
- MCP tool descriptions state defaults and token cost per call.

### Safety & operations
- Fail-closed secret gate (`scanner.kuki`, pluggable `SecretScanner`,
  offline regex default): secrets redacted as `[REDACTED:<detector>]` on
  every write; scanner error refuses the write. `MIZUYA_SECRET_SCAN=redact`
  (default) or `off`. Redaction count surfaced in `--json`, text mode, and a
  stderr WARN line (detector names only).
- Idempotent `import-openwiki` (re-import is a no-op).
- `docs/STORAGE.md` cost model + history retention policy.

### Fixes
- `hybridSearch` RRF top-k cut was random map order (`sort.ByKeyDesc`
  returns a copy; result was discarded) — found by the new labeled recall
  benchmark, fixed.
- Opening a path that was never `mizuya init`'d no longer fails with
  `no such table: entity_ids_fuzzy` leaving a bare file behind: `openPoolAt`
  runs the idempotent `initDB` on open, so every command self-initializes
  (pre-existing, predates 0.2.0).

### Tests
- `store_test.kuki`, `contract_test.kuki`, `phase3_test.kuki`,
  `bench_test.kuki` (labeled recall benchmark + latency benchmarks).

## 0.1.0 — untagged

Initial CLI + MCP server: entities/relations/observations, FTS5 BM25,
vec1 vector KNN, hybrid RRF, 6 MCP tools.
