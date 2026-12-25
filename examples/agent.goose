// goose-test API 2 (Goose v2026.6). Save as tests/agent.goose.
// goose-test agent::test_values --debug       fast feedback
// goose-test agent --both --json -            verify both backends
// goose-test --failed                         replay recorded failures
// Strict by default. Check each test, row and generated iteration.
// Actual first, expected second, optional reason, then caller file and line.
import testing;
import process;

fn check_value<T>(t: T&, actual: i64, expected: i64, file: u8[:] = src_file(), line: i64 = src_line()) {
    t.equal(actual, expected, "double", file, line);
}
fn test_values(t: Test&) {
    t.each([[0, 0], [1, 2], [-3, -6]]) { row => check_value(t, row[0] * 2, row[1]); };
}

// Set binary.app in goose-test.conf or export GOOSE_TEST_BINARY_app.
// The executable reads the named file and uppercases ASCII without adding a newline.
fn test_upper(t: Test&) {
    t.each([["a", "A"], ["a 2!", "A 2!"], ["", ""]]) { row =>
        let input = t.fixture("input", row[0]);
        let out, err = t.expect([t.binary("app"), input]);
        t.bytes_equal(out, row[1]);
        t.is_empty(err);
    };
}

// Use is_true(ok) and is_false(ok) for booleans. Typed comparisons end in _equal.
// t.json_equal(a, b) ignores object order. Arrays are ordered. 1 differs from 1.0.
// t.reject(argv, "diagnostic") requires exit 1, empty stdout and matching stderr.
// Implicit fixtures are per row. Use t.write_fixture(root, name, data) to share.
// Use one generated property per function. Replay with --seed N --case I.
// Stable row IDs use t.named_id("id", "label") { ... }; and suite::test_name[id].
// --list discovers functions. list SUITE --rows executes code and can have side effects.
// Public methods by family
