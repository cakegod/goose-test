fn is_sorted(t, items, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    for value, i in items {
        if value != value { gt_fail_raw(t, str("NaN at index ", i, " is not sortable", note(reason)), site.file, site.line, "is_sorted"); return; }
        if i > 0 && value < items[i - 1] { gt_fail_raw(t, str("out of order at index ", i, ": expected ", items[i - 1], ", got ", value, note(reason)), site.file, site.line, "is_sorted"); }
    }
}
fn is_unique(t, items, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    for value, i in items {
        if value != value { gt_fail_raw(t, str("NaN at index ", i, " is not comparable", note(reason)), site.file, site.line, "is_unique"); return; }
        for j in i {
            if items[j] == value { gt_fail_raw(t, str("duplicate at indices ", j, " and ", i, ": ", value, note(reason)), site.file, site.line, "is_unique"); }
        }
    }
}
enum Items { Ordered, Set, Multiset }
fn items_equal(t, actual, expected, mode: Items = Items.Ordered, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    if mode == Items.Ordered {
        if actual.len != expected.len { gt_fail_raw(t, str("expected ", expected.len, " items, got ", actual.len, ": expected ", show(expected), ", got ", show(actual), note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); return; }
        var i = 0;
        while i < actual.len && actual[i] == expected[i] { i++; }
        if i < actual.len { gt_fail_raw(t, str("item ", i, " differs: expected ", show(expected[i]), ", got ", show(actual[i]), note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); }
    } else if mode == Items.Set {
        for value in actual {
            var found = false;
            for wanted in expected { if value == wanted { found = true; break; } }
            if !found { gt_fail_raw(t, str("unexpected item ", show(value), " in ", show(actual), "; expected ", show(expected), note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); return; }
        }
        for value in expected {
            var found = false;
            for wanted in actual { if value == wanted { found = true; break; } }
            if !found { gt_fail_raw(t, str("missing item ", show(value), " in ", show(actual), note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); return; }
        }
    } else {
        if actual.len != expected.len { gt_fail_raw(t, str("expected length ", expected.len, ", got ", actual.len, note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); }
        var used: bool[>..] = [];
        used.resize(actual.len, false);
        for value, i in expected {
            var matched = false;
            for item, j in actual {
                if !used[j] && item == value { used[j] = true; matched = true; break; }
            }
            if !matched { gt_fail_raw(t, str("missing occurrence at expected index ", i, ": ", value, note(reason)), site.file, site.line, "items_equal", show(actual), show(expected)); }
        }
    }
}
fn contains(t, items, needle, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    var found = false;
    for value in items { if value == needle { found = true; break; } }
    if !found { gt_fail_raw(t, str("expected to contain ", show(needle), " in ", show(items), note(reason)), site.file, site.line, "contains", show(items), show(needle)); }
}
fn not_contains(t, items, needle, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    var found = false;
    for value in items { if value == needle { found = true; break; } }
    if found { gt_fail_raw(t, str("expected not to contain ", show(needle), " in ", show(items), note(reason)), site.file, site.line, "not_contains", show(items), show(needle)); }
}
fn nonempty(t, items, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    if items.len == 0 { gt_fail_raw(t, str("expected nonempty value", note(reason)), site.file, site.line, "nonempty", "0", "> 0"); }
}
fn between(t, value, low, high, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) {
    gt_record(t);
    var expected: u8[>..] = str(show(low), "..", show(high));
    if value < low || value > high { gt_fail_raw(t, str("expected ", show(value), " between ", expected, note(reason)), site.file, site.line, "between", show(value), expected); }
}
