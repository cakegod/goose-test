# goose-test

A test runner and assertion library for Goose v2026.6. It targets Linux x86-64
and needs Bash and GCC.

## Setup

```sh
make setup
```

`make setup` downloads the Goose v2026.6 compiler into `.cache/goose`. You can
also set `GOOSE_BIN` to your own compiler, or set `GOOSE_WRAPPER` to a host
wrapper that supports `compiler-path`. Run the launcher from your project root.

## Quick start

Run `goose-test --api` for a runnable test and the topic list. The core
is `check`, `equal`, `compare` and `each`. Ask for the signatures
you need with `--api files` or `--api json_equal`. Use `--api example` for a
runnable CLI suite and `--api all` for the full index.

API 4 loads specialist methods automatically during discovery. Keep
`import testing;` and add `import process;` for process operations.
For direct Goose builds outside the runner, import the relevant modules
explicitly, for example `import testing.text;` after declaring the testing
package. See [API by task](API.md).


Save this as `tests/math_checks.goose`:

```goose
import testing;

fn test_double(t: Test&) {
    t.each([[0, 0], [1, 2], [42, 84]]) { row => t.equal(row[0] + row[0], row[1]); };
}
```

Then run the launcher by path or from `PATH`:

```sh
goose-test                              # native backend, tests/*.goose
goose-test double                       # filter by function name
goose-test 'math_checks::test_double[2]' # one row
goose-test --failed                     # only recorded failures
```

## Writing suites

Use a Goose identifier as the file name. Top-level `test_*` functions run
automatically; no `main` is needed.

- `t.equal(actual, expected, "reason")` and the other assertions are listed in
  [API.md](API.md). Use `t.check(ok)` and `t.check(!ok)` for booleans.
  Specialized equality checks end in `_equal`, for example `t.json_equal(out, expected)`.
- Assertions need `Test&`. A helper that checks values must take a generic test
  type: `fn helper<T>(t: T&) { t.check(true); }`.
- `t.each(values)`, `t.each(n)` and `t.named(label)` make rows. Filter one row with
  `--filter 'suite::function[id]'` for an encoded ID or `--filter 'suite::function[=display label]'` for a display label. `goose-test list SUITE --rows` prints
  row IDs.
- `t.omit(Omit.Skip, "reason")` skips a case, `t.omit(Omit.Pending, "reason")` marks a pending one,
  and `t.xfail("reason") { ... };` marks a known assertion failure. Setup errors
  stay failures, and code after a matching pending `xfail` does not run.
- `import process;` adds `t.command` (exit zero by default) for child processes.
  Suites named `process.goose` or `testing.goose` and sibling files with those
  names work with short imports.
- `t.fixture` and `t.temp_dir` provide test directories. Child processes do not
  inherit `GOOSE_TEST_*` or `GT_*` runner variables by default.
- `t.command` reads bare program names from the child environment's `PATH`.
  `ProcessOptions` supports `NAME` to unset a variable and caps `limit` at 16 MiB.
- `t.raw_args()` returns the suite arguments after `--`.

Every test receives `t: Test&`. Use framework assertions so strict mode can count each check.

## Prove a CLI regression

Build one native test artifact, then swap only the executable resolved by
`t.binary("app")`. Point `--check` to the assertion method and its line in the
suite. This optional command uses jq.

