// goose-test API 4 (Goose v2026.6). Save as tests/agent.goose.
// goose-test agent::test_values --debug       fast feedback
// goose-test agent --both --json -            verify both backends
// goose-test --failed                         replay recorded failures
// Strict by default. Check each test, row and generated iteration.
// Actual first, expected second, optional reason, then optional Site.
import testing;
import process;

fn check_value<T>(t: T&, actual: i64, expected: i64, site: Site = Site { src_file(), src_line() }) {
    t.equal(actual, expected, "double", site);
}
fn test_values(t: Test&) {
    t.each([[0, 0], [1, 2], [-3, -6]]) { row => check_value(t, row[0] * 2, row[1]); };
}

// Set binary.app in goose-test.conf or export GOOSE_TEST_BINARY_app.
// The executable reads the named file and uppercases ASCII without adding a newline.
fn test_upper(t: Test&) {
    t.each([["a", "A"], ["a 2!", "A 2!"], ["", ""]]) { row =>
        let input = t.fixture("input", row[0]);
        let _, out, err = t.command([t.binary("app"), input]);
        t.bytes_equal(out, row[1]);
        t.equal(err.len, 0);
    };
}

// Use t.check(ok) or t.check(!ok). Use t.compare(a, b) { x, y => x < y }; for both values on failure.
// t.json_equal(a, b) ignores object order. Arrays are ordered. 1 differs from 1.0.
// t.command(argv, ProcessOptions {}, Exit.Reject { "diagnostic" }) requires exit 1, empty stdout and matching stderr.
// Implicit fixtures are per row. Use t.fixture(name, data, Scratch.At { root }) to share.
// Use one generated property per function. Replay with --seed N --case I.
// Stable row IDs use t.named("label", Key.Id { "id" }) { ... }; and suite::test_name[id].
// --list discovers functions. list SUITE --rows executes code and can have side effects.
