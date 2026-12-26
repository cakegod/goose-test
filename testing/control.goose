enum Omit { Skip, Pending }
fn omit(t, kind: Omit, reason: u8[:], site: Site = Site { src_file(), src_line() }) {
    if kind == Omit.Skip {
        if reason.len == 0 { t.gt_fail_raw("missing skip reason", site.file, site.line); }
        t.skipped = true;
    } else {
        if reason.len == 0 { t.gt_fail_raw("missing pending reason", site.file, site.line); }
        t.pending_outcome = true;
    }
    return str(gt_plain(reason)) from execute;
}
fn gt_xfailable(check: u8[:]) -> bool {
    return check == "check" || check == "equal" || check == "compare" || check == "bytes_equal" || check == "json_equal" || check == "approx_equal" || check == "require_some" || check == "is_sorted" || check == "is_unique" || check == "items_equal" || check == "file_bytes_equal" || check == "file_id_equal" || check == "entries_equal" || check == "snapshot" || check == "command" || check == "check_int" || check == "check_int_pair" || check == "check_bytes" || check == "check_shrink";
}
fn xfail<Body>(t, reason: u8[:], site: Site = Site { src_file(), src_line() }, check: u8[:] = "") {
    if reason.len == 0 { return str(site.file, ":", site.line, ": failure: missing pending reason") from execute; }
    t.callbacks++;
    let message = execute(t, false) { Body(); };
    t.callbacks--;
    if t.row_done { return message from execute; }
    if t.skipped { return message from execute; }
    if t.pending_outcome { return message from execute; }
    if message.len == 0 {
        return str(site.file, ":", site.line, ": failure: unexpected pass (XPASS): ", reason) from execute;
    }
    // Setup errors and framework misuse stay failures, not expected failures.
    if !gt_xfailable(t.last_check) || (check.len > 0 && t.last_check != check) { return message from execute; }
    let clean = gt_plain(reason);
    t.pending_outcome = true;
    let newline = find(message, "\n");
    let end = if newline < 0 { message.len } else { newline };
    return str("pending: ", clean, " (", message[..end], ")", message[end..]) from execute;
}
// Internal context values are formatted only on failure, not on the hot path.
fn gt_context<Body>(t, key: u8[:], value) {
    t.callbacks++;
    let reason = execute(t, false) { Body(); };
    t.callbacks--;
    if reason.len > 0 { return str(reason, "\n", key, " = ", show(value)) from execute; }
    if t.row_done { return "" from execute; }
}
enum Count { Assertions, Cases }
fn count(t, kind: Count, n: i64, site: Site = Site { src_file(), src_line() }) {
    if kind == Count.Assertions {
        if n < 0 || t.expected_assertions >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid assertion expectation", site.file, site.line); }
        t.expected_assertions = n;
    } else {
        if n < 0 || t.expected_cases >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid case expectation", site.file, site.line); }
        t.expected_cases = n;
    }
}
