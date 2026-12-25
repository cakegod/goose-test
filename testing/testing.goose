import std;
import dictionary;
import os;
import json;

extern fn gt_snapshot_target(path: const u8[:], out: u8[:]) -> i32;
extern fn gt_fixture(root: const u8[:], relative: const u8[:], data: const u8[:]) -> i32;
extern fn gt_same_file(left: const u8[:], right: const u8[:]) -> i32;
extern fn gt_entries(path: const u8[:], out: u8[:], sizes: i64[:]) -> i32;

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
                return str("incomplete callback: bare return escaped row '", current, "'; use t.done_row() or t.skip()");
            }
            return str("incomplete case ", t.iteration, ": bare return escaped callback; use t.done_row() or t.skip()");
        }
        return "incomplete callback: bare return escaped callback; use t.done_row() or t.skip()";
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
fn note(reason: u8[:]) -> u8[>..] {
    if reason.len == 0 { return []; }
    return str(" [", reason, "]");
}
// Never guess a helper path from a basename, or read an arbitrary caller path.
fn failure_source(file: u8[:], line: i64) -> u8[>..] {
    var path: u8[>..] = [];
    if line < 1 || !env("GOOSE_TEST_SOURCE_FILE", path) || !(path == file || ends_with(path, str("/", file))) { return []; }
    var source: u8[>..] = [];
    if !read_file(path, source) { return []; }
    var index = 1;
    for row in split(source, '\n') {
        if line == index {
            let text = trim(row);
            if text.len > 0 && text.len <= 240 { return str("\n    ", text); }
            break;
        }
        index++;
    }
    return [];
}
fn gt_fail_raw(t, reason: u8[:], source: u8[:] = src_file(), line: i64 = src_line(), check: u8[:] = "setup", actual: u8[:] = "", expected: u8[:] = "", path: u8[:] = "", offset: i64 = -1) {
    var suite: u8[>..] = [];
    let own = env("GOOSE_TEST_SUITE", suite) && (source == "goose_test_suite.goose" || suite == source || ends_with(suite, str("/", source)));
    let file = if own && source == "goose_test_suite.goose" { str(suite) } else { str(source) };
    if t.collect { t.evidence.push(Evidence { t.rows.len, if own { str(suite) } else { str(file) }, line, str(check), str(actual), str(expected), str(path), offset }); }
    let current = t.current_label[t.current_start..];
    if t.iteration >= 0 {
        var prefix: u8[>..] = [];
        format(prefix, file, ":", line, ": --seed ", t.seed, " --case ", t.iteration, ": ");
        if current.len > 0 { format(prefix, "row '", current, "': "); }
        return str(prefix, reason, failure_source(file, line)) from execute;
    }
    if current.len > 0 {
        return str(file, ":", line, ": failure in row '", current, "': ", reason, failure_source(file, line)) from execute;
    }
    return str(file, ":", line, ": failure: ", reason, failure_source(file, line)) from execute;
}
// Explicit failure is one assertion. Framework assertions use gt_fail_raw after
// incrementing the counter once, so a failed assertion is still counted once.
fn fail(t, reason: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    gt_fail_raw(t, reason, file, line, "fail");
}
fn gt_apply_policy(t: Test&, message: u8[>..]&) {
    if !t.strict || t.allow_skipped { return; }
    if t.skipped { message.append(" (unexpected skip)"); t.skipped = false; }
    if t.pending_outcome { message.append(" (unexpected pending)"); t.pending_outcome = false; }
}
fn skip(t, reason: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if reason.len == 0 { t.gt_fail_raw("missing skip reason", file, line); }
    t.skipped = true;
    return str(reason) from execute;
}
fn gt_record(t: Test&) { t.assertions++; }
// Context values are formatted only on failure, not on the hot path.
fn context<Body>(t, key: u8[:], value) {
    t.callbacks++;
    let reason = execute(t, false) { Body(); };
    t.callbacks--;
    if reason.len > 0 { return str(reason, "\n", key, " = ", show(value)) from execute; }
    if t.row_done { return "" from execute; }
}
// Approved early exit from a row callback. A bare `return` still fails.
fn done_row(t, file: u8[:] = src_file(), line: i64 = src_line()) {
    if t.iteration < 0 || t.in_generated { t.gt_fail_raw("done_row requires a named or numeric row", file, line); }
    t.row_done = true;
    return "" from execute;
}
fn pending(t, reason: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if reason.len == 0 { t.gt_fail_raw("missing pending reason", file, line); }
    t.pending_outcome = true;
    return str(reason) from execute;
}
fn xfail<Body>(t, reason: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if reason.len == 0 { return str(file, ":", line, ": failure: missing pending reason") from execute; }
    t.callbacks++;
    let message = execute(t, false) { Body(); };
    t.callbacks--;
    if t.row_done { return message from execute; }
    if t.skipped { return message from execute; }
    if t.pending_outcome { return message from execute; }
    if message.len == 0 {
        return str(file, ":", line, ": failure: unexpected pass (XPASS): ", reason) from execute;
    }
    t.pending_outcome = true;
    let newline = find(message, "\n");
    let end = if newline < 0 { message.len } else { newline };
    return str("pending: ", reason, " (", message[..end], ")", message[end..]) from execute;
}
fn expect_assertions(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n < 0 || t.expected_assertions >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid assertion expectation", file, line); }
    t.expected_assertions = n;
}
fn expect_cases(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n < 0 || t.expected_cases >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid case expectation", file, line); }
    t.expected_cases = n;
}
fn equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if actual != expected {
        let a = str(actual); let b = str(expected);
        if (a.len > 156 || b.len > 156) && a != b { gt_compare_bytes(t, a, b, "value", file, line, reason, "equal"); return; }
        let got = gt_preview(a); let want = gt_preview(b);
        gt_fail_raw(t, str("expected ", want, ", got ", got, note(reason)), file, line, "equal", got, want);
    }
}
fn not_equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if actual == expected { gt_fail_raw(t, str("unexpected equality: both are ", show(actual), note(reason)), file, line, "not_equal", show(actual), show(expected)); }
}
fn is_true(t, actual: bool, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !actual { gt_fail_raw(t, str("expected true, got false", note(reason)), file, line, "is_true", "false", "true"); }
}
fn is_false(t, actual: bool, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if actual { gt_fail_raw(t, str("expected false, got true", note(reason)), file, line, "is_false", "true", "false"); }
}
fn contains(t, text: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if find(text, part) < 0 { gt_fail_raw(t, str("expected to contain ", show(part), " in ", show(text), note(reason)), file, line, "contains", show(text), show(part)); }
}
fn excludes(t, text: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if find(text, part) >= 0 { gt_fail_raw(t, str("expected not to contain ", show(part), " in ", show(text), note(reason)), file, line, "excludes", show(text), show(part)); }
}
fn is_empty(t, value, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if value.len != 0 { gt_fail_raw(t, str("expected empty value, got ", show(value), note(reason)), file, line, "is_empty", show(value), "empty"); }
}
fn is_not_empty(t, value, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if value.len == 0 { gt_fail_raw(t, str("expected nonempty value", note(reason)), file, line, "is_not_empty", "empty", "nonempty"); }
}
fn starts_with(t, value: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !starts_with(value, part) { gt_fail_raw(t, str("expected prefix ", show(part), ", got ", show(value), note(reason)), file, line, "starts_with", show(value), show(part)); }
}
fn ends_with(t, value: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !ends_with(value, part) { gt_fail_raw(t, str("expected suffix ", show(part), ", got ", show(value), note(reason)), file, line, "ends_with", show(value), show(part)); }
}
fn approx_equal(t, actual: f64, expected: f64, tolerance: f64, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !(tolerance >= 0.0 && tolerance <= 1.7976931348623157e308 && abs(actual - expected) <= tolerance) {
        gt_fail_raw(t, str("expected ", expected, " +/- ", tolerance, ", got ", actual, note(reason)), file, line, "approx_equal", show(actual), show(expected));
    }
}
fn is_present(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !file_exists(path) && !is_dir(path) { gt_fail_raw(t, str("expected path to exist: ", path, note(reason)), file, line, "is_present"); }
}
fn is_absent(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if file_exists(path) || is_dir(path) { gt_fail_raw(t, str("expected path to be absent: ", path, note(reason)), file, line, "is_absent"); }
}
fn snapshot(t, actual: u8[:], path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if path.len == 0 || find(path, "\0") >= 0 || find(path, "\n") >= 0 { t.gt_fail_raw("invalid snapshot path", file, line); }
    var stage: u8[>..] = [];
    if env("GOOSE_TEST_APPROVE_DIR", stage) && stage.len > 0 {
        // Only the supervisor can publish after every selected case has passed.
        var target: u8[>..] = [];
        target.resize(4096, 0);
        let n = gt_snapshot_target(str(path, "\0"), target) as i64;
        if n < 0 { t.gt_fail_raw(str("invalid snapshot destination: ", path), file, line); return; }
        t.snapshots.push(SnapshotCandidate { path: str(target[..n]), data: str(actual) });
        return;
    }
    var expected: u8[>..] = [];
    if !read_file(path, expected) {
        gt_fail_raw(t, str("cannot read snapshot: ", path, " (expected file; actual ", actual.len, " bytes ", show(actual), ")", note(reason)), file, line, "snapshot");
        return;
    }
    gt_compare_bytes(t, actual, expected, path, file, line, reason, "snapshot");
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
fn file_bytes_equal(t, path: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_file_bytes(t, path, expected, reason, file, line, "file_bytes_equal");
}
fn gt_file_bytes(t, path: u8[:], expected: u8[:], reason: u8[:], file: u8[:], line: i64, check: u8[:]) {
    gt_record(t);
    var actual: u8[>..] = [];
    if !read_file(path, actual) { gt_fail_raw(t, str("cannot read file: ", path, note(reason)), file, line, check); return; }
    gt_compare_bytes(t, actual, expected, path, file, line, reason, check);
}
fn bytes_equal(t, actual: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t); gt_compare_bytes(t, actual, expected, "bytes", file, line, reason, "bytes_equal"); }

