import testing from "../../testing";
import process from "../../process";
// M4, M5, m3: typed collection/range/identity assertions and reusable
// fixture/directory helpers in testing (no process import required for files).
fn test_collections(t: Test&) {
    t.compare([1, 2, 3], 2, "contains item") { a, b => contains(a, b) };
    t.compare([1, 2, 3], 4, "excludes item") { a, b => !contains(a, b) };
    t.items_equal([1, 2], [1, 2], Items.Ordered, "same items");
    t.items_equal([1, 2], [2, 1], Items.Set, "same set");
    t.compare(1, 2, "less") { a, b => a < b };
    t.compare(3, 2, "greater") { a, b => a > b };
    t.check(5 >= 0 && 5 <= 10, "in range");
    t.equal("a", "a", "equal reason");
    t.compare("a", "b", "not equal reason") { a, b => a != b };
    t.bytes_equal("a", "a", "bytes reason");
    t.approx_equal(1.0, 1.0, 0.1, "approx reason");
    t.approx_close(1.0, 1.01, 0.02, Approx.Relative, "relative reason");
    t.approx_close(1.0, 1.0, 1.0, Approx.Ulp, "ulp reason");
    t.check(true, "boolean reason");
}
fn test_files_and_links(t: Test&) {
    let dir = t.temp_dir("", Scratch.Fresh);
    t.fixture("a/b.txt", "data", Scratch.At { dir });
    t.temp_dir("empty/sub", Scratch.At { dir });
    let link = t.link(str(dir, "/a/b.txt"), str(dir, "/alias"), Link.Symbolic);
    let hard = t.link(str(dir, "/a/b.txt"), str(dir, "/hard"), Link.Hard);
    t.file_id_equal(str(dir, "/a/b.txt"), link);
    t.file_id_equal(link, hard, "hardlink identity");
    t.entries_equal(dir, ["a", "alias", "empty", "hard"]);
    t.check(t.entry_names(dir).len > 0);
    t.file_bytes_equal(t.fixture("x.txt", "abc", Scratch.At { dir }), "abc");
}