```sh
goose-test --api example >tests/agent.goose
line=$(grep -n 't.bytes_equal(' tests/agent.goose | cut -d: -f1)
goose-test regress tests/agent.goose --filter agent::test_upper \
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
path=tests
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
override the file. Repeated `path=` lines add more test folders. `--profile ci`
loads `profile.ci.*` as a layer that overrides the base regardless of line order;
a profile `path=` replaces base paths. Keys in all profiles are validated.

Use `path` to list relative test folders (not recursive). Folder names allow
letters, digits, `_`, `-` and `/`; `.`, `..`, dots and spaces are rejected.
Leading `./` and trailing `/` are normalized. Every `.goose` file in a test
folder must define at least one `test_*` function; empty, broken, unparsable
and broken-symlink files fail the run, and near-miss `Test&` functions warn.
Suite module names cannot be `std`, `os`, `json`, `dictionary`,
`goose_test_runner` or an imported package name; `namespace` declarations are
rejected. Project `--list` validates selection values and rejects execution-only
options; duplicate paths are deduplicated.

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
./goose-test run tests/math_checks.goose        # one backend (native by default)
./goose-test verify tests/math_checks.goose     # debug, then native
./goose-test verify-many tests/*.goose --jobs 2  # aggregate several suites
./goose-test check tests/math_checks.goose      # compile only
./goose-test list tests/math_checks.goose       # list functions from the scanner index
./goose-test build tests/math_checks.goose      # print a standalone binary path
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
  JSONL and human output goes to stderr. Assertion failures include `backend`,
  `file`, `line`, `check` and a replay argument array. Comparisons can include
  bounded values and a JSON path or byte offset. Replay uses the original
  project profile or suite arguments and never enables snapshot approval.
  Summary `selected` and `executed` count functions per backend, `iterations`
  counts cases, and `stale` counts unresolved case selections.
  A backend that times out or fails
  before producing results writes a synthetic suite error event, summary and
  JUnit testcase instead of leaving missing or stale reports. A hard crash
  (`exit`, abort) in a single-suite run is re-run per function so surviving
  tests keep their results and the crashing function reports `CRASH`.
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
  approval log entry per update. A failing run cannot approve snapshots. Verification
  stages all candidates and checks agreement across backends before publishing.
  Suite code cannot name runner state fields (`assertions`, `strict`, `rows`, ...)
  or framework internals (`gt_record`, `Row`, `Outcome`, ...): discovery rejects
  them before compiling so strict counting cannot be rewritten.
- Plain `list SUITE` reads the scanner index without compiling; suites with local
  imports or `extern` declarations use the compiled path. `list --rows` still
  runs the suite.
- `--jobs N`, `--suite-jobs N`, `--timeout SECONDS` and `--retries N` set limits.
  Failures and timeouts are retried up to `--retries N`; a pass after a retry
  prints `FLAKY passed after N retries`, adds `"flaky":true` to the JSON
  summary and adds `flaky=N` to the aggregate line when nonzero.
- `--isolation thread|suite|serial|process` overrides the config.
- An empty function filter or `list --rows` selection is a usage error (exit 2)
  with no matching-tests or `no rows matched` message. `verify-many --filter`
  skips suites with no matching functions (and fails with exit 2 if none match).
  `--fail-fast` stops scheduling new suites after a failure.

Exit codes: 0 pass, 1 test failure, 2 usage or selection error, 3 compile or
link failure, 4 only skips or pending results, 124 or 137 timeout or forced
kill. A single-suite hard crash is attributed per function and exits 1; a
suite exiting 137 is reported as a timeout with its reports.

## Edit and replay

Use `--debug` during edits, then `--both` to verify with both compilers.
For an exact `module::test_name` selector, discovery opens only the matching module.
Native runs resolve imports, embedded bytes and C packages on each build.
The standard GCC adapter compiles the generated test unit with
`-O1 -fipa-cp` to reduce edit latency. It caches the preprocessed unit’s
object and relinks the current runtime and package objects. Custom commands
fall back to the original compiler. Set `GOOSE_CC=cc` for stock Goose flags.

For repeated execution of a fixed test revision, `goose-test build SUITE.goose`
prints a binary path. Use `"$bin" --exact module::test_name` for pure tests.
Rebuild after editing inputs. The launcher manages scratch directories, project
configuration, timeouts, reports and failure history.

## Evaluate agent-written tests

Run `bash benchmarks/agent.sh` for the reference suite, or pass a candidate
Goose source file. The scorer uses jq. It runs the suite in debug mode against
two implementations, checks the failure sites and replays each failing function.
It reports source size, JSONL size and time for the first two runs.
See the [task contract](docs/plan.md#agent-evaluation) for candidate tests.

## More

- [API.md](API.md): assertions, fixtures, processes and helpers.
- `examples/`: small working suites.
- `make bench` measures assertions, runner scaling and build times. Run `bash tools/benchmark.sh` for row and function scheduling.
- [docs/plan.md](docs/plan.md): design notes, properties and shrinking helpers,
  report formats and measurements.
- `goose-test COMMAND --help` prints the options for one command.
