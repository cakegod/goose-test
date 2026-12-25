fn is_empty(t, value, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if value.len != 0 { gt_fail_raw(t, str("expected empty value, got ", show(value), note(reason)), file, line, "is_empty", show(value), "empty"); }
}
fn is_not_empty(t, value, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if value.len == 0 { gt_fail_raw(t, str("expected nonempty value", note(reason)), file, line, "is_not_empty", "empty", "nonempty"); }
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
