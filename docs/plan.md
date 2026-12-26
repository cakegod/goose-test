# goose-test: implementation and verification plan

Target Goose v2026.6 first. Keep a reusable standalone project. A plain clone
must work without sibling checkouts, Python, submodules or a globally installed
Goose. Pin and verify the compiler; respect GOOSE_BIN. Keep all generated code,
binaries, caches and benchmark artifacts in `.cache/goose`. The README states
what ships today; this document records the implementation status, design
boundaries and measurements. `tests/feedback.sh` names the completed fixes.

## Design constraints

Aim for the success path of handwritten code. Use direct calls, static generic
specialization and scoped data stacks, not reflection, boxed test objects, mutable
global fixture registries or per-assertion logging. No runtime source parsing.
Separate compact immutable metadata from outcomes. Use stable references inside
one ownership scope, never across worker boundaries. Build variable-size failures
at the destination, format only on failure, and keep passing records small. Use
flat typed messages, including inline variable-size variants where beneficial.
Do not treat language benchmark claims as framework measurements.

## Discovery and naming

Test files are only `*.test.goose`. Project discovery scans the whole project
recursively and ignores `.cache` and `.git`; `path=` is rejected and test
folders are not special. The project root is the directory that holds
`goose-test.conf`, or the current directory when there is no config. A test
file's namespace is its path relative to the project root with `.test.goose`
removed, for example `gems/parse.test.goose` is `gems/parse`. Same basenames in
different folders are allowed. A dot in the name stem is rejected, and namespace
or package names cannot be `std`, `os`, `json`, `dictionary`,
`goose_test_runner` or an imported package name.

Inside a test file every top-level `fn name(t: Test&)` is a test. There is no
`test_` prefix and there are no annotations; underscores show as spaces in
reports. Plain `.goose` files are helper modules and must not contain `test_*`
functions. A `.test.goose` file with no test, a helper function, or a broken or
unparsable body fails discovery. Helpers live in `.goose` modules and are
imported. `namespace` declarations and namespaced test functions are rejected.

There is one way to write each part of a test. Groups are only paths:
`t.describe` and `t.context` are removed. Row labels are only
`t.it("name") { ... };`; `t.named` is removed with the exact replacement
`use t.it instead of t.named`. Table and generated rows use only `t.each`:
tables use `t.each(values) { value => ... }`, and generated rows use
`t.each(n, true) { i, rng => ... }`. `t.cases` and `t.generated` are removed
with exact replacements. Property testing (`t.property_int_pair`,
`t.property_bytes`, `check_shrink` and the `check_*` shrink helpers) stays.
An `it` name must be nonempty, nonnumeric and bracket-free, and unique within a
function. Explicit row keys (`Key`) are removed.

Reports always print `path > test > it` with underscores as spaces. A function
with direct assertions is `path > test`; a function with `t.it` blocks is
`path > test > it name`. There is no display option. Filters, JSON replay and
failure history use the raw full path `namespace::test` and raw row name in
`[name]`; short-name selectors and `[=display]` selectors are rejected. The `t`
handle remains the only assertion entry; there is no bare `expect`.

Old or unknown forms fail at discovery or compile with the exact replacement
rather than compiling through aliases or shims. The scanner keeps one static
scan cached by content and shares one scan across project mode and the runner.

## Delivery order

1. **Discovery and assertions.** A Goose tool discovers explicitly named functions,
   rejects unsupported declarations, emits ordinary calls in stable order into a
   generated harness, then lets the compiler check signatures. Partition by suite
   to avoid giant C units. Support equality, booleans, containment, absence and explicit
   failures. Non-local returns through a statically visible execution boundary
   restore stacks and run `defer`; test nested failures and teardown. No formatting
   on pass. Validate comments, strings, duplicate names, empty selections and
   nonzero exit on failure. Discovery and execution require a single `Test&` parameter.
2. **Runner UX.** Namespaced full-path test IDs, `t.it` row labels, indexed
   parameter ranges, list, filter and exact selection. Do not initialize unrelated
   fixtures. Print expected/actual, source file, line, expression where available,
   reproduction command, grouped totals and skips. Explicit skip reasons,
   last-failure reruns, stable ordering and cached builds. Record parameter cases
   separately from property iterations. Provide `run`, `list`, `verify`,
   `verify-many` and `--failed`.
