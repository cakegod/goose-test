import testing from "../../testing";
// M4, m3: typed assertions and file_id_equal name values, paths and reason.
fn test_contains_item(t: Test&) { t.contains_item([1, 2], 3, "item reason"); }
fn test_items_equal(t: Test&) { t.items_equal([1, 2], [1, 3], "items reason"); }
fn test_less_than(t: Test&) { t.less_than(3, 2, "less reason"); }
fn test_file_id_equal(t: Test&) {
    let dir = t.sandbox();
    t.write_fixture(dir, "a", "x");
    t.write_fixture(dir, "b", "y");
    t.file_id_equal(str(dir, "/a"), str(dir, "/b"), "identity reason");
}
