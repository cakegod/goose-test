fn approx_equal(t, actual: f64, expected: f64, tolerance: f64, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) { gt_record(t);
    if !(tolerance >= 0.0 && tolerance <= 1.7976931348623157e308 && abs(actual - expected) <= tolerance) {
        gt_fail_raw(t, str("expected ", expected, " +/- ", tolerance, ", got ", actual, note(reason)), site.file, site.line, "approx_equal", show(actual), show(expected));
    }
}
fn require_some<T>(t, value: T?, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) -> T& {
    gt_record(t);
    if value { return value; }
    gt_fail_raw(t, str("expected present reference", note(reason)), site.file, site.line, "require_some");
    abort("unreachable");
}
