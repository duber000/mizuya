# FIX-UPSTREAM.md — kukicha issues blocking cleanup of mizuya workarounds

Ready-to-paste issue bodies for the kukicha compiler/stdlib. Originally
verified against **kukicha v0.86.14** (vendored stdlib `0.86.14+2932aa82`) on
2026-12-13; **re-verified against kukicha v0.87.3 on 2026-12-31** by running
every reproducer as a standalone project. Each item names the mizuya
workaround it would delete. File at the kukicha repository
(`kukicha.org/kukicha`).

## Status on kukicha v0.87.3

| # | Item | Status |
|---|------|--------|
| 1 | `as "..."` aliases ignored by `parse.YAML` | ✅ **FIXED in v0.86.16** — workaround deleted |
| 2 | Value-enum `String()` returns the case name | ❌ reproduces — filed as `bd-eb40a03d70e6` |
| 3 | `test.AssertEqual` DeepEqual strictness | ✅ **FIXED in v0.86.15** — workaround deleted |
| 4 | `semantic/opaque-struct-literal` on `T{}` | ❌ reproduces — filed as `bd-64e8b1b03ef2` |

Items 2 and 4 were filed on the kukicha beads board
(`~/repos/go/kukicha/.beads/beads.db`) on 2026-12-31 — no existing or
adjacent issue covered either (all 178 issues searched by title and
description). They are **local beads items, not Tangled issues**: kukicha's
AGENTS.md priority-3 rule 12 asks for `tg issue create --repo
naturastudere.tngl.sh/kukicha`, so promote them there if upstream wants the
public tracker.

Items 1 and 3 are kept below with their original bodies (marked FIXED) so the
reproducers stay on record. Tree health on 0.87.3 after the cleanup:
`kukicha check --strict ./...`, `kukicha fmt --check --json .`, and
`MIZUYA_EMBED_PROVIDER=hash kukicha test . -count=1` are all green.

---

## 1. `as "..."` aliases are json-only — `parse.YAML` silently ignores them — ✅ FIXED in v0.86.16

**Fixed upstream** by `fix(parser,codegen): as "..." aliases reach the yaml
tag; reject duplicate YAML keys` (`2f5a362`) and `fix(parse): honor JSON
aliases at YAML boundaries` (`3c123dd`), both in **kukicha v0.86.16**
(2026-12-20).

Re-verified on 0.87.3: the reproducer below prints
`title=hello stale_after=2027-01-01`.

**mizuya workaround deleted (2026-12-31):** `OKFFrontMatter` (`main.kuki`)
now spells `StaleAfter: string as "stale_after"` instead of naming the field
to match the wire key, and `TestImportOKFIdempotent` (`phase3_test.kuki`)
pins the alias binding through `parse.YAML`.

**Title:** `as "..."` struct tags emit only `json:` tags; `parse.YAML` ignores the alias

**Summary**

`field: Type as "wire_name"` is documented as "a struct field with a JSON
tag", and codegen emits exactly that — no `yaml:` tag. `parse.YAML` is
kukicha's own stdlib wrapper over yaml.v3, which honors `yaml:` tags and
falls back to lowercased field names; it never sees the `as` alias. The
result is a silently empty field at the YAML boundary, with no check-time
diagnostic.

**Reproducer** (`main.kuki`, run with `kukicha run .`)

```kukicha
petiole main

import "stdlib/parse"

type Doc
    Title: string
    StaleAfter: string as "stale_after"

func main()
    raw := "title: hello\nstale_after: 2027-01-01\n"
    d, err := parse.YAML of Doc from raw
    if err isnt empty
        print("ERR: {err}")
        return
    print("title={d.Title} stale_after={d.StaleAfter}")
```

Generated Go on 0.86.14 (`kukicha build --skip-build .`):

```go
StaleAfter string `json:"stale_after"`
```

**Actual on 0.86.14**

```text
title=hello stale_after=
```

The unaliased `Title` field matches `title:` via the lowercased-field-name
fallback; the aliased `StaleAfter` does not match `stale_after:`.

**Expected**

`stale_after=2027-01-01` — either because `as` also emits
`yaml:"stale_after"`, or because `parse.YAML` honors the json tag.

**Suggested fix**

Emit `yaml:"<alias>"` alongside `json:"<alias>"` for `as` aliases (the two
wire names are the same by construction), or make `parse.YAML` fall back to
json tags. If the json-only contract is deliberate, add a check-time
diagnostic when an `as`-aliased struct is passed to `parse.YAML` /
`ValidateYAML`, so the drop is loud instead of silent.

**Impact (historical)**

mizuya's OKF importer named fields to match wire keys instead of using
aliases — `Stale_after: string` in `OKFFrontMatter` (`main.kuki:1227-1237`),
with a comment explaining the limitation. Both are gone as of 2026-12-31.

