# goose-test

A test runner and assertion library for Goose v2026.6 on Linux x86-64. It uses
Bash, GCC, glibc, GNU coreutils/findutils, `flock` and Linux 5.3+ (`pidfd_open`).
It has no Python dependencies.

Run `make setup` to download the compiler, or set `GOOSE_BIN` to a v2026.6
compiler. `GOOSE_WRAPPER` can point to a host wrapper instead, provided it
supports `compiler-path`. Run the runner from your project root.

## Quick start

Save this as `tests/math_checks.goose`:

```goose
import testing;

fn test_double(t: Test&) {
    t.each([0, 1, 42]) { n => t.equal(n + n, 2 * n); };
}
```

Run it with the launcher by path or from `PATH`. The launcher finds tests in
`tests/` and needs no configuration, registration or project imports.

```sh
goose-test                              # native backend, tests/*.goose
goose-test --list --format json         # list functions without running tests
goose-test double --both                # filter by a part of suite::function
goose-test 'math_checks::test_double[2]' # one exact row
goose-test --failed                     # only recorded failures
goose-test --isolation process --jobs 4 --timeout 10 --retries 1
```

The harness provides `import testing;` and, when a suite needs processes,
`import process;`. The files in `examples/` and `tests/` show working suites.

`Test&` gives detailed assertions, rows and fixtures. A plain
`fn test_x() { assert(true); }` also runs, but built-in asserts are not counted.
With `--strict`, a test with no framework assertions fails. Use process
isolation for code that can crash or call `exit`. On an assertion failure the
runner prints the matching source line from the suite when it can find it (up to
240 bytes). It prints the line as written. Macros are not expanded and
expressions are not evaluated.

## Project configuration

Project mode (`goose-test` with no command) reads an optional `goose-test.conf`.
Each line is a literal `key=value`. The file has no quoting or substitution.
Lines that start with `#` are comments. Defaults come first. Later lines win, and
command line options override file settings. Use `--profile NAME` to load
`profile.NAME.*` settings.

```ini
path=tests
fixtures=tests/fixtures
binary.app=build/app
group.integration=database
group.migrations=database
backend=native
jobs=auto
suite-jobs=2
timeout=300
retries=0
isolation=thread
profile.ci.backend=both
profile.ci.strict=true
profile.ci.json=events.jsonl
profile.ci.junit=results.xml
```

- `path` may repeat. Directories are relative and are not searched recursively.
- Suite module names must be unique. Files with only helpers are ignored.
- `group.SUITE=name` serializes suites that share a resource (for example a
  database) using a project-local lock.
- Reports replace the named files.

`--list` reports functions. It does not execute tests. Compilation still checks
the signatures. The explicit commands (`run`, `build`, `list`, `check`,
`verify`, `verify-many`) do not read the project config.

### Isolation

| Value | Work unit for timeout and retries | Concurrency |
| --- | --- | --- |
| `thread` (default) | suite per backend | `suite-jobs` suites × `jobs` native workers |
| `suite` | suite per backend | `suite-jobs` suites, one worker each |
| `serial` | suite per backend | one at a time |
| `process` | native function and all its rows | `jobs` processes |

`jobs` and `suite-jobs` default to 1. Debug runs are serial inside a suite.
`process` builds a suite once, then runs each function in its own process with
private scratch space. Rows inside one function always run serially.

A child that exits early is a `CRASH`. A deadline expiry is a `TIMEOUT`. Both
count as failures in reports and in replay history. `timeout` limits each
backend run, in seconds. It does not limit builds. `--retries N` retries failed
or timed out work up to N more times. Only the final attempt enters the reports.

## Explicit commands

```sh
./goose-test list examples/basic.goose
./goose-test list tests/feedback/labels.goose --rows
./goose-test check examples/basic.goose
./goose-test run examples/basic.goose --debug --filter bits --seed 76 --case 0
./goose-test verify examples/commands.goose --jobs 2
./goose-test verify-many tests/feedback/counts.goose tests/feedback/labels.goose --jobs 2 --quiet
./goose-test run examples/basic.goose --json .cache/goose/events.jsonl --junit .cache/goose/results.xml
```

- `check` compiles the debug frontend and builds/links the native binary. It does
  not run tests. A missing C header or symbol exits with code 3.
- `run` runs one backend. It defaults to native with one worker.
- `verify` runs debug, then native. Output lines are labeled `[debug]` and
  `[native]`. Reports keep both backends.
- `verify-many` runs several suites through both backends and keeps one report
  boundary per suite. It prints one aggregate line. `--suite-jobs N` runs up to
  N suites at once and merges results in input order.
