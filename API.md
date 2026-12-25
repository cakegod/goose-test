# goose-test API by task

Run `goose-test --api` for a compilable reference. See [runner options](README.md) or `goose-test COMMAND --help`. The
[API suite](tests/feedback/api.goose) is a runnable example.

## Naming

- `is_*` checks a property of the first argument. Opposites use paired names
  such as `is_true` and `is_false`, or `is_empty` and `is_not_empty`.
- `equal` and `not_equal` compare values. A specialized equality check ends
  in `_equal`. For instance, `items_equal` preserves order and `multiset_equal`
  preserves multiplicities.
- Relations read in argument order, as in `less_than(actual, bound)` or
  `contains_item(items, item)`. Assertion failures use the method name in
  the JSONL `check` field.
- `each(values, prefix)` and `cases(count, prefix)` label each index.
  Omit the prefix or pass `""` for numeric rows. Use `named(str(i))` for a decimal label. Use `named_id(id, label)` for an explicit stable ID.
- `env_or_skip(name, hint)` and `env_lines_or_skip(name, hint)` require a
  nonempty variable. Allow skips explicitly when the input is optional.

## Check a value

Pass actual first and expected second. Optional arguments follow in the order reason, file, line. Prefer
`t.equal(count, 105, "item classes")` over a manual failure guard followed by
another assertion. `t.fail` only records a check if reached; use `t.is_true(ok)`
for a positive check even if zero assertions are otherwise allowed.

| Task | Methods on `t` |
| --- | --- |
| Boolean | `is_true`, `is_false` |
| Values | `equal`, `not_equal`, `approx_equal`, `less_than`, `greater_than`, `is_in_range` |
| JSON | `json_equal` ignores object order, preserves array order and compares number spellings exactly. Duplicate keys fail. |
| Bytes / text | `contains`, `excludes`, `starts_with`, `ends_with`, `bytes_equal` |
| Optional reference | `is_some`, `is_none`, `require_some` |
| Sequence | `is_empty`, `is_not_empty`, `contains_item`, `excludes_item`, `is_sorted` (nondecreasing), `is_unique` |
| Equality | `items_equal` (ordered), `set_equal` (ignores counts), `multiset_equal` (unordered, preserves counts) |

`is_unique` and `multiset_equal` use pairwise equality for small expected tables;
they take quadratic time and don't require a hash function. `require_some`
returns a borrowed reference, not a copy. Use `let field .= t.require_some(json::member(row, "fields"));`
for self-referential nodes. A present JSON null is still a present reference.

## Generated inputs

Use one `generated(n)` or property block per function. Keep table rows in
separate functions. `check_int_monotone(n, low, high)` uses binary search
for a predicate that changes from true to false once. Use
`check_int_range(n, low, high)` for arbitrary predicates. Both ranges are
inclusive. A stale case fails replay until that case runs successfully.

## Tables, files and applications

```goose
import testing;
import process;

fn test_upper(t: Test&) {
    t.each([["a", "A"], ["a 2!", "A 2!"], ["", ""]]) { row =>
        let input = t.fixture("input", row[0]);
        let out, err = t.expect([t.binary("app"), input]);
        t.bytes_equal(out, row[1]);
        t.is_empty(err);
    };
}
```

`t.each(values)` uses numbered rows just like `cases`. `t.fixture(relative, data)` and `t.temp_dir(relative)` share the
current row’s directory. Outside rows the directory belongs to the function.
Use an explicit root to share state. Each call to `sandbox()` creates a fresh directory.
`t.read_fixture(relative)` defaults to the suite directory unless `fixtures=`
is configured. `t.binary("app")` resolves `binary.app=` or `GOOSE_TEST_BINARY_app`;
it does not build the application. For compile-time inclusion use Goose’s `embed_file` with a literal path. See [project mode](README.md#configuration).

## Share assertions

Use a generic helper throughout the call chain. Forward the caller's source
location and include the helper context in the reason:

```goose
fn check_name<T>(t: T&, actual: u8[:], file: u8[:] = src_file(), line: i64 = src_line()) {
    t.equal(actual, "Sword", "check_name: item name", file, line);
}
```

Without forwarding, the reported line is the assertion inside the helper.
Built-in helpers that validate their arguments (for example `cases(0)`,
`property_bytes`, `named("")`, `write_fixture`, process `expect` and `reject`)
report the suite line that called them.
`t.context(key, value) { ... };` adds context on failure. `done_row()` exits
through nested contexts. `t.preserve(path) { ... };` still compares the file when the block exits through
`done_row()`. Use
`check_bytes` for byte shrinking.

## Files and processes

Use `file_bytes_equal(path, expected)` to compare file contents,
`file_id_equal(left, right)` to check device and inode, and
`entries_equal(path, names)` to compare directory entries without ordering.
`hardlink(source, dest)` and `symlink(source, dest)` return the destination path.
On a sandbox both arguments are sibling names relative to its root.

Prefer `sandbox`, `fixture`, `make_fixture_dir`, `read_fixture`, `entry_names`,
`is_file`, `is_dir`, `is_present`, `is_absent` and `file_bytes_equal`. `entry_names` returns NUL-separated names and
preserves names containing newlines.

With `import process`, use:

```goose
let status, stdout, stderr = t.run(argv, opts);
let out, err = t.expect(["/bin/true"]);
let text, warnings = t.expect(argv, opts, 0, "catalog export");
t.reject(argv, "invalid option", opts, 1);
```

`run` returns status without asserting it. `expect` checks a normal exit;
`reject` also checks for empty stdout and a diagnostic in stderr.
The same three methods and `dir.fixture(relative, data)` work inside `in_sandbox`.
Use `t.write_fixture(root, relative, data)` for an explicit directory.
Setup operations do not count as assertions. Each `expect` or `reject` counts once.
`run` and `expect` take an optional `ProcessOptions` after argv. For `reject`
it follows the required stderr fragment. Both checked calls accept expected
exit code, reason, file and line after options. Default exits are 0 and 1.
`run` returns -2 for timeout, -3 for output overflow and -128-signal for signals.
`ProcessOptions` inherits by default and overlays supplied entries.
`clear_environment: true`
replaces the environment, even with no entries. Diagnostics show variable names,
not their values; argv and captured output can still contain sensitive text.
Use `--keep-failed` to retain failed scratch directories.

`bytes_equal`, `file_bytes_equal` and snapshot mismatches show a zero-based byte offset, one-based line and byte column (LF boundaries), and bounded hex previews.
