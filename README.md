# goose-test

A test runner and assertion library for Goose v2026.6. It targets Linux x86-64
and needs Bash and GCC.

## Setup

```sh
make setup
```

`make setup` downloads the Goose v2026.6 compiler into `.cache/goose`. You can
also set `GOOSE_BIN` to your own compiler, or set `GOOSE_WRAPPER` to a host
wrapper that supports `compiler-path`.

## Quick start

Run `goose-test --api` for a runnable test and the topic list. The core
is `check`, `equal`, `compare` and `each`. Ask for the signatures
you need with `--api rows` or `--api json_equal`. Use `--api example` for a
runnable CLI suite and `--api all` for the full index.

API 4 loads specialist methods automatically during discovery. Keep
`import testing;` and add `import process;` for process operations.
For direct Goose builds outside the runner, import the relevant modules
explicitly, for example `import testing.text;` after declaring the testing
package. See [API by task](API.md).

The project root is the directory that holds `goose-test.conf`, or the current
directory when there is no config.

Save this as `gems/math_checks.test.goose`:

```goose
import testing;

fn double(t: Test&) {
    t.each([[0, 0], [1, 2], [42, 84]]) { row => t.equal(row[0] + row[0], row[1]); };
}
```

Then run the launcher by path or from `PATH`:

```sh
goose-test                                  # native backend, whole project
goose-test 'gems/math_checks::double'       # filter by full path
goose-test 'gems/math_checks::double[2]'    # one row
goose-test --failed                         # only recorded failures
```

## Writing suites

Test files are only `*.test.goose`. Project discovery scans the whole project
recursively (skipping `.cache` and `.git`) for those files; `path=` in
`goose-test.conf` is rejected and test folders are not special.

The namespace of a test file is its path relative to the project root with
`.test.goose` removed: `gems/parse.test.goose` is `gems/parse`. Two files with
the same basename in different folders are allowed. A dot in the name stem is
rejected. A namespace cannot be `std`, `os`, `json`, `dictionary`,
`goose_test_runner` or an imported package name, and test files cannot declare
a `namespace` or namespaced test functions.

Every top-level `fn name(t: Test&)` in a test file is a test. There is no
`test_` prefix and there are no annotations. Plain `.goose` files are ordinary
helper modules: they must not contain `test_*` functions and cannot be
discovered as tests. A test file with no tests, or with any top-level function
that is not `fn name(t: Test&)`, fails discovery. Put helpers in `.goose`
modules and import them.

- `t.equal(actual, expected, "reason")` and the other assertions are listed in
  [API.md](API.md). Use `t.check(ok)` and `t.check(!ok)` for booleans.
  Specialized equality checks end in `_equal`, for example `t.json_equal(out, expected)`.
- Assertions need `Test&`; helpers forward a generic test reference such as
  `fn check_name<T>(t: T&, ...)`. The `t` handle is the only assertion entry;
  there is no bare `expect`.
- Groups are only paths: `t.describe` and `t.context` are removed. Use the
  namespace path and test function name for grouping; pass context values
  explicitly to `t.it` labels or `t.each`.
- Row labels are only `t.it("name") { ... };`. An `it` name must be nonempty,
  cannot be numeric-only or contain newlines or brackets, and must be unique
  within one test function. `t.each(values) { value => ... };` makes table
  rows. Generated rows use `t.each(n, true) { i, rng => ... };`. `t.generated`,
  `t.cases`, `t.named`, `Key` and `t.context` are removed.
- Filter by full path only: `gems/parse::handles_empty` for a test and
  `gems/parse::handles_empty[name]` for a named row. Numeric table rows use
  their zero-based row position, such as `[2]`. There is no short-name
  selector and no `[=display]` selector. `goose-test list SUITE --rows` prints
  raw row IDs.
- Reports always print `path > test > it` with underscores shown as spaces:
  `gems/parse > handles empty > empty input`. A function with direct
  assertions is shown as `path > test`; a function with `t.it` blocks is shown
  as `path > test > it name`. There is one report format and no display
  options. Filters, JSON replay and failure history use raw full paths and raw
  row names.
- `t.omit(Omit.Skip, "reason")` skips a case, `t.omit(Omit.Pending, "reason")`
  marks a pending one, and `t.xfail("reason") { ... };` marks a known
  assertion failure. Setup errors stay failures, and code after a matching
  pending `xfail` does not run.
- `import process;` adds `t.command` (exit zero by default) for child processes.
  The module names `process.goose` and `testing.goose` are reserved for the
  framework; local helper modules are imported by their relative package path.
- `t.fixture` and `t.temp_dir` provide test directories. Child processes do not
  inherit `GOOSE_TEST_*` or `GT_*` runner variables by default.