- `list` finds test functions lexically. `list --rows` executes suite code, so it
  can start processes and write files. `--list --filter TEXT` limits the output.
- `--quiet` hides PASS lines but keeps skips and failures. `--timings` shows
  durations.
- `--failed` retries failures recorded in `.cache/goose/history/<suite>.failed`.
  A partial run keeps unselected failures.
- Do not run two copies of one suite at the same time if you use failure history.

### Compiled test binary

```sh
bin=$(goose-test build tests/math_checks.goose)
"$bin" --list
"$bin" --list --format json
"$bin" --exact math_checks::test_double
"$bin"
```

`build` prints the path of a content-addressed native executable in
`.cache/goose`. Rebuild after editing; direct execution does not check freshness.
JSON discovery returns `version: 1` and a `tests` array of `{name, source}`
objects (`suite` replaces `source` in project mode). A direct binary does not
read project config, supervise crashes, enforce deadlines or update replay
history. Other runners must set `GOOSE_TEST_TMP` to a fresh directory they clean
up, and may set `GOOSE_TEST_SOURCE_DIR`, `GOOSE_TEST_SOURCE_FILE`,
`GOOSE_TEST_BINARY_NAME` and `GOOSE_TEST_FIXTURES`.

## Writing suites

Use a module filename that is a valid Goose identifier. Do not use `std`, `os`,
`json` or `goose_test_runner`; the generated harness reserves those names.
Top-level `test_*` declarations are called directly. No `main` is needed.
Plain relative package imports work. Generated code goes under `.cache/goose`.

```goose
import testing;
fn test_double(t: Test&) {
    t.cases(10) { i => t.equal(i + i, 2 * i, "doubling"); };
}
```

A helper that calls an assertion must be generic in the test type:
`fn helper<T>(t: T&) { t.truth(true); }`. A helper parameter typed `Test&` is
rejected during discovery, with the file and line in the error.

Avoid suite-local helpers that overload public framework names with the same
arguments. Rename them, for example to `assert_ordered`, `dir_entries` or
`project_root` instead of `less`, `entries` or `repo_root`.

### Assertions

Assertions take an optional trailing `reason`. Old positional `(file, line)`
overloads still work for existing suites. Each failure names the test, row
label, source file, line, expected value, actual value and reason. Byte and file
comparisons show the first difference and a bounded hex window. Process failures
also show argv, cwd, env mode, stdout and stderr.

Built-in checks include:

```
truth, equal, not_equal, approx, less, greater, in_range, contains, excludes,
starts_with, ends_with, empty, nonempty, exists, absent, bytes_equal, json_equal,
file_equal, unchanged, same_file, contains_item, excludes_item, is_false, is_some,
is_none, require_some, file_exists, dir_exists, same_items, same_set, sorted,
unique, same_multiset, expect_entries, fail, skip, pending, xfail,
expect_assertions, expect_cases
```

`t.fail(reason)` counts an assertion only when it is reached. For a guard, prefer
`t.truth(ok, reason)`.

A bare `return` inside a `named`, `cases`, `context` or `generated` callback
fails with `incomplete callback: bare return escaped row '<label>'`. Use
`t.skip(reason)` to leave a case unrun or `t.done_row()` to end a row early on
purpose. `t.pending(reason)` records a pending result. `t.xfail(reason) { ... };`
turns a failing expectation into a pending result and an unexpected pass into an
XPASS failure. Pending results never count as passed. Reports list them
separately.

## Rows and filtering

- `t.named(label) { ... };` accepts display labels with spaces and punctuation.
  Runner IDs are percent-encoded printable forms. Failure messages keep the
  display label.
- Duplicate labels in one test get unique IDs: `dup`, `dup#2`, and so on.
  `list --rows` prints the canonical IDs.
- `t.named_id(id, label)` sets an explicit ID.
- `t.cases(n) { i => ... };` numbers rows from 1 in the filter. Multiple tables
  in one test share a global `--case` number, while the callback receives the
  local offset `0..n-1`.
- `t.each_case(items)` and `t.each_case_named` pass typed values.

`--filter test` matches a function name substring. Use
`--filter 'suite::test_name[id]'` for one exact row from `list --rows`. Named
decimal labels use `@` (`[@1]`); `[1]` selects a numeric row. `[dup]` matches
only the first row, `[=dup]` selects all rows labeled `dup`, and `[Ice Nova]` is
shorthand for `[=Ice Nova]`. `[seed=12,case=1]` replays one generated input.

Rows in one function share state and run serially. Workers run functions in
parallel. Split large independent tables into separate `test_*` functions and
use native `--jobs`. `tools/benchmark.sh` measures that pattern.

## Fixtures and snapshots

