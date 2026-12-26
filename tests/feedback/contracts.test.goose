import testing;
import process;
import std;
fn wrapped(t: Test&) {
    t.it("one") {
        let path = t.fixture("f", "old");
        t.preserve(path) {
            t.fixture("f", "new", Scratch.At { t.temp_dir() });
            t.done_row();
        };
    };
}
fn bare(t: Test&) {
    let path = t.fixture("f", "old");
    t.file_bytes_equal(path, "old");
    t.preserve(path) {
        t.fixture("f", "new", Scratch.At { t.temp_dir() });
        return;
    };
}
fn setup_only(t: Test&) {
    let path = t.fixture("f", "old");
    t.link(path, str(t.temp_dir(), "/g"), Link.Hard);
}
fn isolation(t: Test&) {
    t.each([1, 2]) { i =>
        let missing = str(t.temp_dir(), "/f"); t.equal(file_exists(missing) || is_dir(missing), false);
        t.file_bytes_equal(t.fixture("f", str(i)), str(i));
    };
}
fn duplicate_property(t: Test&) {
    t.each(2, true) { i, _ => t.check(i >= 0 && i <= 1); };
    t.each(2, true) { i, _ => t.check(i >= 0 && i <= 1); };
}
