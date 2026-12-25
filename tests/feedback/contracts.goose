import testing;
import process;
import std;
fn test_wrapped(t: Test&) {
    t.named("one") {
        let path = t.fixture("f", "old");
        t.context("case", 1) {
            t.preserve(path) {
                t.write_fixture(t.temp_dir(), "f", "new");
                t.done_row();
            };
        };
    };
}
fn test_bare(t: Test&) {
    let path = t.fixture("f", "old");
    t.file_bytes_equal(path, "old");
    t.preserve(path) {
        t.write_fixture(t.temp_dir(), "f", "new");
        return;
    };
}
fn test_setup_only(t: Test&) {
    let path = t.fixture("f", "old");
    t.hardlink(path, str(t.temp_dir(), "/g"));
}
fn test_isolation(t: Test&) {
    t.each([1, 2]) { i =>
        t.is_absent(str(t.temp_dir(), "/f"));
        t.file_bytes_equal(t.fixture("f", str(i)), str(i));
    };
}
fn test_duplicate_property(t: Test&) {
    t.generated(2) { i => t.is_in_range(i, 0, 1); };
    t.generated(2) { i => t.is_in_range(i, 0, 1); };
}
