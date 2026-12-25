import testing from "../../testing";
// M5, M13: temp_dir/sandbox lifetime, empty directories, copy/read/embed
// fixtures, suite-relative paths and repo root helpers.
fn test_fixture_helpers(t: Test&) {
    let d1 = t.temp_dir();
    let d2 = t.temp_dir();
    t.equal(d1, d2);
    let s1 = t.temp_dir("", Scratch.Fresh);
    let s2 = t.temp_dir("", Scratch.Fresh);
    t.compare(s1, s2, "fresh sandbox per call") { a, b => a != b };
    let empty = t.temp_dir("empty/sub", Scratch.At { s1 });
    t.equal(file_exists(empty) || is_dir(empty), true);
    t.entries_equal(s1, ["empty"]);
    let path = t.fixture("x/y.txt", "hello", Scratch.At { s2 });
    t.file_bytes_equal(path, "hello");
    let copied = t.fixture("copied.txt", t.read_fixture("data.txt"), Scratch.At { s2 });
    t.file_bytes_equal(copied, "fixture-data\n");
    t.equal(t.read_fixture("data.txt"), "fixture-data\n");
    t.check(find(t.path(Base.Fixtures, "fixtures.goose"), "tests/feedback/fixtures.goose") >= 0);
    t.check(find(t.path(Base.Suite), "tests/feedback") >= 0);
    t.check(t.path(Base.Repo).len > 0);
    let makefile = t.path(Base.Repo, "Makefile"); t.equal(file_exists(makefile) || is_dir(makefile), true);
    t.check(find(t.entry_names(s2), "copied.txt") >= 0);
}