---

## 2. Value-enum `String()` returns the case name, not the declared wire value — ❌ OPEN on v0.87.3 (filed: `bd-eb40a03d70e6`)

**Filed 2026-12-31** on the kukicha beads board as `bd-eb40a03d70e6`
(bug, low, labels `codegen,stdlib,verified-repro`).

**Re-verified 2026-12-31 on 0.87.3:** still reproduces unchanged.
`print(E.Project.String())` prints `Project`, and codegen still emits the
case-name switch (`internal/codegen/codegen_decl.go`, the
`underlyingType == "string"` default branch).

*Workaround available in the meantime:* the **raw-type** enum path
(`enum E: string`) already generates `func (e E) String() string { return
string(e) }` — only a value enum without the `: string` annotation gets the
case-name switch.

**Title:** Value-enum `String()` returns the case name; its own `default` branch returns the wire value

**Summary**

For a value enum with string raw values, the generated `String()` returns the
case *name* (`"Project"`), while its `default` branch returns the raw value
(`string(e)`). `String()` is therefore inconsistent with itself: known cases
give the case name, unknown values give the wire value. The skill only says
"value enums generate `String()`" without specifying the contract, and the
natural `t.String()` is silently wrong for display purposes.

**Reproducer** (`main.kuki`, run with `kukicha run .`)

```kukicha
petiole main

enum E
    Project = "project"

func main()
    print(E.Project.String())
```

Generated Go (`kukicha build --skip-build .`):

```go
func (e E) String() string {
	switch e {
	case EProject:
		return "Project"
	default:
		return string(e)
	}
}
```

**Actual**

```text
Project
```

**Expected**

`project` — the declared raw value — or at minimum a documented contract. The
`default: return string(e)` branch shows the raw-value behavior is the natural
one.

**Suggested fix**

Return `string(e)` for every case (or add a separate `CaseName()` if the case
name is needed somewhere). If the case-name behavior is intentional, document
it and make the `default` branch consistent with it.

**Impact**

`main.kuki:63` — `validEntityTypes()` does `strpkg.ToLower(t.String())` to
recover wire values for `--type` help and validation.

---

## 3. `test.AssertEqual` uses `reflect.DeepEqual` — equal numeric values and optional references fail — ✅ FIXED in v0.86.15

**Fixed upstream** by `fix(stdlib/test): AssertEqual compares numeric kinds
and optional references (tg 588)` (`ac8f802`) in **kukicha v0.86.15**
(2026-12-15).

Re-verified on 0.87.3: both reproducers below pass. The registry doc for
`test.AssertEqual` now states the two relaxations — numerically equal values
of different numeric kinds compare equal, and an optional reference (pointer)
compares equal to its pointee (nil against the pointee's zero value) — and
both apply recursively inside slices, maps and structs.

**mizuya workaround deleted (2026-12-31):** every `as int` / `as int64` cast
that existed only to satisfy `AssertEqual` is gone (`reembed_test.kuki`,
`phase3_test.kuki`, `snapshot_test.kuki`), `countVecDim` now returns `int64`
instead of casting, and the `obsRefStr` flattening helper
(`testutil_test.kuki`) is removed in favor of comparing the
`optional reference string` fields directly.

**Title:** `test.AssertEqual` compares with `reflect.DeepEqual` — int64 vs int and optional references fail

**Summary**

`AssertEqual` compares with `reflect.DeepEqual`, so:

- `int64(1)` vs `int(1)` fails ("same value, different numeric kind");
- an `optional reference string` (`*string`) vs `string` fails even when the
  pointee equals the string;
- a nil optional reference vs `""` fails.

**Reproducer A** (`x_test.kuki`, run with `kukicha test . -run=TestInt64 -count=1`)

```kukicha
petiole main

import "testing"
import "stdlib/test"

func TestInt64(t: reference testing.T)
    var n: int64 = 1
    test.AssertEqual(t, n, 1)
```

**Actual on 0.86.14**

```text
--- FAIL: TestInt64 (0.00s)
    x_test.kuki:8: expected 1, got 1 (same value, different numeric kind — want int, got int64)
```

**Reproducer B** (`x_test.kuki`, run with `kukicha test . -run=TestOptRef -count=1`)

```kukicha
petiole main

import "testing"
import "stdlib/test"

type S
    Supersedes: optional reference string

func TestOptRef(t: reference testing.T)
    s := S{}
    test.AssertEqual(t, s.Supersedes, "")
    v := "abc"
    s2 := S{Supersedes: reference of v}
    test.AssertEqual(t, s2.Supersedes, "abc")
```

**Actual on 0.86.14**

```text
--- FAIL: TestOptRef (0.00s)
    x_test.kuki:11: expected , got <nil> (type *string vs string)
    x_test.kuki:14: expected abc, got 0x... (type *string vs string)
```

**Expected**

Numerically equal values compare equal; an optional reference compares equal
to its pointee (and nil to the zero value, or at least to `nil`).

**Suggested fix**

Give `AssertEqual` `assert.EqualValues`-style semantics: convert numeric
operands to a common kind before comparing, and dereference optional-reference
operands. Alternatively add `AssertEqualValues` / `AssertEqualInt64` plus an
optional-ref-aware helper.

**Impact (historical)**

About twenty `as int` / `as int64` casts across mizuya's tests
(`reembed_test.kuki:17,221,283`, `phase3_test.kuki:181,184,256,282`,
`snapshot_test.kuki:58-60`) and the `obsRefStr` flattening helper in
`testutil_test.kuki:107`. All deleted as of 2026-12-31.

---

## 4. `semantic/opaque-struct-literal` rejects a field-less zero-value literal — ❌ OPEN on v0.87.3 (filed: `bd-64e8b1b03ef2`)

**Filed 2026-12-31** on the kukicha beads board as `bd-64e8b1b03ef2`
(bug, low, labels `semantic,lint,verified-repro`).

**Re-verified 2026-12-31 on 0.87.3:** still reproduces with the same message
and hint (`var p: db.Pool = db.Pool{}`).

**Title:** `semantic/opaque-struct-literal` rejects a field-less zero-value literal

**Summary**

The lint rejects every struct literal on an opaque type, including `T{}` with
no field initializers. An empty literal cannot violate opacity — it is just
the zero value — but the hint's alternatives (`db.NewPool(...)`,
`db.Open(...)`) cannot be used where a zero value is needed, e.g. a
`tb.Fatalf` branch that must still return a `db.Pool`.

