fn not_equal(t, actual, expected, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if actual == expected { gt_fail_raw(t, str("unexpected equality: both are ", show(actual), note(reason)), file, line, "not_equal", show(actual), show(expected)); }
}
fn approx_equal(t, actual: f64, expected: f64, tolerance: f64, reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !(tolerance >= 0.0 && tolerance <= 1.7976931348623157e308 && abs(actual - expected) <= tolerance) {
        gt_fail_raw(t, str("expected ", expected, " +/- ", tolerance, ", got ", actual, note(reason)), file, line, "approx_equal", show(actual), show(expected));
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