`import testing` provides directory and file helpers. `t.temp_dir()` reuses one
directory per test. `t.sandbox()` makes a new directory for each call. `verify`
uses a fresh directory for each backend.

- `write_fixture(root, relative, data)` writes a file and creates parent
  directories. It does not follow symlinks below `root` and replaces files
  atomically. Use it only for trusted tests. It does not protect against
  untrusted input.
- `make_fixture_dir(root, relative)` creates an empty directory tree.
- `fixture(root, relative, data)` writes a file and returns its path.
- `copy_fixture(relative, root, destination)`, `read_fixture(relative)` and
  `fixture_path(relative)` resolve `relative` from the suite's source directory.
  `suite_root()` returns that directory. `repo_root()` and `repo_path(relative)`
  resolve from `GOOSE_TEST_REPO` or the wrapper's repository root.
- `embed_fixture(relative)` reads a file from the suite directory at runtime.
- `entries(root)`, `entry_names(root)` and `expect_entries(root, names)` list or
  compare immediate entries, including empty directories.
- `symlink_path(target, link)` and `hardlink_path(target, link)` create links and
  return the link path. `same_file(left, right)` checks device and inode.
- Scoped sandbox helpers: `in_sandbox`, `put_fixture`, `link`, `preserve`,
  `entries`, `expect_files`. `examples/helpers.goose` shows them.

`embed_file` is a Goose compile-time intrinsic. It needs a string literal, or a
`let`/`const` global initialized with one, and resolves relative to the source
file that calls it. A helper cannot take a path argument and forward it to
`embed_file`; the compiler reports `embed_file takes a string literal, or a let
or const global initialized with one`. To ship embedded bytes in a binary, write
the call in the suite itself. `embed_fixture` does a runtime read instead.

`t.snapshot(actual, path, reason)` compares bytes. Without approval it never
writes. A missing file fails and shows the expected path and actual size. A
changed file shows the first difference and hex windows. `--approve` on `run` or
`verify` creates or atomically replaces the file, prints the diff with
`SNAPSHOT CREATED` or `SNAPSHOT UPDATED`, counts `approved`, and records the path
in `.cache/goose/history/<suite>.approved` through the wrapper.

## Properties and shrinking

`--seed N` fixes generation. Output reports `--seed` and a summary `seed=N`.
`property(n) { r => ... };` provides `rng` and `rand_u64`.
`property_pair(n, a_low, a_high, b_low, b_high)` supplies two bounded integers
with context keys `a` and `b`. Property iterations count as iterations and
assertions. A failing property stops at the first failure, and `--failed`
replays recorded seed/case failures. Messages show the seed (`--seed S --case I`
or `--seed S:`). The same seed and selection always produce the same input.

Shrinking helpers:

- `integer_property(n, upper)` shrinks nonnegative integers by binary search.
  Use it only for monotone predicates.
- `check_int_boundaries(low, high)` runs boundaries: `low`, `low+1`, `-1`, `0`,
  `1`, `high-1`, `high`, limited to the range.
- `check_int_range(n, low, high, budget = 4096)` finds a counterexample and
  shrinks it toward `low`. If the range fits the budget it scans exhaustively
  and returns the smallest failing value, so non-monotone predicates still get
  a minimal case. Larger ranges halve.
- `check_int_pair(n, a_low, a_high, b_low, b_high, budget = 4096)` shrinks two
  variables. Small domains get the lexicographically smallest failing pair.
- `check_bytes(input, budget)` and `check_string(input, budget)` remove chunks,
  then bytes. Reports show original size, minimal size and the bytes.
- `property_bytes(n, alphabet, max_len)` generates byte strings of length
  `0..max_len` from `alphabet`. Pair it with `check_bytes` to shrink a failure.
- `check_shrink(input, budget = 256)` takes a custom shrinker
  `Shrink(value) -> Value, bool` before the predicate. It walks only failing
  candidates, within the budget, and reports the seed, input and shrunk value.
  The shrinker returns the next candidate and whether to continue:

```goose
fn toward_zero(n: i64) -> i64, bool {
    if n == 0 { return 0, false; }
    return n - 1, true;
}
// t.check_shrink(9, 20, toward_zero) { n => n != 9 && n != 4 };
```

## Processes

`import process from "../process";` adds `t.command`, `t.capture`, `t.run`,
`t.expect` and sandbox helpers.

- `t.command(argv, input = "", cwd = "", timeout_ms = 10000, limit = 65536,
  environment = [])` keeps the legacy `128+signal` status and returns
  `(status, stdout, stderr)`.
