import std;
import dictionary;
import os;
import json;

extern fn gt_snapshot_target(path: const u8[:], out: u8[:]) -> i32;
extern fn gt_fixture(root: const u8[:], relative: const u8[:], data: const u8[:]) -> i32;
extern fn gt_same_file(left: const u8[:], right: const u8[:]) -> i32;
extern fn gt_entries(path: const u8[:], out: u8[:], sizes: i64[:]) -> i32;

struct Site { file: const u8[:], line: i64 }
enum RowId { Named { id: u8[], label: u8[] }, Number { value: i64 } }
enum Outcome { Pass, Skip { message: u8[] }, Fail { message: u8[] }, Pending { message: u8[] } }
struct Evidence { row: i64, file: u8[], line: i64, check: u8[], actual: u8[], expected: u8[], path: u8[], offset: i64 }
struct Row { id: RowId.., outcome: Outcome.., ns: i64 = 0 }
struct SnapshotCandidate { path: u8[], data: u8[] }
struct RetryCase { seed: i64, index: i64 }
root struct Test {
    evidence:            Evidence[>..]                 = [],
    collect:             bool                          = false,
    binary_paths:        u8[>..]                       = [],
    label_counts:        dictionary<const u8[:], i64>  = dictionary<const u8[:], i64> {},
    reserved_labels:     u8[>..]                       = [],
    retries:             dictionary<const u8[:], bool> = dictionary<const u8[:], bool> {},
    unmatched:           bool                          = false,
    retry_rows:          bool                          = false,
    prior:               RetryCase[>..]                = [],
    verified:            RetryCase[>..]                = [],
    timed:               bool                          = false,
    has_generator:       bool                          = false,
    in_generated:        bool                          = false,
    case_start:          i64                           = 0,
    row_done:            bool                          = false,
    callbacks:           i64                           = 0,
    incomplete:          bool                          = false,
    retry:               const u8[:]                   = "",
    row_filter:          const u8[:]                   = "",
    fail_fast:           bool                          = false,
    strict:              bool                          = true,
    allow_skipped:       bool                          = false,
    seen:                i64                           = 0,
    failed:              bool                          = false,
    pending_outcome:     bool                          = false,
    name:                const u8[:],
    id:                  i64                    = 0,
    sandbox_id:          i64                    = 0,
    seed:                i64                    = 1,
    iteration:           i64                    = -1,
    selected:            i64                    = -1,
    expected_cases:      i64                    = -1,
    expected_assertions: i64                    = -1,
    assertions:          i64                    = 0,
    checks:              i64                    = 0,
    skipped:             bool                   = false,
    last_check:          const u8[:]            = "",
    source_cache:        u8[>..]                = [],
    source_starts:       i64[>..]               = [],
    current_label:       u8[>..]                = [],
    current_start:       i64                    = 0,
    snapshots:           SnapshotCandidate[>..] = [],
    rows:                Row[>..]               = [],
}
fn execute<Body>(t: Test&, finalize: bool = true) -> u8[>..] {
    Body();
    if !finalize { return []; }
    if t.callbacks > 0 || t.iteration >= 0 {
        t.incomplete = true;
        if t.iteration >= 0 {
            if t.checks > 0 { t.checks--; }
            let current = t.current_label[t.current_start..];
            if current.len > 0 {
                return str("incomplete callback: bare return escaped row '", current, "'; use t.done_row() or t.omit(Omit.Skip, reason)");
            }
            return str("incomplete case ", t.iteration, ": bare return escaped callback; use t.done_row() or t.omit(Omit.Skip, reason)");
        }
        return "incomplete callback: bare return escaped callback; use t.done_row() or t.omit(Omit.Skip, reason)";
    }
    if t.iteration < 0 && t.selected < 0 && t.row_filter.len == 0 && t.retry.len == 0 && !t.failed && !t.pending_outcome {
        if t.expected_cases >= 0 && t.checks != t.expected_cases { return str("expected ", t.expected_cases, " cases, got ", t.checks); }
        if t.expected_assertions >= 0 && !has_exempt_row(t) && t.assertions != t.expected_assertions { return str("expected ", t.expected_assertions, " assertions, got ", t.assertions); }
    }
    if t.retry_rows && t.selected < 0 && t.row_filter.len == 0 && !t.failed && t.retries.count > 0 {
        t.retries.each() { label, _ =>
            t.rows.push(Row { id: RowId.Named { id: str(label), label: str(label) }, outcome: Outcome.Fail { message: "stale selection: recorded case did not run" } });
        };
        t.failed = true;
    }
    if !t.failed && (t.selected >= 0 || t.row_filter.len > 0 || t.retry.len > 0) && t.checks == 0 { t.unmatched = true; return str("no matching case"); }
    return [];
}
fn has_exempt_row(t: Test&) -> bool {
    for row in t.rows {
        match row.outcome {
            Skip => { return true; },
            Pending => { return true; },
            _ => {},
        }
    }
    return false;
}
fn show<T>(value: T) -> u8[>..] { return gt_preview(str(value)); }
fn show(value: u8[:]) -> u8[>..] { return gt_preview(value); }
fn gt_preview(value: u8[:]) -> u8[>..] {
    let limit = 160;
    var out: u8[>..] = [];
    let hex = "0123456789abcdef";
    var i = 0;
    while i < value.len && out.len + 4 < limit {
        let c = value[i];
        if c == '\n' { out.append("\\n"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 || c == 127 { out.append("\\x"); out.push(hex[c >> 4]); out.push(hex[c & 15]); }
        else { out.push(c); }
        i++;
    }
    if i < value.len { format(out, "... (", value.len, " bytes total)"); }
    return out;
}
fn gt_plain(text: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    let hex = "0123456789abcdef";
    for c in text {
        if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 || c == 127 { out.append("\\x"); out.push(hex[c >> 4]); out.push(hex[c & 15]); }
        else { out.push(c); }
    }
    return out;
}
fn note(reason: u8[:]) -> u8[>..] {
    if reason.len == 0 { return []; }
    return str(" [", gt_plain(reason), "]");
}
// Never guess a helper path from a basename, or read an arbitrary caller path.
// Read and index the suite source once per test, not once per failure.
fn failure_source(t: Test&, file: u8[:], line: i64) -> u8[>..] {
    var path: u8[>..] = [];
    if line < 1 || !env("GOOSE_TEST_SOURCE_FILE", path) || !(path == file || ends_with(path, str("/", file))) { return []; }
    if t.source_starts.len == 0 {
        if !read_file(path, t.source_cache) { return []; }
        t.source_starts.push(0);
        for c, i in t.source_cache { if c == '\n' { t.source_starts.push(i + 1); } }
    }
    if line > t.source_starts.len { return []; }
    let start = t.source_starts[line - 1];
    let end = if line < t.source_starts.len { t.source_starts[line] - 1 } else { t.source_cache.len };
    let text = trim(t.source_cache[start..end]);
    if text.len > 0 && text.len <= 240 { return str("\n    ", text); }
    return [];
}
fn gt_fail_raw(t, reason: u8[:], source: u8[:] = src_file(), line: i64 = src_line(), check: u8[:] = "setup", actual: u8[:] = "", expected: u8[:] = "", path: u8[:] = "", offset: i64 = -1) {
    t.last_check = check;
    var suite: u8[>..] = [];
    let own = env("GOOSE_TEST_SUITE", suite) && (source == "goose_test_suite.goose" || suite == source || ends_with(suite, str("/", source)));
    let file = if own && source == "goose_test_suite.goose" { str(suite) } else { str(source) };
    if t.collect { t.evidence.push(Evidence { t.rows.len, if own { str(suite) } else { str(file) }, line, str(check), str(actual), str(expected), str(path), offset }); }
    let current = t.current_label[t.current_start..];
    if t.iteration >= 0 {
        var prefix: u8[>..] = [];
        format(prefix, file, ":", line, ": --seed ", t.seed, " --case ", t.iteration, ": ");
        if current.len > 0 { format(prefix, "row '", current, "': "); }
        return str(prefix, reason, failure_source(t, file, line)) from execute;
    }
    if current.len > 0 {
        return str(file, ":", line, ": failure in row '", current, "': ", reason, failure_source(t, file, line)) from execute;
    }
    return str(file, ":", line, ": failure: ", reason, failure_source(t, file, line)) from execute;
}
fn check(t, ok: bool, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    if !ok {
        var message: u8[>..] = if reason.len > 0 { gt_plain(reason) } else { "expected true, got false" };
        gt_fail_raw(t, message, site.file, site.line, "check", "false", "true");
    }
}
fn gt_apply_policy(t: Test&, message: u8[>..]&) {
    if !t.strict || t.allow_skipped { return; }
    if t.skipped { message.append(" (unexpected skip)"); t.skipped = false; }
    if t.pending_outcome { message.append(" (unexpected pending)"); t.pending_outcome = false; }
}
fn gt_record(t: Test&) { t.assertions++; }
fn equal(t, actual, expected, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) { gt_record(t);
    if actual != expected {
        let a = str(actual); let b = str(expected);
        if (a.len > 156 || b.len > 156) && a != b { gt_compare_bytes(t, a, b, "value", site.file, site.line, reason, "equal"); return; }
        let got = gt_preview(a); let want = gt_preview(b);
        gt_fail_raw(t, str("expected ", want, ", got ", got, note(reason)), site.file, site.line, "equal", got, want);
    }
}
// Evaluate both operands once. Only render evidence when the predicate fails.
fn compare<Predicate>(t, actual, expected, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    t.callbacks++;
    let ok = Predicate(actual, expected);
    t.callbacks--;
    gt_record(t);
    if !ok {
        let got = show(actual); let want = show(expected);
        gt_fail_raw(t, str("comparison failed: actual ", got, ", expected ", want, note(reason)), site.file, site.line, "compare", got, want);
    }
}
fn hex_window(bytes: u8[:], offset: i64) -> u8[>..] {
    let digits = "0123456789abcdef";
    var result: u8[>..] = [];
    for c in bytes[offset..min(bytes.len, offset + 12)] { result.push(' '); result.push(digits[c >> 4]); result.push(digits[c & 15]); }
    if result.len == 0 { result.append(" EOF"); }
    return result;
}
fn gt_compare_bytes(t, actual: u8[:], expected: u8[:], path: u8[:], file: u8[:], line: i64, reason: u8[:], check: u8[:]) {
    if actual == expected { return; }
    let message, i = byte_difference(actual, expected, path, reason);
    gt_fail_raw(t, message, file, line, check, trim(hex_window(actual, i)), trim(hex_window(expected, i)), path, i);
}
fn byte_difference(actual: u8[:], expected: u8[:], path: u8[:], reason: u8[:]) -> u8[>..], i64 {
    var i = 0;
    var line = 1;
    var start = 0;
    while i < actual.len && i < expected.len && actual[i] == expected[i] {
        if actual[i] == '\n' { line++; start = i + 1; }
        i++;
    }
    let want = hex_window(expected, i); let got = hex_window(actual, i);
    return str(path, ": first difference at byte ", i, " (expected ", expected.len, " bytes, got ", actual.len,
        ") line ", line, ", byte column ", i - start + 1, "\nexpected:", want, "\nactual:  ", got, note(reason)), i;
}
fn gt_file_bytes(t, path: u8[:], expected: u8[:], reason: u8[:], file: u8[:], line: i64, check: u8[:]) {
    gt_record(t);
    var actual: u8[>..] = [];
    if !read_file(path, actual) { gt_fail_raw(t, str("cannot read file: ", path, note(reason)), file, line, check); return; }
    gt_compare_bytes(t, actual, expected, path, file, line, reason, check);
}

fn encode_label(label: u8[:]) -> u8[>..] {
    let hex = "0123456789ABCDEF";
    var out: u8[>..] = [];
    for c in label {
        if (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' || c == ',' {
            out.push(c);
        } else {
            out.push('%'); out.push(hex[c >> 4]); out.push(hex[c & 15]);
        }
    }
    return out;
}
fn row_id(row: Row&) -> u8[>..] {
    match row.id {
        Named named => { return str(named.id); },
        Number number => { return str(number.value); },
    }
}
fn row_label(row: Row&) -> u8[>..] {
    match row.id {
        Named named => { return str(named.label); },
        Number number => { return str(number.value); },
    }
}
fn row_bad(row: Row&) -> bool {
    match row.outcome { Fail => { return true; }, _ => { return false; }, }
}
fn row_skipped(row: Row&) -> bool {
    match row.outcome { Skip => { return true; }, _ => { return false; }, }
}
fn row_pending(row: Row&) -> bool {
    match row.outcome { Pending => { return true; }, _ => { return false; }, }
}
fn row_message(row: Row&) -> const u8[:] {
    match row.outcome {
        Skip &skipped => { return skipped.message; },
        Fail &failed => { return failed.message; },
        Pending &pending => { return pending.message; },
        _ => { return ""; },
    }
}
fn generated_label(seed: i64, index: i64) -> u8[>..] { return str("seed=", seed, ",case=", index); }
fn require_iteration_assertion(t: Test&, before: i64) {
    if t.strict && before == t.assertions { return "no assertions" from execute; }
}
// Encoded labels never contain literal @ or #. Reserve decimal IDs for cases
// and keep only unsuffixed bases in the index, including on filtered runs.
fn gt_unique_label(t, label: u8[:], explicit: bool = false) -> u8[>..], u8[>..] {
    if label.len == 0 { return "", str("invalid case label: empty id"); }
    var numeric = true;
    for c in label { if c < '0' || c > '9' { numeric = false; break; } }
    var base = if numeric { str("@", label) } else { encode_label(label) };
    let count = t.label_counts.get(base[..]);
    if count {
        if explicit { return "", str("duplicate case id: ", label); }
        count++;
        format(base, "#", count);
    } else {
        let start = t.reserved_labels.len;
        t.reserved_labels.append(base);
        t.label_counts.insert(t.reserved_labels[start..], 1);
    }
    return base, "";
}
fn gt_run_row<Body>(t, id: u8[:], label: u8[:], number: i64, numeric: bool, file: u8[:] = src_file(), line: i64 = src_line()) {
    if t.iteration >= 0 { t.check(false, "nested case ranges are ambiguous", Site { file, line }); }
    if t.has_generator { t.gt_fail_raw("use separate test functions for rows and generated properties", file, line); }
    let i = t.seen; t.seen++;
    var allowed = t.selected < 0 || t.selected == i;
    if allowed && t.row_filter.len > 0 {
        let filter = t.row_filter;
        if filter[0] == '=' { allowed = if numeric { filter[1..] == str(number) } else { filter[1..] == label }; }
        else if numeric { allowed = filter == str(number); }
        else { allowed = filter == id; }
    }
    if !allowed || (t.failed && t.fail_fast) { return; }
    if t.retry_rows {
        let retry_label: u8[>..] = if numeric { str(number) } else { str(id) };
        if !t.retries.remove(retry_label[..]) { return; }
    }
    t.iteration = i; t.checks++;
    t.current_start = t.current_label.len;
    if numeric { format(t.current_label, number); } else { t.current_label.append(label); }
    let before = t.assertions;
    let start = if t.timed { clock_ns() } else { 0 };
    t.callbacks++;
    var message = execute(t, false) { Body(); };
    t.callbacks--;
    t.row_done = false;
    gt_apply_policy(t, message);
    if t.strict && message.len == 0 && before == t.assertions { message = str("no assertions"); }
    let ns = if t.timed { clock_ns() - start } else { 0 };
    if numeric {
        if t.pending_outcome { t.rows.push(Row { id: RowId.Number { value: number }, outcome: Outcome.Pending { message: copy(message) }, ns: ns }); }
        else if t.skipped { t.rows.push(Row { id: RowId.Number { value: number }, outcome: Outcome.Skip { message: copy(message) }, ns: ns }); }
        else if message.len > 0 { t.rows.push(Row { id: RowId.Number { value: number }, outcome: Outcome.Fail { message: copy(message) }, ns: ns }); }
        else { t.rows.push(Row { id: RowId.Number { value: number }, outcome: Outcome.Pass, ns: ns }); }
    } else {
        let row_id_value = id;
        let row_display = if label.len > 0 { label } else { row_id_value };
        if t.pending_outcome {
            t.rows.push(Row { id: RowId.Named { id: str(row_id_value), label: str(row_display) }, outcome: Outcome.Pending { message: copy(message) }, ns: ns });
        } else if t.skipped {
            t.rows.push(Row { id: RowId.Named { id: str(row_id_value), label: str(row_display) }, outcome: Outcome.Skip { message: copy(message) }, ns: ns });
        } else if message.len > 0 {
            t.rows.push(Row { id: RowId.Named { id: str(row_id_value), label: str(row_display) }, outcome: Outcome.Fail { message: copy(message) }, ns: ns });
        } else {
            t.rows.push(Row { id: RowId.Named { id: str(row_id_value), label: str(row_display) }, outcome: Outcome.Pass, ns: ns });
        }
    }
    if message.len > 0 && !t.skipped && !t.pending_outcome { t.failed = true; }
    t.skipped = false; t.pending_outcome = false; t.iteration = -1; t.current_start = t.current_label.len;
}
fn each<Body>(t, values, prefix: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    var offset = 0;
    for value in values {
        if prefix.len == 0 {
            let i = t.seen;
            t.gt_run_row("", "", i, true, site.file, site.line) { Body(value); };
        } else {
            let label = str(prefix, offset);
            let id, error = t.gt_unique_label(label, false);
            if error.len > 0 { t.check(false, error, site); return; }
            t.gt_run_row(id, label, -1, false, site.file, site.line) { Body(value); };
        }
        offset++;
        if t.fail_fast && t.failed { break; }
    }
    if offset == 0 { t.gt_fail_raw("empty parameter range", site.file, site.line, "setup"); }
}
