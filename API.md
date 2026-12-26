# goose-test API 4

Run `goose-test --api` for a runnable suite. Use `--api METHOD` for one signature,
`--api TOPIC` for a family, or `--api all` for every method and its option types.
Type output includes `Site`, `ProcessOptions` and the enums used by signatures;
generic signatures list their type parameters and callback contracts.

Test files are only `*.test.goose`. Discovery scans the whole project recursively,
and the project root is the directory that holds `goose-test.conf`, or the current
directory when there is no config. The namespace of `gems/parse.test.goose` is
`gems/parse`; the file path relative to the project root with `.test.goose`
removed. Same basenames in different folders are allowed; a dot in the name stem
is rejected. Every top-level `fn name(t: Test&)` in a test file is a test: there
is no `test_` prefix and there are no annotations. A test file with no test or
with a helper function fails discovery. Put helpers in plain `.goose` modules
and import them; plain `.goose` files cannot contain `test_*` functions.

Discovery rejects suite access to runner state fields (`assertions`, `strict`,
`rows`, ...) and internal functions/types (`gt_record`, `Row`, `Outcome`, ...)
as a guard against accidental strict-mode bypass; Goose has no private fields,
so this is not a security sandbox. Test files cannot declare a `namespace` or
namespaced test functions. Namespace modules cannot be `std`, `os`, `json`,
`dictionary`, `goose_test_runner` or an imported package name. The `t` handle is
the only assertion entry; there is no bare `expect`.

The runner discovers modules from suite code. Add `import process;` for child
processes and `import testing;` for assertions. [Runner options](README.md)
include full-path filtering, replay, reports and approval.

Goose v2026.6 on Linux x86-64 requires Bash and GCC. Use
`let bytes = embed_file("data/input.txt");` for a literal path relative to
the declaring module. This embeds bytes at compile time. Use `read_fixture`
for runtime inputs.

## Assertions

```goose
import testing;
import std;

fn values(t: Test&) {
    t.each([[1, 2], [2, 4]]) { row => t.equal(row[0] * 2, row[1]); };
    t.each(3) { i => t.check(i >= 0 && i < 3); };
    t.compare("item", "it", "prefix") { text, part => starts_with(text, part) };
}
```

Use native Goose expressions for ordinary predicates. `check` records a boolean.
`equal` records both values. `compare` evaluates each operand once, passes
them to a statically compiled predicate and renders both on failure.
A reason is optional. Give `compare` a reason that describes the relation.
Reasons escape newlines and control bytes in diagnostics so suite text cannot
forge runner log lines; diagnostics truncate once at 4096 bytes.

| Task | Call |
| --- | --- |
| True, false, explicit failure | `t.check(ok)`, `t.check(!ok)`, `t.check(false, "reason")` |
| Empty, nonempty | `t.equal(xs.len, 0)`, `t.nonempty(xs, "reason")` |
| Strict order with evidence | `t.compare(a, b, "ascending") { x, y => x < y };` |
| Membership, exclusion | `t.contains(xs, x, "reason")`, `t.not_contains(xs, x, "reason")` |
| Prefix, suffix | `t.starts_with(s, part, "reason")`, `t.ends_with(s, part, "reason")` |
| Inclusive range | `t.between(value, low, high, "reason")` |
| Absent, present, borrow | `t.check(!opt)`, `t.equal(!opt, false)`, `let v .= t.require_some(opt);` |
| Numeric tolerance | `t.approx_equal(actual, expected, tolerance)`, `t.approx_close(actual, expected, tolerance, Approx.Relative, "reason")`, `Approx.Ulp` |
| Ordered, unordered, distinct values | `t.items_equal(a, b)`, `t.items_equal(a, b, Items.Multiset)`, `t.items_equal(a, b, Items.Set)` |
| Nondecreasing, no duplicates | `t.is_sorted(xs)`, `t.is_unique(xs)` |
| Bytes, JSON | `t.bytes_equal(a, b)`, `t.json_equal(a, b)` |

Set comparison ignores multiplicity. Multiset comparison preserves it.
Both and `is_unique` use pairwise equality for small tables. `approx_equal`
takes an absolute tolerance; `approx_close` also supports relative error
(`Approx.Relative`) and an ordered ULP distance (`Approx.Ulp`). NaN is rejected
everywhere; equal infinities pass approximate checks. JSON ignores
object order, respects array order, rejects duplicate keys and compares
number spellings exactly. `contains` and `not_contains` scan collections and
report the needle and collection; `nonempty` checks any value with `.len`;
`between` checks inclusive bounds. All four report runtime values and reasons.
Byte diagnostics give a zero-based offset, one-based line and byte column, and
bounded hex previews.

## Rows and outcomes

Groups are only file paths. `t.describe` and `t.context` are removed. Use the
namespace path and test function name for grouping.

Row labels have exactly one spelling: `t.it("name") { ... };`. The name must
be nonempty, cannot be numeric-only or contain newlines or brackets, and must be
unique within one test function. There is no `t.named`, `Key` or `t.context`
alias. `t.each(values) { value => ... };` makes table rows with zero-based local
and global numeric row IDs. A function with direct assertions reports
`path > test`; a function with `t.it` blocks reports `path > test > it name`.
Reports show underscores as spaces and always use that one display format.
Filters and failure history use the raw full path `namespace::test` and raw row
name: `gems/parse::handles_empty[empty_case]`. There is no short-name selector
and no `[=display]` selector. `t.done_row()` exits a checked row early.

- `t.count(Count.Assertions, 3)` and `t.count(Count.Cases, 2)` set exact totals.
  If any row is skipped or pending, the `Count.Assertions` expectation is not
  enforced for that function; `Count.Cases` is always enforced. Strict mode
  still rejects the skipped or pending row unless `--allow-skipped` is set.
