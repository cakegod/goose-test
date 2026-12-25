import testing from "../../testing";
// M4, m3: typed assertions and file_id_equal name values, paths and reason.
fn test_contains_item(t: Test&) { t.compare([1, 2], 3, "item reason") { a, b => contains(a, b) }; }
fn test_items_equal(t: Test&) { t.items_equal([1, 2], [1, 3], Items.Ordered, "items reason"); }
fn test_less_than(t: Test&) { t.compare(3, 2, "less reason") { a, b => a < b }; }
fn test_file_id_equal(t: Test&) {
    let dir = t.temp_dir("", Scratch.Fresh);
    t.fixture("a", "x", Scratch.At { dir });
    t.fixture("b", "y", Scratch.At { dir });
    t.file_id_equal(str(dir, "/a"), str(dir, "/b"), "identity reason");
}
