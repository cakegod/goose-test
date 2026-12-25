enum Key { Auto, Id { value: const u8[:] } }
fn named<Body>(t, label: u8[:], key: Key = Key.Auto, site: Site = Site { src_file(), src_line() }) {
    match key {
        Auto => { t.gt_named(label, label, false, site.file, site.line) { Body(); }; },
        Id id => { t.gt_named(label, id.value, true, site.file, site.line) { Body(); }; },
    }
}
fn gt_named<Body>(t, label: u8[:], id: u8[:], explicit: bool, file: u8[:], line: i64) {
    let key, error = t.gt_unique_label(id, explicit);
    if error.len > 0 { t.check(false, error, Site { file, line }); return; }
    t.gt_run_row(key, label, -1, false, file, line) { Body(); };
}
// Approved early exit from a row callback. A bare `return` still fails.
fn done_row(t, site: Site = Site { src_file(), src_line() }) {
    if t.iteration < 0 || t.in_generated { t.gt_fail_raw("done_row requires a named or numeric row", site.file, site.line); }
    t.row_done = true;
    return "" from execute;
}