// Typed collection, order and range assertions. Failures identify the item or
// position that differed instead of only printing a boolean.
fn contains_item(t, items, item, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    for value in items { if value == item { return; } }
    gt_fail_raw(t, str("expected collection to contain ", show(item), ", got ", show(items), note(reason)), file, line, "contains_item", show(items), show(item));
}
fn excludes_item(t, items, item, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    for value in items { if value == item { gt_fail_raw(t, str("expected collection not to contain ", show(item), " in ", show(items), note(reason)), file, line, "excludes_item", show(items), show(item)); return; } }
}
fn items_equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if actual.len != expected.len { gt_fail_raw(t, str("expected ", expected.len, " items, got ", actual.len, ": expected ", show(expected), ", got ", show(actual), note(reason)), file, line, "items_equal", show(actual), show(expected)); return; }
    var i = 0;
    while i < actual.len && actual[i] == expected[i] { i++; }
    if i < actual.len { gt_fail_raw(t, str("item ", i, " differs: expected ", show(expected[i]), ", got ", show(actual[i]), note(reason)), file, line, "items_equal", show(actual), show(expected)); }
}
fn set_equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    for value in actual {
        var found = false;
        for wanted in expected { if value == wanted { found = true; break; } }
        if !found { gt_fail_raw(t, str("unexpected item ", show(value), " in ", show(actual), "; expected ", show(expected), note(reason)), file, line, "set_equal", show(actual), show(expected)); return; }
    }
    for value in expected {
        var found = false;
        for wanted in actual { if value == wanted { found = true; break; } }
        if !found { gt_fail_raw(t, str("missing item ", show(value), " in ", show(actual), note(reason)), file, line, "set_equal", show(actual), show(expected)); return; }
    }
}
fn less_than(t, actual, bound, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !(actual < bound) { gt_fail_raw(t, str("expected ", show(actual), " < ", show(bound), note(reason)), file, line, "less_than", show(actual), show(bound)); }
}
fn greater_than(t, actual, bound, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !(actual > bound) { gt_fail_raw(t, str("expected ", show(actual), " > ", show(bound), note(reason)), file, line, "greater_than", show(actual), show(bound)); }
}
fn is_in_range(t, value, low, high, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !(value >= low && value <= high) { gt_fail_raw(t, str("expected ", show(value), " in range [", show(low), ", ", show(high), "]", note(reason)), file, line, "is_in_range", show(value), str(show(low), "..", show(high))); }
}
fn file_id_equal(t, left: u8[:], right: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    let result = gt_same_file(str(left, "\0"), str(right, "\0"));
    if result < 0 { gt_fail_raw(t, str("cannot stat file identity: ", left, " and ", right, note(reason)), file, line, "file_id_equal"); }
    else if result != 0 { gt_fail_raw(t, str("expected same file: ", left, " and ", right, " have different device/inode", note(reason)), file, line, "file_id_equal"); }
}
// Object order is irrelevant, arrays are ordered, and numbers compare by exact
// JSON token: 1, 1.0 and 1e0 differ. Use numeric assertions for tolerance.
struct JsonDiff { path: u8[] = [], issue: u8[] = [], actual: u8[] = [], expected: u8[] = [] }
fn gt_json_value(n: json::Node?) -> u8[>..] {
    if !n { return "<missing>"; }
    match n.val {
        Str x => {
            if x.s[0] == 'n' { return show(x.s[1..]); }
            var quoted: u8[>..] = [];
            json::format_string(quoted, show(x.s[1..]));
            return quoted;
        },
        Obj x => { return str("object(", x.count, ")"); },
        Arr x => { return str("array(", x.count, ")"); },
        Bool x => { return str(x.v); },
        _ => { return "null"; },
    }
}
// Each failed frame records a child ordinal. Traverse only that branch
// to format the path, without allocating path strings on successful checks.
recursive fn gt_same_json(a: json::Node?, b: json::Node?, depth: i64, steps: i64[:]) -> bool {
    if depth >= steps.len || !a || !b { return false; }
    match a.val {
        Obj x => {
            match b.val { Obj => {}, _ => { return false; }, }
            var child = a.first; var index = 0;
            while child {
                let first = json::member(a, child.key);
                let other = json::member(b, child.key);
                if !first || first.next != child.next || !gt_same_json(child, other, depth + 1, steps) {
                    steps[depth] = index; return false;
                }
                index++; child .= child.next;
            }
            match b.val { Obj y => { if x.count == y.count { return true; } }, _ => {}, }
            var other = b.first; index = 0;
            while other {
                let first = json::member(b, other.key);
                if !first || first.next != other.next || !json::member(a, other.key) { steps[depth] = -2 - index; return false; }
                index++; other .= other.next;
            }
            return false;
        },
        Arr => {
            match b.val { Arr => {}, _ => { return false; }, }
            var left = a.first; var right = b.first; var i = 0;
            while left || right {
                if !gt_same_json(left, right, depth + 1, steps) { steps[depth] = i; return false; }
                if left { left .= left.next; }
                if right { right .= right.next; }
                i++;
            }
            return true;
        },
        Str x => { match b.val { Str y => { return x.s == y.s; }, _ => { return false; }, } },
        _ => { return a.val == b.val; },
    }
}
fn gt_child(n: json::Node?, index: i64) -> json::Node? {
    if !n { return null; }
    var child = n.first;
    for _ in index { if child { child .= child.next; } }
    return child;
}
fn gt_json_diff(actual: json::Node&, expected: json::Node&, steps: i64[:]) -> JsonDiff {
    var a: json::Node? = actual; var b: json::Node? = expected;
    var path = str("$");
    for step, depth in steps {
        if step == -1 || !a || !b { break; }
        match a.val {
            Arr => { format(path, "[", step, "]"); a .= gt_child(a, step); b .= gt_child(b, step); },
            Obj => {
                var parent: json::Node? = a; if step < 0 { parent .= b; }
                let node = gt_child(parent, if step >= 0 { step } else { -2 - step });
                if !node { break; }
                path.push('[');
                if node.key.len > 161 { json::format_string(path, show(node.key[1..])); }
                else { json::format_string(path, node.key[1..]); }
                path.push(']');
                let first = json::member(parent, node.key);
                if !first || first.next != node.next {
                    return JsonDiff { path: copy(path), issue: str("duplicate JSON key in ", if step >= 0 { "actual" } else { "expected" }) };
                }
                a .= json::member(a, node.key); b .= json::member(b, node.key);
            },
            _ => { break; },
        }
        if depth == steps.len - 1 { return JsonDiff { path: copy(path), issue: "JSON depth exceeds 256" }; }
    }
    if a && b {
        match a.val {
            Str x => {
                match b.val {
                    Str y => {
                        if (x.s.len > 157 || y.s.len > 157) && x.s[0] == y.s[0] {
                            let detail, i = byte_difference(x.s[1..], y.s[1..], "token", "");
                            return JsonDiff { path: copy(path), issue: str("JSON differs: ", detail), actual: hex_window(x.s[1..], i), expected: hex_window(y.s[1..], i) };
                        }
                    },
                    _ => {},
                }
            },
            _ => {},
        }
    }
    return JsonDiff { path: copy(path), actual: gt_json_value(a), expected: gt_json_value(b) };
}
// Tag strings and numeric tokens before parsing so distinct number spellings
// cannot collapse to one floating-point value. Number syntax is validated here
// because the parser later sees quoted tokens. Returns an error message instead
// of tokens when a number is malformed.
fn tokenize_json(text: u8[:]) -> bool, u8[>..] {
    var out: u8[>..] = [];
    var i = 0;
    while i < text.len {
        let c = text[i];
        if c == '"' {
            out.append("\"s"); i++;
            while i < text.len {
                let ch = text[i]; i++; out.push(ch);
                if ch == '"' { break; }
                if ch == '\\' && i < text.len { out.push(text[i]); i++; }
            }
        } else if c == '-' || (c >= '0' && c <= '9') {
            let start = i;
            if c == '-' { i++; }
            if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
            if text[i] == '0' {
                i++;
                if i < text.len && text[i] >= '0' && text[i] <= '9' { return false, str("json: invalid number at byte ", start); }
            } else {
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len && text[i] == '.' {
                i++;
                if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len && (text[i] == 'e' || text[i] == 'E') {
                i++;
                if i < text.len && (text[i] == '+' || text[i] == '-') { i++; }
                if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len {
                let next = text[i];
                if !(next == ' ' || next == '\n' || next == '\r' || next == '\t' || next == ',' || next == ']' || next == '}') {
                    return false, str("json: invalid number at byte ", start);
                }
            }
            var look = i;
            while look < text.len && (text[look] == ' ' || text[look] == '\n' || text[look] == '\r' || text[look] == '\t') { look++; }
            if look < text.len && text[look] == ':' { return false, str("json: invalid number at byte ", start); }
            out.append("\"n"); out.append(text[start..i]); out.push('"');
        } else { out.push(c); i++; }
    }
    return true, out;
}
fn json_equal(t, actual: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    let left_ok, left_tokens = tokenize_json(actual);
    if !left_ok { gt_fail_raw(t, str("invalid JSON in actual: ", left_tokens, note(reason)), file, line, "json_equal"); return; }
    let right_ok, right_tokens = tokenize_json(expected);
    if !right_ok { gt_fail_raw(t, str("invalid JSON in expected: ", right_tokens, note(reason)), file, line, "json_equal"); return; }
    var ad: json::Node[>..] = []; var ab: u8[>..] = [];
    var bd: json::Node[>..] = []; var bb: u8[>..] = [];
    let l, le = json::parse(left_tokens, ad, ab); let r, re = json::parse(right_tokens, bd, bb);
    if !l { gt_fail_raw(t, str("invalid JSON in actual: ", le, note(reason)), file, line, "json_equal"); return; }
    if !r { gt_fail_raw(t, str("invalid JSON in expected: ", re, note(reason)), file, line, "json_equal"); return; }
    var steps = [-1; 257];
    if !gt_same_json(l, r, 0, steps) {
        let diff = gt_json_diff(l, r, steps);
        let path = diff.path[..];
        let message = if diff.issue.len > 0 { str(diff.issue, " at ", path) } else { str("JSON differs at ", path, ": expected ", diff.expected, ", got ", diff.actual) };
        gt_fail_raw(t, str(message, note(reason)), file, line, "json_equal", diff.actual, diff.expected, path);
    }
}

// Fixtures and scratch directories live in testing, so pure format suites do
// not need the process module. temp_dir() is per test; sandbox() is fresh.
fn temp_dir(t, relative: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if !env("GOOSE_TEST_TMP", root) || root.len == 0 { t.gt_fail_raw("missing scratch directory: GOOSE_TEST_TMP is not set", file, line); }
    var name = str(root, "/case-", t.id);
    if t.iteration >= 0 { format(name, "-row-", t.iteration, "-seed-", t.seed); }
    if !make_dir(name) { t.gt_fail_raw(str("cannot create test directory: ", name), file, line); }
    if relative.len > 0 { return t.make_fixture_dir(name, relative, file, line); }
    return copy(name);
}
fn sandbox(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = str(t.temp_dir("", file, line), "/", t.sandbox_id);
    t.sandbox_id++;
    if is_dir(path) || !make_dir(path) { t.gt_fail_raw(str("cannot create fresh sandbox: ", path), file, line); }
    return path;
}
fn gt_check_fixture_path(t, relative: u8[:], label: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in fixture path", file, line); }
    for component in split(relative, '/') {
        if component.len == 0 || component == "." || component == ".." { t.gt_fail_raw(str("expected a relative fixture path: ", relative, " (", label, ")"), file, line); }
    }
}
fn write_fixture(t, root: u8[:], relative: u8[:], data: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    t.gt_check_fixture_path(relative, "write_fixture", file, line);
    if find(root, "\0") >= 0 || gt_fixture(str(root, "\0"), str(relative, "\0"), data) != 0 { t.gt_fail_raw(str("cannot write fixture: ", relative), file, line); }
    return str(root, "/", relative);
}
struct Sandbox { test: Test&, root: const u8[:] }
fn gt_root(t: Test&) -> const u8[:] { return ""; }
fn gt_root(dir: Sandbox&) -> const u8[:] { return dir.root; }
fn gt_test(t: Test&) -> Test& { return t; }
fn gt_test(dir: Sandbox&) -> Test& { return dir.test; }
fn fixture(owner, relative: u8[:], data: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let t .= gt_test(owner);
    let root = gt_root(owner);
    if root.len > 0 { return t.write_fixture(root, relative, data, file, line); }
    return t.write_fixture(t.temp_dir("", file, line), relative, data, file, line);
}
fn binary(t, name: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> const u8[:] {
    var path: u8[>..] = [];
    if !env(str("GOOSE_TEST_BINARY_", name), path) || !file_exists(path) { t.gt_fail_raw(str("missing binary: ", name), file, line); }
    let start = t.binary_paths.len;
    t.binary_paths.append(path);
    return t.binary_paths[start..];
}
fn make_fixture_dir(t, root: u8[:], relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    t.gt_check_fixture_path(relative, "make_fixture_dir", file, line);
    var current = str(root);
    for component in split(relative, '/') {
        let next = str(current, "/", component);
        current = copy(next);
        if !make_dir(current[..]) { t.gt_fail_raw(str("cannot create fixture directory: ", current), file, line); }
    }
    return current;
}
fn repo_root(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if env("GOOSE_TEST_REPO", root) && root.len > 0 { return root; }
    if env("PWD", root) && root.len > 0 { return root; }
    t.gt_fail_raw("cannot determine repository root: GOOSE_TEST_REPO and PWD are unset", file, line);
    return str(".");
}
fn suite_root(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var root: u8[>..] = [];
    if env("GOOSE_TEST_SOURCE_DIR", root) && root.len > 0 { return root; }
    return t.repo_root(file, line);
}
fn fixture_path(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in fixture path", file, line); }
    if starts_with(relative, "/") { return str(relative); }
    var base: u8[>..] = [];
    if env("GOOSE_TEST_FIXTURES", base) && base.len > 0 { return str(base, "/", relative); }
    return str(t.suite_root(file, line), "/", relative);
}
fn repo_path(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    if find(relative, "\0") >= 0 { t.gt_fail_raw("NUL in repository path", file, line); }
    if starts_with(relative, "/") { return str(relative); }
    return str(t.repo_root(file, line), "/", relative);
}
fn read_fixture(t, relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = t.fixture_path(relative, file, line);
    var data: u8[>..] = [];
    if !read_file(path, data) { t.gt_fail_raw(str("cannot read fixture: ", relative, " (", path, ")"), file, line); }
    return data;
}
fn copy_fixture(t, source: u8[:], root: u8[:], relative: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let path = if starts_with(source, "/") { str(source) } else { t.fixture_path(source, file, line) };
    var data: u8[>..] = [];
    if !read_file(path, data) { t.gt_fail_raw(str("cannot read source fixture: ", source, " (", path, ")"), file, line); }
    return t.write_fixture(root, relative, data, file, line);
}
fn entry_names(t, path: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    // Flat copy with NUL separators (Goose arrays cannot hold growable slices).
    var names: u8[>..] = [];
    var sizes = [0];
    var status = gt_entries(str(path, "\0"), names, sizes);
    if status == -2 {
        names.resize(sizes[0], 0);
        status = gt_entries(str(path, "\0"), names, sizes);
    }
    if status != 0 { t.gt_fail_raw(str("cannot list directory: ", path), file, line); }
    if sizes[0] == 0 { return []; }
    return str(names[..sizes[0] - 1]);
}
fn entries_equal(t, path: u8[:], expected: const (const u8[:])[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    let packed = t.entry_names(path, file, line);
    var count = 0;
    for name in split(packed, 0) { if name.len > 0 { count++; } }
    if count != expected.len {
        gt_fail_raw(t, str("expected ", expected.len, " entries in ", path, ", got ", count, ": ", show(packed), note(reason)), file, line, "entries_equal");
        return;
    }
    for wanted in expected {
        var found = false;
        for name in split(packed, 0) { if name.len > 0 && name == wanted { found = true; break; } }
        if !found { gt_fail_raw(t, str("missing entry ", show(wanted), " in ", path, "; got ", show(packed), note(reason)), file, line, "entries_equal"); return; }
    }
    for name in split(packed, 0) {
        if name.len == 0 { continue; }
        var found = false;
        for wanted in expected { if name == wanted { found = true; break; } }
        if !found { gt_fail_raw(t, str("unexpected entry ", show(name), " in ", path, "; expected ", show(expected), note(reason)), file, line, "entries_equal"); return; }
    }
}

// Environment gates for opt-in project modes. env_or_skip returns the value or
// skips with a reason naming the missing variable; env_lines_or_skip parses a
// newline-separated list into a flat NUL-separated list (split(result, 0)).
fn env_or_skip(t, name: u8[:], hint: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    var value: u8[>..] = [];
    if !env(name, value) || value.len == 0 {
        t.skip(str(hint, ": set ", name), file, line);
    }
    return value;
}
fn env_lines_or_skip(t, name: u8[:], hint: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) -> u8[>..] {
    let raw = t.env_or_skip(name, hint, file, line);
    var out: u8[>..] = [];
    for line in split(raw, '\n') {
        if line.len == 0 { continue; }
        if out.len > 0 { out.push(0); }
        out.append(line);
    }
    if out.len == 0 { t.skip(str(hint, ": ", name, " contains no paths"), file, line); }
    return out;
}

// Suite arguments after the runner's `--` separator. The runner exports only
// the count of trailing arguments (GOOSE_TEST_SUITE_ARGC), so raw_args never
// depends on the runner's fixed argument layout.
fn raw_args(t, file: u8[:] = src_file(), line: i64 = src_line()) -> u8[:][>..] {
    let all = args();
    var raw_count: u8[>..] = [];
    if !env("GOOSE_TEST_SUITE_ARGC", raw_count) {
        t.fail("GOOSE_TEST_SUITE_ARGC is not set; run suite arguments through goose-test", file, line);
        return [];
    }
    let count, ok = parse_int(raw_count);
    if !ok || count < 0 || count > all.len {
        t.fail(str("invalid GOOSE_TEST_SUITE_ARGC: ", show(raw_count)), file, line);
        return [];
    }
    var out: u8[:][>..] = [];
    for i in all.len - count..all.len { out.push(all[i]); }
    return out;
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
    if t.iteration >= 0 { t.fail("nested case ranges are ambiguous", file, line); }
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
fn named<Body>(t, label: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    let id, error = t.gt_unique_label(label, false);
    if error.len > 0 { t.fail(error, file, line); return; }
    t.gt_run_row(id, label, -1, false, file, line) { Body(); };
}
fn named_id<Body>(t, id: u8[:], label: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    let value, error = t.gt_unique_label(id, true);
    if error.len > 0 { t.fail(error, file, line); return; }
    t.gt_run_row(value, label, -1, false, file, line) { Body(); };
}
fn each<Body>(t, values, file: u8[:] = src_file(), line: i64 = src_line()) {
    t.cases(values.len, file, line) { i => Body(values[i]); };
}
fn cases<Body>(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n <= 0 { t.fail("empty parameter range", file, line); }
    for offset in n {
        let i = t.seen;
        t.gt_run_row("", "", i, true, file, line) { Body(offset); };
        if t.fail_fast && t.failed { break; }
    }
}
fn cases_named<Body>(t, prefix: u8[:], n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n <= 0 { t.fail("empty parameter range", file, line); }
    for offset in n {
        let label = str(prefix, offset);
        let id, error = t.gt_unique_label(label, false);
        if error.len > 0 { t.fail(error, file, line); return; }
        t.gt_run_row(id, label, -1, false, file, line) { Body(offset); };
        if t.fail_fast && t.failed { break; }
    }
}
fn each_named<Body>(t, prefix: u8[:], items, file: u8[:] = src_file(), line: i64 = src_line()) { t.cases_named(prefix, items.len, file, line) { i => Body(items[i]); }; }
fn generated<Body>(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if t.has_generator || t.seen > 0 { t.gt_fail_raw("use one generated property per test function", file, line); }
    t.has_generator = true;
    if t.row_filter.len > 0 { t.gt_fail_raw("use --case for generated properties", file, line); }
    if n <= 0 { t.fail("empty parameter range", file, line); }
    if t.iteration >= 0 { t.fail("nested case ranges are ambiguous", file, line); }
    if t.selected >= 0 {
        if t.selected >= n { return; }
        if t.retry_rows && !t.retries.remove(generated_label(t.seed, t.selected)) { return; }
        t.iteration = t.selected; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        t.in_generated = true;
        Body(t.selected);
        require_iteration_assertion(t, before);
        t.in_generated = false;
        t.iteration = -1;
        t.verified.push(RetryCase { t.seed, t.selected });
        return;
    }
    if t.retry.len > 0 {
        if t.prior.len == 0 { return; }
        for retry in t.prior {
            if retry.index >= n { continue; }
            if !t.retries.remove(generated_label(retry.seed, retry.index)) { continue; }
            let previous = t.seed; t.seed = retry.seed;
            t.iteration = retry.index; t.checks++;
            let before = t.assertions;
            if t.timed { t.case_start = clock_ns(); }
            t.in_generated = true;
            Body(retry.index);
            require_iteration_assertion(t, before);
            t.in_generated = false;
            t.iteration = -1;
            t.seed = previous;
            t.verified.push(RetryCase { retry.seed, retry.index });
        }
        return;
    }
    t.in_generated = true;
    for i in n {
        t.iteration = i; t.checks++;
        let before = t.assertions;
        if t.timed { t.case_start = clock_ns(); }
        Body(i);
        require_iteration_assertion(t, before);
        t.iteration = -1;
    }
    t.in_generated = false;
    for retry in t.prior {
        if retry.seed == t.seed && retry.index >= 0 && retry.index < n { t.verified.push(RetryCase { retry.seed, retry.index }); }
    }
}
fn property_rng(seed: i64, index: i64) -> rng {
    return rng { s: ((seed as u64) * 11400714819323198485) ^ (index as u64) ^ (0x1e3779b97f4a7c15) };
}
fn random_inclusive(r: rng&, low: i64, high: i64) -> i64 {
    let span = (high as u64) - (low as u64) + 1;
    if span == 0 { return rand_u64(r) as i64; }
    return ((low as u64) + rand_u64(r) % span) as i64;
}
fn property<Body>(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    t.generated(n, file, line) { i =>
        var r = property_rng(t.seed, i);
        Body(r);
    };
}
// A deterministic two-variable property. Failures report both values via
// context and retain the seed/case label for --failed replay.
fn property_int_pair<Body>(t, n: i64, a_low: i64, a_high: i64, b_low: i64, b_high: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if a_low > a_high || b_low > b_high { t.gt_fail_raw("expected valid property ranges", file, line); }
    t.generated(n, file, line) { i =>
        let r = property_rng(t.seed, i);
        let a = random_inclusive(r, a_low, a_high);
        let b = random_inclusive(r, b_low, b_high);
        t.context("a", a) { t.context("b", b) { Body(a, b); }; };
    };
}
// Deterministic structured byte-string generator for parser/format tests.
// Alphabet bytes are chosen uniformly; length is in 0..max_len.
fn property_bytes<Body>(t, n: i64, alphabet: u8[:], max_len: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if alphabet.len == 0 { t.gt_fail_raw("expected nonempty alphabet", file, line); }
    if max_len < 0 { t.gt_fail_raw("expected nonnegative max length", file, line); }
    t.property(n, file, line) { r =>
        let length = (rand_u64(r) % ((max_len as u64) + 1)) as i64;
        var out: u8[>..] = [];
        for i in length {
            out.push(alphabet[(rand_u64(r) % (alphabet.len as u64)) as i64]);
        }
        Body(out);
    };
}
// Custom shrinker: Shrink(value) returns (next candidate, keep going), and the
// trailing Accept predicate returns true when the property holds. The chain is
// followed within budget, accepting only failing candidates, then reports the
// seed, original input and final shrunk value.
fn check_shrink<Value, Shrink, Accept>(t, input: Value, budget: i64 = 256, file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if budget < 0 { gt_fail_raw(t, "invalid shrink budget", file, line, "check_shrink"); }
    if Accept(input) { return; }
    var best = input;
    var current = input;
    var remaining = budget;
    while remaining > 0 {
        let candidate, more = Shrink(current);
        if !more { break; }
        current = candidate;
        remaining--;
        if !Accept(candidate) { best = candidate; }
    }
    gt_fail_raw(t, str("--seed ", t.seed, ": counterexample ", show(input), ", shrunk to ", show(best)), file, line, "check_shrink");
}
// A monotone predicate permits binary search for the first failing value.
fn check_int_monotone<Accept>(t, n: i64, low: i64, high: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if low > high { t.gt_fail_raw("expected low <= high", file, line); }
    t.property(n, file, line) { r =>
        let value = random_inclusive(r, low, high);
        gt_record(t);
        if !Accept(value) {
            var lo = low; var hi = value;
            while lo < hi {
                let mid = lo + (((hi as u64) - (lo as u64)) / 2) as i64;
                if Accept(mid) { lo = mid + 1; } else { hi = mid; }
            }
            gt_fail_raw(t, str("counterexample ", value, ", shrunk to ", lo), file, line, "check_int_monotone");
        }
    };
}
fn boundary_ints(low: i64, high: i64) -> i64[>..] {
    if low > high { return []; }
    var raw: i64[>..] = [];
    raw.push(low);
    if low < high { raw.push(low + 1); }
    raw.push(-1); raw.push(0); raw.push(1); raw.push(high);
    if high > low { raw.push(high - 1); }
    var out: i64[>..] = [];
    for value in raw {
        if value < low || value > high { continue; }
        var seen = false;
        for previous in out { if previous == value { seen = true; break; } }
        if !seen { out.push(value); }
    }
    sort(out);
    return out;
}
fn check_int_boundaries<Accept>(t, low: i64, high: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    let values = boundary_ints(low, high);
    t.each(values, file, line) { value =>
        gt_record(t);
        if !Accept(value) { gt_fail_raw(t, str("boundary counterexample ", value), file, line, "check_int_boundaries"); }
    };
}
// Arbitrary (not only monotone) integer property with deterministic shrinking
// toward the low bound and seed/case replay. Failures report the minimal local
// counterexample found by deleting half the distance to low at each step.
fn check_int_range<Accept>(t, n: i64, low: i64, high: i64, budget: i64 = 4096, file: u8[:] = src_file(), line: i64 = src_line()) {
    if low > high { t.gt_fail_raw("expected low <= high", file, line); }
    if n <= 0 { t.fail("empty parameter range", file, line); }
    if budget < 0 { t.gt_fail_raw("invalid shrink budget", file, line); }
    t.generated(n, file, line) { i =>
        let r = property_rng(t.seed, i);
        let value = random_inclusive(r, low, high);
        gt_record(t);
        if !Accept(value) {
            var best = value;
            var changed = true;
            let distance = (value as u64) - (low as u64);
            if distance <= budget as u64 {
                // Exhaustive scan inside the budget guarantees the smallest
                // failing value in [low, value], including non-monotone predicates.
                var candidate = low;
                while candidate <= value {
                    if !Accept(candidate) { best = candidate; break; }
                    if candidate == value { break; }
                    candidate++;
                }
                changed = false;
            }
            while changed {
                changed = false;
                if best != low && !Accept(low) { best = low; changed = true; continue; }
                if best > low {
                    let span = (best as u64) - (low as u64);
                    var delta = (span / 2) as i64;
                    if delta < 1 { delta = 1; }
                    let candidate = best - delta;
                    if !Accept(candidate) { best = candidate; changed = true; }
                }
            }
            gt_fail_raw(t, str("counterexample ", value, ", shrunk to ", best, " (range ", low, "..", high, ")"), file, line, "check_int_range");
        }
    };
}
// Deterministic multi-variable integer shrinker. Small domains are scanned
// exhaustively for the lexicographically smallest failing (a, b); larger
// domains shrink each coordinate toward its low bound and keep failures only.
fn check_int_pair<Accept>(t, n: i64, a_low: i64, a_high: i64, b_low: i64, b_high: i64, budget: i64 = 4096, file: u8[:] = src_file(), line: i64 = src_line()) {
    if a_low > a_high || b_low > b_high { t.gt_fail_raw("expected valid property ranges", file, line); }
    if n <= 0 { t.fail("empty parameter range", file, line); }
    if budget < 0 { t.gt_fail_raw("invalid shrink budget", file, line); }
    t.generated(n, file, line) { i =>
        let r = property_rng(t.seed, i);
        let a = random_inclusive(r, a_low, a_high);
        let b = random_inclusive(r, b_low, b_high);
        gt_record(t);
        if !Accept(a, b) {
            var best_a = a; var best_b = b;
            let a_span = (a_high as u64) - (a_low as u64);
            let b_span = (b_high as u64) - (b_low as u64);
            if a_span <= budget as u64 && b_span <= budget as u64 && a_span + 1 <= (budget as u64) / (b_span + 1) {
                var found = false;
                var candidate_a = a_low;
                while !found && candidate_a <= a_high {
                    var candidate_b = b_low;
                    while candidate_b <= b_high {
                        if !Accept(candidate_a, candidate_b) {
                            best_a = candidate_a; best_b = candidate_b; found = true; break;
                        }
                        if candidate_b == b_high { break; }
                        candidate_b++;
                    }
                    if candidate_a == a_high { break; }
                    candidate_a++;
                }
            } else {
                var changed = true;
                while changed {
                    changed = false;
                    if best_a != a_low && !Accept(a_low, best_b) { best_a = a_low; changed = true; continue; }
                    if best_a > a_low {
                        let span = (best_a as u64) - (a_low as u64);
                        var delta = (span / 2) as i64;
                        if delta < 1 { delta = 1; }
                        let candidate = best_a - delta;
                        if !Accept(candidate, best_b) { best_a = candidate; changed = true; continue; }
                    }
                    if best_b != b_low && !Accept(best_a, b_low) { best_b = b_low; changed = true; continue; }
                    if best_b > b_low {
                        let span = (best_b as u64) - (b_low as u64);
                        var delta = (span / 2) as i64;
                        if delta < 1 { delta = 1; }
                        let candidate = best_b - delta;
                        if !Accept(best_a, candidate) { best_b = candidate; changed = true; }
                    }
                }
            }
            gt_fail_raw(t, str("counterexample (", a, ", ", b, "), shrunk to (", best_a, ", ", best_b, ")"), file, line, "check_int_pair");
        }
    };
}
// Delete chunks, then individual bytes. The budget bounds expensive predicates.
// This also works for non-monotone predicates. Never report a passing candidate.
fn check_bytes<Accept>(t, input: u8[:], budget: i64 = 256, file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if budget < 0 { gt_fail_raw(t, "invalid shrink budget", file, line, "check_bytes"); }
    if Accept(input) { return; }
    var best = str(input);
    var size = best.len;
    var remaining = budget;
    while size > 0 && remaining > 0 {
        var start = 0;
        while start + size <= best.len && remaining > 0 {
            let candidate = str(best[..start], best[start + size..]);
            remaining--;
            if !Accept(candidate) { best = copy(candidate); } else { start += if size == 1 { 1 } else { size }; }
        }
        size /= 2;
    }
    gt_fail_raw(t, str("--seed ", t.seed, ": counterexample ", input.len, " bytes, shrunk to ", best.len, " bytes: ", show(best[..])), file, line, "check_bytes");
}
fn is_some<T>(t, value: T?, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if !value { gt_fail_raw(t, str("expected present reference", note(reason)), file, line, "is_some"); }
}
fn is_none<T>(t, value: T?, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if value { gt_fail_raw(t, str("expected absent reference", note(reason)), file, line, "is_none"); }
}
fn require_some<T>(t, value: T?, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) -> T& {
    gt_record(t);
    if value { return value; }
    gt_fail_raw(t, str("expected present reference", note(reason)), file, line, "require_some");
    abort("unreachable");
}
fn is_file(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if !file_exists(path) { gt_fail_raw(t, str("expected file: ", path, note(reason)), file, line, "is_file"); }
}
fn is_dir(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if !is_dir(path) { gt_fail_raw(t, str("expected directory: ", path, note(reason)), file, line, "is_dir"); }
}
fn is_sorted(t, items, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    for value, i in items {
        if i > 0 && value < items[i - 1] { gt_fail_raw(t, str("out of order at index ", i, note(reason)), file, line, "is_sorted"); }
    }
}
fn is_unique(t, items, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    for value, i in items {
        for j in i {
            if items[j] == value { gt_fail_raw(t, str("duplicate at indices ", j, " and ", i, ": ", value, note(reason)), file, line, "is_unique"); }
        }
    }
}
fn multiset_equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if actual.len != expected.len { gt_fail_raw(t, str("expected length ", expected.len, ", got ", actual.len, note(reason)), file, line, "multiset_equal", show(actual), show(expected)); }
    var used: bool[>..] = [];
    used.resize(actual.len, false);
    for value, i in expected {
        var matched = false;
        for item, j in actual {
            if !used[j] && item == value { used[j] = true; matched = true; break; }
        }
        if !matched { gt_fail_raw(t, str("missing occurrence at expected index ", i, ": ", value, note(reason)), file, line, "multiset_equal", show(actual), show(expected)); }
    }
}
