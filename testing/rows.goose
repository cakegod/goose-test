// Approved early exit from a row callback. A bare `return` still fails.
fn done_row(t, site: Site = Site { src_file(), src_line() }) {
    if t.iteration < 0 || t.in_generated { t.gt_fail_raw("done_row requires a row", site.file, site.line); }
    t.row_done = true;
    return "" from execute;
}
// The only way to name a row inside a test function.
fn it<Body>(t, name: u8[:], site: Site = Site { src_file(), src_line() }) {
    if name.len == 0 || find(name, "\n") >= 0 || find(name, "\r") >= 0 || find(name, "\0") >= 0 || find(name, "[") >= 0 || find(name, "]") >= 0 {
        t.gt_fail_raw(str("invalid it name: ", gt_plain(name)), site.file, site.line);
        return;
    }
    var all_digits = true;
    for c in name { if c < '0' || c > '9' { all_digits = false; break; } }
    if all_digits { t.gt_fail_raw(str("invalid it name: numeric names are reserved for t.each: ", name), site.file, site.line); return; }
    let key, error = t.gt_unique_label(name, true);
    if error.len > 0 { t.gt_fail_raw(error, site.file, site.line); return; }
    t.gt_run_row(key, name, -1, false, site.file, site.line) { Body(); };
}
fn gt_named<Body>(t, label: u8[:], id: u8[:], explicit: bool, file: u8[:], line: i64) {
    t.gt_run_row(id, label, -1, false, file, line) { Body(); };
}