- `t.command` reads bare program names from the child environment's `PATH`.
  `ProcessOptions` supports `NAME` to unset a variable and caps `limit` at
  16 MiB.
- `t.raw_args()` returns the suite arguments after `--`.

Every test receives `t: Test&`. Use framework assertions so strict mode can
count each check.

Old or unknown forms fail at discovery or compile with the exact replacement,
for example `use t.it instead of t.named` or
`use t.each(n, true) instead of t.generated`. There are no aliases or shims.

## Prove a CLI regression

Build one native test artifact, then swap only the executable resolved by
`t.binary("app")`. Point `--check` to the assertion method and its line in the
suite. This optional command uses jq.

```sh
goose-test --api example >tests/agent.test.goose
line=$(grep -n 't.bytes_equal(' tests/agent.test.goose | cut -d: -f1)
goose-test regress tests/agent.test.goose --filter 'tests/agent::upper' \
  --binary app ./upper /bin/cat --check "bytes_equal:$line"
```

The good implementation must pass every trial. The bad implementation must run
the same case IDs and fail only at that assertion in every trial. Regress rejects
identical or byte-identical binaries, snapshots both executables to private
copies, and runs each trial in a fresh working directory with an ABBA order
(`--repeat N`, default 2). It rejects a proof if either binary, the built test
artifact, or the suite files change during the trials. A timeout (`--timeout SECONDS`),
setup error, unrelated assertion or passing bad implementation fails the command.
History is untouched. The confirmation lists both SHA-256 hashes and failed-case
counts. Generated properties compare by function name after case labels are
normalized.

## Configuration

Project mode (`goose-test` with no command) reads an optional `goose-test.conf`:

```ini
fixtures=tests/fixtures
binary.app=build/app
backend=native
jobs=auto
suite-jobs=2
timeout=300
retries=0
isolation=thread
profile.ci.backend=both
profile.ci.json=events.jsonl
```

Each line is `key=value`. Spaces around the key, `=`, value and line are ignored;
UTF-8 BOM, CRLF, blank lines and ` #` inline comments are accepted. Errors name
`goose-test.conf:LINE`. For single-value keys, later lines win, and flags
override the file. `path=` is no longer a setting: discovery always covers the
whole project for `*.test.goose`, and a `path=` line fails configuration
validation with a replacement message. `--profile ci` loads
`profile.ci.*` as a layer that overrides the base regardless of line order.
Keys in all profiles are validated.

The project root is the directory that holds `goose-test.conf`, or the current
directory when there is no config. Discovery scans the whole project
recursively for `*.test.goose`. Every test file must define at least one
top-level `fn name(t: Test&)` and no other top-level functions; empty, broken,
unparsable and broken-symlink files fail the run. Plain `.goose` helper modules
are scanned for forbidden `test_*` functions and near-miss test functions.
Reserved module names cannot be used for a namespace, and `namespace`
declarations and namespaced test functions are rejected. Project `--list`
validates selection values and rejects execution-only options; duplicate
entries are deduplicated.

`group.NAME=resource` makes suites that share a resource run one at a time.
`isolation` sets the unit for timeout and retries:

| Value | Unit | Concurrency |
| --- | --- | --- |
| `thread` (default) | suite per backend | `suite-jobs` × `jobs` |
| `suite` | suite per backend | `suite-jobs`, one worker each |
| `serial` | suite per backend | one at a time |
| `process` | native function and its rows | `jobs` processes |

Rows inside one function run serially with independent implicit scratch directories.
Use one generated property per test function and keep tables in separate functions.
This gives every generated case a unique function, seed and index. Unavailable
recorded cases stay unresolved and fail replay with a stale selection error.

## Commands

```sh
./goose-test run gems/math_checks.test.goose        # one backend (native by default)
./goose-test verify gems/math_checks.test.goose     # debug, then native
./goose-test verify-many tests/*.test.goose --jobs 2  # aggregate several suites
./goose-test check gems/math_checks.test.goose      # compile only
./goose-test list gems/math_checks.test.goose --rows # raw row IDs
./goose-test build gems/math_checks.test.goose      # print a standalone binary path
```

- `--both` runs debug and native in project mode.
- `--debug` or `--native` picks one backend.
- Strict and quiet are the defaults, including in standalone binaries. Each test, row
  and generated iteration must check something. Skips and pending outcomes fail.
  Use `--allow-skipped` to permit these outcomes while keeping assertion checks.
  `--permissive` (or `strict=false`) permits empty tests and mixed skips. A run
  with only skips or pending outcomes still exits 4 unless explicitly allowed.
  `--verbose` prints passes and timings. `--strict` overrides project configuration.