**Reproducer** (`main.kuki`, run with `kukicha check .`)

```kukicha
petiole main

import "stdlib/db"

func main()
    var p: db.Pool = db.Pool{}
    _ = p
```

**Actual**

```text
[semantic/opaque-struct-literal] type 'db.Pool' is opaque — every field is unexported, so it cannot be built with a struct literal outside package 'db'
hint: construct one with 'db.NewPool(...)' or 'db.Open(...)'
```

**Expected**

`db.Pool{}` (no fields) compiles; the lint keeps firing for literals that set
fields.

**Suggested fix**

Exempt empty composite literals (`T{}` with zero elements) from
`semantic/opaque-struct-literal` — they cannot violate opacity. Alternatively
add a `db.ZeroPool()` / `Zero[T]()` helper so tests have a one-liner.

**Impact**

`testutil_test.kuki` declares `var zeroPool: db.Pool` in seven `Fatalf`
branches (`testutil_test.kuki:29,45,49,63,79,91,96`) purely to satisfy the
lint.

---

## Appendix — lower-priority feature requests (not bugs)

Still open on 0.87.3 (verified 2026-12-31: `kukicha build` accepts only
`--target/--skip-build/--if-changed/--vulncheck/--wasm/--no-line-directives/
--interop-guards/--debug/--json/--explain/--package-context/--build-tag`, and
`clean` / `tidy` are unknown commands):

- **`kukicha build -o <path>`** — the binary is named after the build
  directory (verified: `kukicha build .probe/yaml` → `./yaml`), which is why
  mizuya's Dockerfile does `mv src /mizuya` and AGENTS.md release step 7
  exists. An `-o` flag would delete both.
- **A `kukicha clean` (or temp-dir transpile)** for the in-place `main.go` /
  `*_test.go` artifacts — documented behavior, `.gitignore` covers it today.
- **A `kukicha tidy`-style helper** (generate `.go`, then `go mod tidy`) —
  the requirement-stripping behavior is Go's, not kukicha's, so this is
  convenience only.

## Not upstream (for the record)

- `sort.By*` copy semantics — documented design;
  `semantic/sort-result-discarded` already guards discarded results, and
  binding the returned copy is simply correct usage.
- `security/regex-panic` lint — intentional and correct; mizuya's
  `scanner.kuki` uses literal patterns so the lint can see they are safe.
- `env.Set` / `env.Unset` returning errors — deliberate fallibility;
  `onerr discard` is the sanctioned fire-and-forget form.
- `http.WriteTimeout` 10s default — intentional hardening; mizuya's override
  is a legitimate application choice.
- Archive member validation — `archive.ExtractLimit` already rejects escapes;
  the extra check in `snapshot.kuki` is belt-and-suspenders.
- SQLite / vec1 constraints (no UPSERT, hardcoded closure ext, vec1 wasm
  tombstone-compression bug) — ncruces/go-sqlite3 and sqlite-vec territory.
- Fixed in kukicha v0.86.9: `kukicha test` space-separated `-benchtime 200x`
  flag forwarding, and sibling `*_test.kuki` visibility.
