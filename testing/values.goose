extern fn gt_approx(actual: f64, expected: f64, tolerance: f64, mode: i32) -> i32;
enum Approx { Absolute, Relative, Ulp }
fn approx_close(t, actual: f64, expected: f64, tolerance: f64, mode: Approx = Approx.Absolute, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) { gt_record(t);
    let code = if mode == Approx.Absolute { 0 } else if mode == Approx.Relative { 1 } else { 2 };
    if gt_approx(actual, expected, tolerance, code as i32) == 0 {
        let name = if mode == Approx.Absolute { "absolute" } else if mode == Approx.Relative { "relative" } else { "ULP" };
        gt_fail_raw(t, str("expected ", expected, " +/- ", tolerance, " (", name, "), got ", actual, note(reason)), site.file, site.line, "approx_close", show(actual), show(expected));
    }
}
fn approx_equal(t, actual: f64, expected: f64, tolerance: f64, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) { gt_record(t);
    if actual != actual || expected != expected || tolerance != tolerance {
        gt_fail_raw(t, str("NaN is not comparable; expected ", expected, " +/- ", tolerance, ", got ", actual, note(reason)), site.file, site.line, "approx_equal", show(actual), show(expected));
        return;
    }
    if tolerance < 0.0 || !(actual == expected || abs(actual - expected) <= tolerance) {
        gt_fail_raw(t, str("expected ", expected, " +/- ", tolerance, ", got ", actual, note(reason)), site.file, site.line, "approx_equal", show(actual), show(expected));
    }
}
fn require_some<T>(t, value: T?, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) -> T& {
    gt_record(t);
    if value { return value; }
    gt_fail_raw(t, str("expected present reference", note(reason)), site.file, site.line, "require_some");
    abort("unreachable");
}
