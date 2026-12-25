import testing from "../../testing";
import process from "../../process";
// Public helper validation failures point at the calling suite line.
fn test_cases_line(t: Test&) {
    t.each(0) { _ => {} };
}
fn test_property_bytes_line(t: Test&) {
    t.property_bytes(2, "", 4) { _ => {} };
}
fn test_int_range_line(t: Test&) {
    t.check_int(1, 2, Sample.Random { 0 }) { n => n > 0 };
}
fn test_boundaries_line(t: Test&) {
    t.check_int(5, 1) { n => n > 0 };
}
fn test_named_line(t: Test&) {
    t.named("") {};
}
fn test_expect_line(t: Test&) {
    t.count(Count.Assertions, -1);
}
fn test_done_row_line(t: Test&) {
    t.done_row();
}
fn test_write_fixture_line(t: Test&) {
    t.fixture("../escape", "x", Scratch.At { t.temp_dir() });
}
fn test_process_line(t: Test&) {
    t.command(["/definitely/not/a/binary"]);
}
fn test_reject_line(t: Test&) {
    t.command(["/bin/sh", "-c", "printf out; exit 1"], ProcessOptions {}, Exit.Reject { "boom" });
}
fn test_run_line(t: Test&) {
    t.in_sandbox() { dir =>
        dir.command(["/bin/true"], ProcessOptions { cwd: "/" }, Exit.Raw);
    };
}
fn test_named_id_line(t: Test&) {
    t.named("first", Key.Id { "dup" }) { t.check(true); };
    t.named("second", Key.Id { "dup" }) {};
}
