fn skip(t, reason: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    if reason.len == 0 { t.gt_fail_raw("missing skip reason", file, line); }
    t.skipped = true;
    return str(reason) from execute;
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
// Context values are formatted only on failure, not on the hot path.
fn context<Body>(t, key: u8[:], value) {
    t.callbacks++;
    let reason = execute(t, false) { Body(); };
    t.callbacks--;
    if reason.len > 0 { return str(reason, "\n", key, " = ", show(value)) from execute; }
    if t.row_done { return "" from execute; }
}
fn expect_assertions(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n < 0 || t.expected_assertions >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid assertion expectation", file, line); }
    t.expected_assertions = n;
}
fn expect_cases(t, n: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    if n < 0 || t.expected_cases >= 0 || t.iteration >= 0 { t.gt_fail_raw("invalid case expectation", file, line); }
    t.expected_cases = n;
}
