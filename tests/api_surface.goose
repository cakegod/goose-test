import testing;
// Concrete call sites for public API methods checked by tests/names.sh.
fn test_assertions(t: Test&) {
    t.contains([1, 2, 3], 2, "contains reason");
    t.not_contains([1, 2, 3], 4, "excludes reason");
    t.nonempty([1, 2], "nonempty reason");
    t.between(5, 0, 10, "between reason");
    t.starts_with("item", "it", "prefix reason");
    t.ends_with("item", "em", "suffix reason");
}