- `t.expect(argv)` or `t.expect(argv, opts, expected = 0, reason = "")` returns
  `(stdout, stderr)` and rejects signaled children, even when `expected` is 143.
  `t.capture` and `t.run` report signals as `-128-signal`. They return -2 for a
  timeout and -3 for output overflow. The runner does not start a shell.
- `ProcessOptions` has `input`, `cwd`, `timeout_ms`, `limit`, `environment` and
  `clear_environment`. Environment entries overlay the inherited environment.
  `clear_environment: true` replaces it, even with no entries. The legacy
  commands replace only for nonempty entries. Diagnostics print variable names,
  never values.
- Failures include full quoted argv, cwd, env mode, stdout and stderr sizes and
  content, with an explicit `(0 bytes)` marker. Long output keeps a bounded head
  and tail with `... [N bytes omitted] ...`; it is never silently cut.
- `--keep-failed` keeps failed scratch directories. The failure prints
  `preserved scratch: <path>` and the wrapper prints `Preserved fixtures: <path>`.
- `t.raw_args()` returns the suite arguments after `--`, and `t.first_raw_arg()`
  returns the first or an empty string. The runner exports
  `GOOSE_TEST_SUITE_ARGC`, so `raw_args` uses the trailing count and does not
  depend on the runner's fixed argument layout.

## Runner controls, reports and exit codes

- `--timeout N` is a per-backend deadline in seconds (default 300). Debug runs
  include TinyCC startup. Commands reserve 100 ms for group cleanup. Processes
  that leave the process group on purpose are not contained.
- `--fail-fast` uses one worker. `--strict` rejects skips, pending outcomes and
  tests, rows or iterations with no framework checks. Declare
  `expect_assertions(n)` and `expect_cases(n)` at the start of the test; they are
  checked on full runs only.
- `--allow-skipped` lets a run with only skips or pending outcomes exit 0.
  Without it, such a run exits 4 and prints `UNRUN: no passing outcomes`.
  `--fail-on-skipped` exits 1 when any skip or pending outcome exists.
- Exit codes: 0 pass, 1 test failure or fail-on-skipped, 2 usage or report
  configuration error, 3 compile/link/check failure, 4 unrun (only skips or
  pending), 124/137 timeout or forced kill.
- `--approve` enables snapshot creation and updates.

JSONL has one object per emitted outcome with `name`, `label`, `status`
(`pass`, `fail`, `skip`, `pending`), `iterations`, `ns` and `message`. Each backend
ends with `{"type":"summary",...}` listing `passed`, `failed`, `skipped`,
`pending`, `approved`, `functions`, `iterations`, `assertions`, `seed`, `suite`
and `label`. JUnit has one `<testcase>` per outcome and a `<testsuite>` with the
same counts plus `functions`, `iterations`, `assertions`, `suite` and `label`.
`verify` writes both backends into one JSONL and wraps JUnit in `<testsuites>`.
`verify-many` writes reports in requested suite order and prints one `aggregate:`
line. If a backend fails before running (compile, preflight or timeout), the
report gets a labeled failed boundary, one failure, a summary JSON line and a
JUnit testcase, so totals still match.

Counts: `functions` is the number of `test_*` functions and matches `list` lines.
`passed + failed + skipped + pending` matches `list --rows` lines. `iterations`
counts row, check and property iterations. Row outcomes also count as
iterations; property iterations are counted but not emitted as passed rows.
`assertions` counts framework checks, including explicit `t.fail`.

## Development

`make test` checks formatting and compilation, then runs `tests/check.sh`,
`portable.sh`, `hostile.sh`, `cache.sh` and `feedback.sh`. `feedback.sh` covers
the framework regression cases. `make bench` runs the assertion microbenchmark
and `benchmarks/runner.sh`. Benchmarks are not part of `make test`. Use
`BENCH_RUNS=1` for a quick pass, and `BENCH_PROJECT=<checkout>` to include a
downstream project suite.

Cache behavior: the scanner is cached by toolchain and source content. Native
builds relink dependencies, and the default Linux `cc` path reuses only the
compiled object when the preprocessed program is unchanged. Set `GOOSE_CC` or
`GOOSE_TEST_CACHE=0` to bypass that object cache. Delete `.cache/goose/gt-*` and
`.cache/goose/discover-*` after changing the system toolchain. Never share a
writable compiler cache with untrusted builds.

Design limits: rows in one test share state and run serially. Goose function
values exist only at compile time, so custom shrinking uses compile-time
callbacks (`check_shrink`, `property_bytes`) instead of stored functions. The
runner and process support target Linux/POSIX x86-64.

See [API.md](API.md) for the suite API and [docs/plan.md](docs/plan.md) for the
design and measurements.
