fn is_present(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !file_exists(path) && !is_dir(path) { gt_fail_raw(t, str("expected path to exist: ", path, note(reason)), file, line, "is_present"); }
}
fn is_absent(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if file_exists(path) || is_dir(path) { gt_fail_raw(t, str("expected path to be absent: ", path, note(reason)), file, line, "is_absent"); }
}
fn is_file(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if !file_exists(path) { gt_fail_raw(t, str("expected file: ", path, note(reason)), file, line, "is_file"); }
}
fn is_dir(t, path: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    if !is_dir(path) { gt_fail_raw(t, str("expected directory: ", path, note(reason)), file, line, "is_dir"); }
}
fn file_bytes_equal(t, path: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_file_bytes(t, path, expected, reason, file, line, "file_bytes_equal");
}
fn file_id_equal(t, left: u8[:], right: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    let result = gt_same_file(str(left, "\0"), str(right, "\0"));
    if result < 0 { gt_fail_raw(t, str("cannot stat file identity: ", left, " and ", right, note(reason)), file, line, "file_id_equal"); }
    else if result != 0 { gt_fail_raw(t, str("expected same file: ", left, " and ", right, " have different device/inode", note(reason)), file, line, "file_id_equal"); }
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
