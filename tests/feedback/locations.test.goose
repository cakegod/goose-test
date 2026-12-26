import testing from "../../testing";
import process from "../../process";
// Public helper validation failures point at the calling suite line.
fn cases_line(t: Test&) {
    t.each(0) { _ => {} };
}
fn property_bytes_line(t: Test&) {
    t.property_bytes(2, "", 4) { _ => {} };
}
fn int_range_line(t: Test&) {
    t.check_int(1, 2, Sample.Random { 0 }) { n => n > 0 };
}
fn boundaries_line(t: Test&) {
    t.check_int(5, 1) { n => n > 0 };
}
fn named_line(t: Test&) {
    t.it("") {};
}
fn expect_line(t: Test&) {
    t.count(Count.Assertions, -1);
}
fn done_row_line(t: Test&) {
    t.done_row();
}
fn write_fixture_line(t: Test&) {
    t.fixture("../escape", "x", Scratch.At { t.temp_dir() });
}
fn process_line(t: Test&) {
    t.command(["/definitely/not/a/binary"]);
}
fn reject_line(t: Test&) {
    t.command(["/bin/sh", "-c", "printf out; exit 1"], ProcessOptions {}, Exit.Reject { "boom" });
}
fn run_line(t: Test&) {
    t.in_sandbox() { dir =>
        dir.command(["/bin/true"], ProcessOptions { cwd: "/" }, Exit.Raw);
    };
}
fn named_id_line(t: Test&) {
    t.it("same") { t.check(true); };
    t.it("same") {};
}