- `t.omit(Omit.Skip, reason)` and `t.omit(Omit.Pending, reason)` require reasons.
  Strict mode rejects either unless explicitly allowed.
- `t.xfail(reason) { ... };` fails on an unexpected pass. Setup errors and
  framework misuse (missing binary, invalid range, bad fixture path, spawn
  failure) remain failures. Pass an expected check name third
  (`t.xfail(reason, site, "equal")`) to require that assertion kind. A matching
  failure marks the test pending and returns from the test immediately, so code
  after the `xfail` block does not run.

Helpers live in plain `.goose` modules and are imported by the test file. Use a
generic helper throughout the call chain. Forward one typed call site to
preserve the caller's line; omitting it reports the helper line. A file module
such as `util/check_name.goose` can define:

```goose
fn check_name<T>(t: T&, actual: u8[:], site: Site = Site { src_file(), src_line() }) {
    t.equal(actual, "Sword", "item name", site);
}
```

## Generated inputs

Use one generator per function and keep tables separate. Replay generated rows
with `--seed N --case I`. A stale case remains unresolved until it succeeds.

- `t.each(n, true) { i, r => ... };` supplies an index and deterministic RNG.
  Use `_` to ignore either. Assert on every iteration. `t.generated` is removed;
  the exact replacement is `use t.each(n, true) instead of t.generated`.
  Use `t.each(values) { value => ... };` for ordinary tables and
  `t.each(n) { i => ... };` for simple indexed rows.
- `t.property_int_pair(n, a_low, a_high, b_low, b_high)` supplies two integers.
  `t.property_bytes(n, alphabet, max_len)` supplies a byte string.
- `t.check_int(low, high) { x => predicate };` checks boundaries. For random
  trials pass `Sample.Random { n }` or `Sample.Random { n, budget }` third.
  Use `Sample.Monotone { n }` only for a predicate that changes from true
  to false once. It uses binary search. Integer bounds are inclusive.
- `check_int_pair`, `check_bytes` and `check_shrink` take a trailing boolean
  predicate. A custom shrinker returns the next candidate and a continue flag.
  See [tested examples](tests/feedback/properties.test.goose).

## Files and inputs

`temp_dir()` and `fixture(name, data)` share a directory per row or function.
Both accept a final scope. Use `Scratch.Fresh` for isolation or
`Scratch.At { root }` to share an explicit directory. Create nested directories
with `t.temp_dir("a/b", Scratch.At { root })`. Copy a fixture with
`t.fixture("copy", t.read_fixture("source"))`. Names must be relative.

- `path(Base.Repo)`, `path(Base.Suite)` and `path(Base.Fixtures)` resolve roots.
  Supply a relative path second to resolve a child. Fixtures default to the suite.
- Use `t.check(file_exists(path))` for a file and `t.check(is_dir(path))` for
  a directory. For either kind, test `file_exists(path) || is_dir(path)`.
- `file_bytes_equal` checks contents, `file_id_equal` compares device and inode,
  and `entries_equal` checks directory names in any order. `entry_names` returns
  NUL-separated names, preserving embedded newlines.
- `snapshot(actual, path)` compares bytes. Only `--approve` publishes changes.
- `binary("app")` resolves a configured executable. `env_or_skip(name, hint)`
  requires a nonempty variable. Add `EnvFormat.Lines` to pack nonempty lines
  with NUL separators. `raw_args()` returns arguments following `--`.

## Commands

```goose
import testing;
import process;

fn command(t: Test&) {
    let _, out, err = t.command(["/bin/echo", "ok"]);
    t.bytes_equal(out, "ok\\n");
    t.equal(err.len, 0);
    t.command(["/bin/sh", "-c", "echo bad >&2; exit 1"], ProcessOptions {}, Exit.Reject { "bad" });
}
```

`command` checks exit zero by default and returns status, stdout and stderr.
`Exit.Code { n }` requires a normal exit with that code. `Exit.Reject { hint, n }`
also requires empty stdout and the nonempty hint in stderr. Its code defaults
to 1. Both count once. `Exit.Raw` records no assertion. It exposes timeout
as -2, output overflow as -3 and signals as -128 minus the signal number.

`ProcessOptions` overlays the environment by default. `clear_environment: true`
replaces it. Ambient `GOOSE_TEST_*` and `GT_*` runner variables are removed from
children unless an explicit overlay sets them; other ambient variables are
inherited. An entry without `=` (`"NAME"`) unsets that variable, `"NAME="` sets
an empty value, and malformed names fail the test. Duplicate names use the last
entry. Diagnostics hide environment values, though argv and captured output may
contain sensitive text; control characters in previews are escaped. A bare
command name uses the child environment's `PATH` (default `/bin:/usr/bin`), not
the caller's `PATH`. `timeout_ms` is 1..86,400,000 and `limit` is 1..16 MiB per
stream. A spawn failure reports the OS error. Children run in their own process
group; a timeout or output overflow sends `SIGKILL` to that group without a
`SIGTERM` grace period, so a descendant that calls `setsid` can escape. `Exit.Raw`
records no assertion but still fails when a process cannot start.

`t.in_sandbox() { dir => ... };` scopes `dir.command`, `dir.fixture` and
`dir.link(source, dest, Link.Hard)` or `Link.Symbolic`. Links inside the sandbox
require sibling names. `t.preserve(path) { ... };` verifies unchanged contents
even on `done_row()`. `temp_dir` creates directories below the fixture root
without following symbolic links; `Scratch.At` roots must not be symlinks.
`read_fixture` and `path` require relative paths without `.` or `..` components.
`binary` requires a regular executable file.
