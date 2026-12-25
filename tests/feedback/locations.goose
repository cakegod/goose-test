import testing from "../../testing";
import process from "../../process";
// Public helper validation failures point at the calling suite line.
fn test_cases_line(t: Test&) {
    t.cases(0) { _ => {} };
}
fn test_property_bytes_line(t: Test&) {
    t.property_bytes(2, "", 4) { _ => {} };
}
fn test_int_range_line(t: Test&) {
    t.check_int_range(0, 1, 2) { n => n > 0 };
}
fn test_boundaries_line(t: Test&) {
    t.check_int_boundaries(5, 1) { n => n > 0 };
}
fn test_named_line(t: Test&) {
    t.named("") {};
}
fn test_expect_line(t: Test&) {
    t.expect_assertions(-1);
}
fn test_done_row_line(t: Test&) {
    t.done_row();
}
fn test_write_fixture_line(t: Test&) {
    t.write_fixture(t.temp_dir(), "../escape", "x");
}
fn test_process_line(t: Test&) {
    t.expect(["/definitely/not/a/binary"]);
}
fn test_reject_line(t: Test&) {
    t.reject(["/bin/sh", "-c", "printf out; exit 1"], "boom");
}
fn test_run_line(t: Test&) {
    t.in_sandbox() { dir =>
        dir.run(["/bin/true"], ProcessOptions { cwd: "/" });
    };
}
fn test_named_id_line(t: Test&) {
    t.named_id("dup", "first") { t.is_true(true); };
    t.named_id("dup", "second") {};
}
