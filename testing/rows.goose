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
fn cases<Body>(t, n: i64, prefix: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    t.gt_cases(n, prefix, file, line) { i => Body(i); };
}
// Approved early exit from a row callback. A bare `return` still fails.
fn done_row(t, file: u8[:] = src_file(), line: i64 = src_line()) {
    if t.iteration < 0 || t.in_generated { t.gt_fail_raw("done_row requires a named or numeric row", file, line); }
    t.row_done = true;
    return "" from execute;
}