3. **Fixtures and processes.** Construct fixtures in lexical scopes, pass expensive
   immutable inputs by reference within a suite or worker, scope mutable data per
   case. Supervisor owns scratch directories and removes them even after failure.
   Use argv, stdin, captured separate stdout/stderr, per-child cwd/environment,
   offline defaults, limits, timeout and process-group termination. Test empty and
   quoted arguments, Unicode, binary output, simultaneous large streams, exits,
   signals and leaked children. Keep OS calls behind a minimal POSIX adapter for
   the Linux x86-64 CI target; no shell interpretation of test arguments. No Python. Provide
   file/tree assertions and readable diffs. Use it on a real data-heavy suite early,
   then cover validation, workflows and local clients. Game fixtures and codecs
   stay in the consuming project. Test a linter as a second consumer.
4. **Backends.** Separate sequential TinyCC `run --debug` and optimized native
   `build` paths at generation time. Use persistent contained Goose workers for
   independent unit workloads. Schedule contiguous ranges of tiny cases, separate
   heavy jobs, preserve suite affinity, bound jobs by CPU and memory. Transfer
   IDs/seeds not fixtures. Track active work, collect abort messages with the first
   wait, replace failed workers and resume unfinished cases exactly once. Supervisor
   owns output ordering. Validate jobs=1 vs N, uneven batches, simultaneous aborts,
   bounded queues and deterministic reporting. Abort does not run defers. Stack
   overflow, exit, FFI crashes, leaked handles and hangs require process isolation,
   not contained threads. Debug in-process aborts also need process isolation.
5. **Properties.** Deterministic independent case seeds, `--seed` and `--case`,
   boundary strategies, indexed generation and custom shrinking are implemented.
   Shrinking covers monotone integers, non-monotone bounded integers (exhaustive
   within a budget, otherwise halving), two-variable bounded integers,
   string/byte deletion, and `check_shrink` compile-time custom shrinker chains.
   `property_bytes` provides a structured byte-string generator. Failures include
   seed/case and minimal values. Existing tests verify identical seeds across
   repeated runs, `--failed` replay, `check_shrink` minimal counterexamples and
   `property_bytes` bounds.
6. **Snapshots.** Text and byte file comparisons with first difference and
   explicit review/approval are implemented (`--approve`, diff review, approval
   history). Verification compares both sets of proposals before writing any file. Plain files stay diffable and are
   never derived from the code tested. Directory checks use `entries_equal`,
   `entry_names` and `file_id_equal` on explicit paths; binary packs are not part of
   the snapshot format. Never derive expectations from the code tested.
7. **Benchmarks.** Optimized serial native samples only. Separate setup, warmup and
   measurement; consume outputs and inspect generated C to avoid dead-code removal.
   Record compiler/flags, input size, median/min, variance, throughput and peak RSS
   in fresh processes. Compare handwritten loop, generic assertions and parameter
   cases at one million checks; measure cold/warm builds, scheduling overhead,
   success/failure paths and real project data. Verify identical outputs. Keep
   changes on measured wins, not speculative optimizations. **Implemented:**
   `make bench` microbenchmarks and `tools/benchmark.sh` cold/warm plus row-vs-
   function partition measurements (numbers in the project plan). Results are
   local observations compared by hand; they are not portable thresholds. Do not
   time TinyCC as a production build.
8. **Integration and reporting.** Human and machine reports (JSON Lines, JUnit XML),
   editor-friendly locations, CI gates, optional benchmark comparisons, filters,
   failed-case reruns and coverage only where supported. Test escaping, zero tests,
   duplicate IDs and crash reporting. Rebuild and verify from a clean isolated clone.

## Adoption gates

Before adopting a new runner: retain every original assertion, compare actual
case IDs and counts, run debug and optimized tests including negative controls,
record timing and peak memory, and verify offline execution. Treat missing data
as explicit skips, unresolved parity as failures outside the green gate, never
as passing coverage. Keep the migration inventory accurate.

## Adversarial review and measurement notes

The regression gate now exercises fresh per-backend completion records, zero
exit and deadline failures, invalid byte sequences, mixed skips and failures,
row replay, nested assertion lines, repeated contained aborts, generated-name
collisions, duplicate names, strict counts, linked fixture paths, trailing
child writes and transitive embedded input changes. See `tests/hostile.sh`,
`tests/check.sh` and `tests/cache.sh`. Install jq and xmllint for independent
report parsing. A failed gate must block subtree promotion.

On a real CLI suite, seven alternating optimized runs per variant with
two workers produced identical summaries. Returning resized capture buffers
instead of copying populated prefixes measured 0.8323 s versus 0.8168 s median,
both 15,636 KiB peak RSS. Do not retain that change. These measurements exclude
compilation, describe one machine and are not an assertion of significance.

