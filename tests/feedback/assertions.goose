import testing from "../../testing";
import process from "../../process";
// M4, M5, m3: typed collection/range/identity assertions and reusable
// fixture/directory helpers in testing (no process import required for files).
fn test_collections(t: Test&) {
    t.contains_item([1, 2, 3], 2, "contains item");
    t.excludes_item([1, 2, 3], 4, "excludes item");
    t.items_equal([1, 2], [1, 2], "same items");
    t.set_equal([1, 2], [2, 1], "same set");
    t.less_than(1, 2, "less");
    t.greater_than(3, 2, "greater");
    t.is_in_range(5, 0, 10, "in range");
    t.equal("a", "a", "equal reason");
    t.not_equal("a", "b", "not equal reason");
    t.bytes_equal("a", "a", "bytes reason");
    t.approx_equal(1.0, 1.0, 0.1, "approx reason");
    t.is_true(true, "boolean reason");
}
fn test_files_and_links(t: Test&) {
    let dir = t.sandbox();
    t.write_fixture(dir, "a/b.txt", "data");
    t.make_fixture_dir(dir, "empty/sub");
    let link = t.symlink(str(dir, "/a/b.txt"), str(dir, "/alias"));
    let hard = t.hardlink(str(dir, "/a/b.txt"), str(dir, "/hard"));
    t.file_id_equal(str(dir, "/a/b.txt"), link);
    t.file_id_equal(link, hard, "hardlink identity");
    t.entries_equal(dir, ["a", "alias", "empty", "hard"]);
    t.equal(t.entry_names(dir).len > 0, true);
    t.file_bytes_equal(t.write_fixture(dir, "x.txt", "abc"), "abc");
}