- `--json FILE` and `--junit FILE` write machine-readable reports. Report
  destinations are checked before tests run. With `--json -` stdout contains only
  JSONL and human output goes to stderr. JSON report names and JUnit testcase
  names use the display format `path > test > it`; replay arguments use raw full
  selectors. Assertion failures include `backend`, `file`, `line`, `check` and a
  replay argument array. Comparisons can include bounded values and a JSON path
  or byte offset. Replay uses the original project profile or suite arguments
  and never enables snapshot approval. Summary `selected` and `executed` count
  functions per backend, `iterations` counts cases, and `stale` counts
  unresolved case selections. A backend that times out or fails before
  producing results writes a synthetic suite error event, summary and JUnit
  testcase instead of leaving missing or stale reports. A hard crash (`exit`,
  abort) in a single-suite run is re-run per function so surviving tests keep
  their results and the crashing function reports `CRASH`.
- `verify` runs both backends even after a debug runtime crash or timeout and
  prints `[verify] DIVERGENCE: debug exit X, native exit Y` when results differ.
  Shared discovery or compile failures (exit 3) report once.
- `--failed` reruns recorded failures. After `verify`, project `--both` and
  `verify-many`, a failure from either backend stays recorded until all backends
  that failed it pass it. With no explicit backend, replay selects the recorded
  backends. A targeted pass clears history only for that backend. A complete
  unfiltered run (without `--fail-fast`, row/case selection or an explicit seed)
  also drops stale recorded IDs for that backend, such as renamed rows or
  functions. `run --approve` and `verify --approve` update snapshots and write one
  approval log entry per update. A failing run cannot approve snapshots.
  Verification stages all candidates and checks agreement across backends before
  publishing. Suite code cannot name runner state fields (`assertions`, `strict`,
  `rows`, ...) or framework internals (`gt_record`, `Row`, `Outcome`, ...):
  discovery rejects them before compiling so strict counting cannot be rewritten.
- Plain `list SUITE` reads the scanner index without compiling; suites with local
  imports or `extern` declarations use the compiled path. `list SUITE --rows`
  still executes the native suite.
- `--jobs N`, `--suite-jobs N`, `--timeout SECONDS` and `--retries N` set limits.
  Failures and timeouts are retried up to `--retries N`; a pass after a retry
  prints `FLAKY passed after N retries`, adds `"flaky":true` to the JSON
  summary and adds `flaky=N` to the aggregate line when nonzero.
- `--isolation thread|suite|serial|process` overrides the config.
- An empty function filter or `list --rows` selection is a usage error (exit 2)
  with no matching-tests or `no rows matched` message. `verify-many --filter`
  skips suites with no matching functions (and fails with exit 2 if none match).
  Filters require the full path `namespace::test`; a short-name selector or
  `[=display]` is rejected. `--fail-fast` stops scheduling new suites after a
  failure.

Exit codes: 0 pass, 1 test failure, 2 usage or selection error, 3 compile or
link failure, 4 only skips or pending results, 124 or 137 timeout or forced
kill. A single-suite hard crash is attributed per function and exits 1; a
suite exiting 137 is reported as a timeout with its reports.

## Edit and replay

Use `--debug` during edits, then `--both` to verify with both compilers.
For an exact `namespace::test` selector, discovery opens only the matching
suite. Native runs resolve imports, embedded bytes and C packages on each build.
The standard GCC adapter compiles the generated test unit with
`-O1 -fipa-cp` to reduce edit latency. It caches the preprocessed unit’s
object and relinks the current runtime and package objects. Custom commands
fall back to the original compiler. Set `GOOSE_CC=cc` for stock Goose flags.

For repeated execution of a fixed test revision, `goose-test build SUITE.test.goose`
prints a binary path. Use `"$bin" --exact namespace::test` for pure tests.
Rebuild after editing inputs. The launcher manages scratch directories, project
configuration, timeouts, reports and failure history.

## Evaluate agent-written tests

Run `bash benchmarks/agent.sh` for the reference suite, or pass a candidate
Goose source file. The scorer uses jq. It runs the suite in debug mode against
two implementations, checks the failure sites and replays each failing function.
It reports source size, JSONL size and time for the first two runs.
See the [task contract](docs/plan.md#agent-evaluation) for candidate tests.

## More

- [API.md](API.md): assertions, rows, generated inputs, fixtures, processes and helpers.
- `examples/`: small working suites.
- `make bench` measures assertions, runner scaling and build times.
  Run `bash tools/benchmark.sh` for row and function scheduling.
- [docs/plan.md](docs/plan.md): design notes, properties and shrinking helpers,
  report formats and measurements.
- `goose-test COMMAND --help` prints the options for one command.