Rows have isolated scratch directories and run serially. Captured state is shared, so split independent tables into separate test functions and use native
`--jobs` (measured in `tools/benchmark.sh`). Shrinking uses deterministic bounded
generators, boundary values, integer pair scans and deletion shrinking; custom
strategies use compile-time callback chains (`check_shrink`) and structured byte
inputs use `property_bytes`. Goose compile-time function values replace stored
callbacks, so there are no runtime callback objects. Reports use JSONL on stdout or in a file, with optional JUnit XML. In `verify-many`, thread and suite isolation preserve one
ordered boundary per requested suite/backend; process isolation preserves one
ordered boundary per scheduled native function/backend. Both add a synthetic
failed event, summary and testcase when a scheduled run fails before producing
results. Failure records store a raw full-path case ID, row label and backend. Default `--failed` replay runs each recorded pair. A case stays unresolved until it passes on that backend. Report destinations are validated
before launching suites, and single-backend timeouts or early failures write the
same synthetic failure report. Project `--list` validates duplicate tests and
reserved module names through the index scanner.
Process adaptation targets Linux POSIX x86-64, matching the
project CI; isolation is tested separately from contained worker recovery for
detached processes and abrupt exits.

The adversarial review pass hardened the runner and assertion library. Project
discovery fails on broken, empty or unparsable suites and on reserved or
namespaced modules; configuration accepts BOM, CRLF, comments and spaced `=`
with line-numbered errors, applies profiles after base settings and validates
all profiles; `--list` validates options and deduplicates entries. Generated
iterations continue after skip, pending and xfail rows; setup and misuse errors
are not xfail-able; NaN and infinity handling and relative/ULP approximations
are explicit; reasons escape control characters; diagnostics truncate once.
Retries report `FLAKY` passes and `flaky` JSON/aggregate fields; hard crashes are
recovered per function with `CRASH` attribution; `verify` runs both backends
and reports divergence; empty selections exit 2. `regress` snapshots and hashes
both binaries with fresh cwds, ABBA trials and per-case matching; child spawns
resolve PATH from the child environment and strip runner variables; fixture,
path and temp-dir helpers share traversal and symlink checks. Performance work
caches per-test source lines, lists ordinary suites from the scanner index,
and batches wrapper symlinks. Discovery also rejects suite access to runner
state fields and internal functions/types as a lexical C1 mitigation; full
privacy still depends on Goose visibility support. Previously measured `list`
dropped from about 402 ms to 21 ms, 1000-failure source lookup from about
1.28 s to 0.73 s, and 300-sibling wrap from about 2.18 s to 0.39 s (shared VM,
noisy wall clock). Final-artifact caching and cache eviction remain open.

The redesign migration changes discovery, naming and rows in one API. It keeps
a single cached scanner scan for the whole project, full-path selectors and the
existing safety properties: near-miss names, reserved modules, broken/empty
file errors, JSON/JUnit/aggregate reports, history, verify and regress. Timing
comparisons against commit `b9f33ec` are measured with `tests/perf_review.sh`
and `tools/benchmark.sh` and recorded in the final migration report; the
benchmark scripts remain the reproducible source of numbers.

## Agent evaluation

Give the agent the following contract and an API guide. Use the same model,
budget and tools when comparing guides. Save its first candidate before repairs.
The fixture is an executable resolved by `t.binary("app")`. Write four test
functions with one outcome each in a `.test.goose` file. Start with
`import testing;` and `import process;`.

| Test | Contract | Check |
| --- | --- | --- |
| `items` | `items` emits two a bytes and one b byte in any order, with no newline. | `multiset_equal` |
| `invalid` | `--invalid` exits 1 with empty stdout and `invalid option` on stderr. | `reject` |
| `json` | `json` emits an object with a `prefix` string of 512 a characters and `items` containing a single object with numeric `id` 19. | `json_equal` |
| `preserve` | `update PATH` exits 1 with `invalid request` on stderr and leaves the input file unchanged. | `preserve` with `reject` |

Run `bash benchmarks/agent.sh candidate.goose` on trusted candidates. The
runner executes arbitrary suite code. Score first-attempt compilation,
passing on the good version, detection of all four defects and exact replay.
Use the agent trace for tool calls, output tokens and time to the first
discriminating candidate. The benchmark reports bytes and runner latency
separately. Its reference suite is a deterministic check of the scorer.
