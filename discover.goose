import std;
import os;
import dictionary;
var scan_path: u8[>..] = [];
// Consume a lexical token. Never inspect comment or literal contents for declarations.
fn token(src: u8[:], pos: i64&) -> const u8[:] {
    while pos < src.len {
        let start = pos;
        let c = src[pos]; pos++;
        if c <= 32 { continue; }
        if starts_with(src[start..], "//") { while pos < src.len && src[pos] != '\n' { pos++; } continue; }
        if starts_with(src[start..], "/*") {
            var depth = 1; pos++;
            while pos < src.len && depth > 0 {
                if starts_with(src[pos..], "/*") { depth++; pos += 2; }
                else if starts_with(src[pos..], "*/") { depth--; pos += 2; }
                else { pos++; }
            }
            if depth != 0 { abort(str(scan_path, ": unterminated comment")); } continue;
        }
        if c == '"' || c == '\'' {
            let raw = start > 0 && src[start - 1] == 'r';
            var closed = false;
            while pos < src.len {
                let a = src[pos]; pos++;
                if a == c { closed = true; break; }
                if !raw && a == '\\' && pos < src.len { pos++; }
            }
            if !closed { abort(str(scan_path, ": unterminated string literal")); }
        } else if ident(c) { while pos < src.len && ident(src[pos]) { pos++; } }
        return src[start..pos];
    }
    return "";
}
fn ident(c: u8) -> bool { (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' }
fn skip_extern(src: u8[:], pos: i64&) {
    var braces = 0;
    while pos < src.len {
        let t = token(src, pos);
        if t.len == 0 { break; }
        if t == "{" { braces++; }
        else if t == "}" {
            if braces > 0 { braces--; }
            if braces == 0 { break; }
        } else if t == ";" && braces == 0 { break; }
    }
}
fn parent(path: u8[:]) -> const u8[:] {
    var i = path.len;
    while i > 0 {
        i--;
        if path[i] == '/' { return path[..i]; }
    }
    return ".";
}
fn base_name(path: u8[:]) -> const u8[:] {
    var start = 0;
    for c, i in path { if c == '/' { start = i + 1; } }
    return path[start..];
}
fn each_has_second_arg(src: u8[:], pos: i64) -> bool {
    if token(src, pos) != "(" { return false; }
    var parens = 1; var brackets = 0; var braces = 0;
    while pos < src.len {
        let t = token(src, pos);
        if t.len == 0 { break; }
        if t == "(" { parens++; }
        else if t == ")" { parens--; if parens == 0 { return false; } }
        else if t == "[" { brackets++; }
        else if t == "]" { brackets--; }
        else if t == "{" { braces++; }
        else if t == "}" { braces--; }
        else if t == "," && parens == 1 && brackets == 0 && braces == 0 { return true; }
    }
    return false;
}
fn clean_path(path: u8[:]) -> const u8[:] {
    var p = path;
    while starts_with(p, "./") { p = p[2..]; }
    return p;
}
fn signature(src: u8[:], start: i64, path: u8[:], name: u8[:]) -> bool {
    var pos = start;
    let open = token(src, pos); let arg = token(src, pos);
    if open != "(" || arg.len == 0 || !ident(arg[0]) || token(src, pos) != ":" || token(src, pos) != "Test" || token(src, pos) != "&" || token(src, pos) != ")" || token(src, pos) != "{" {
        return false;
    }
    return true;
}
fn reserved_module(name: u8[:]) -> bool {
    return name == "std" || name == "os" || name == "json" || name == "dictionary" || name == "math" || name == "goose_test_runner";
}
fn near_miss(name: u8[:]) -> bool {
    if starts_with(name, "test_") { return false; }
    if starts_with(name, "_test") { return true; }
    if name.len >= 4 && (name[..4] == "Test" || name[..4] == "test" || name[..4] == "TEST") {
        if name.len == 4 { return true; }
        let c = name[4];
        if !(c >= 'a' && c <= 'z') { return true; }
    }
    return false;
}
fn takes_test_ref(src: u8[:], pos: i64) -> bool {
    var p = pos;
    if token(src, p) != "(" { return false; }
    var depth = 1;
    while p < src.len && depth > 0 {
        let tok = token(src, p);
        if tok.len == 0 { break; }
        if tok == "(" { depth++; }
        else if tok == ")" { depth--; }
        else if depth == 1 && tok == "Test" {
            var q = p;
            if token(src, q) == "&" { return true; }
        }
    }
    return false;
}
fn line_at(src: u8[:], pos: i64) -> i64 {
    var line = 1;
    for c in src[..pos] { if c == '\n' { line++; } }
    return line;
}
fn forbidden_member(name: u8[:]) -> bool {
    return name == "assertions" || name == "checks" || name == "failed" || name == "pending_outcome" || name == "skipped" || name == "expected_assertions" || name == "expected_cases" || name == "incomplete" || name == "callbacks" || name == "outcome" || name == "snapshots" || name == "strict" || name == "allow_skipped" || name == "last_check" || name == "source_cache" || name == "source_starts" || name == "current_label" || name == "current_start" || name == "sandbox_id" || name == "rows";
}
fn forbidden_internal(name: u8[:]) -> bool {
    return name == "gt_record" || name == "gt_fail_raw" || name == "gt_run_row" || name == "gt_apply_policy" || name == "gt_compare_bytes" || name == "gt_file_bytes" || name == "gt_unique_label" || name == "gt_named" || name == "gt_generated" || name == "gt_context" || name == "gt_run_generated" || name == "execute" || name == "Row" || name == "Outcome" || name == "RowKind" || name == "SnapshotCandidate";
}
fn removed_form(name: u8[:]) -> const u8[:] {
    if name == "named" { return "use t.it instead of t.named"; }
    if name == "generated" { return "use t.each(n, true) instead of t.generated"; }
    if name == "context" { return "t.context was removed; pass values to t.it or use t.each"; }
    if name == "describe" { return "groups are paths; t.describe was removed"; }
    if name == "cases" { return "use t.each instead of t.cases"; }
    return "";
}
// Goose has no private struct fields. Reject direct suite access to runner state
// and internals so strict counting cannot be rewritten accidentally. Also reject
// removed fluent forms with the exact replacement.
fn guard_suite(src: u8[:], path: u8[:]) {
    var pos = 0;
    var prev_dot = false;
    var prev_t = false;
    var prev_test = false;
    while pos < src.len {
        let word = token(src, pos);
        if word.len == 0 { break; }
        if prev_dot && (prev_t || prev_test) {
            let replacement = removed_form(word);
            if replacement.len > 0 { abort(str(path, ":", line_at(src, pos), ": ", replacement)); }
            if forbidden_member(word) { abort(str(path, ":", line_at(src, pos), ": suite may not access runner internals: ", word)); }
        }
        if forbidden_internal(word) || word == "Key" {
            if word == "Key" { abort(str(path, ":", line_at(src, pos), ": explicit row keys were removed; use t.it(\"name\")")); }
            abort(str(path, ":", line_at(src, pos), ": suite may not access runner internals: ", word));
        }
        if word == "." {
            prev_dot = true;
        } else {
            prev_dot = false;
            prev_t = word == "t";
            prev_test = word == "test";
        }
    }
}
fn strip_test_prefix(name: u8[:]) -> const u8[:] {
    if starts_with(name, "test_") { return name[5..]; }
    if starts_with(name, "_test_") { return name[6..]; }
    return name;
}
fn check_plain_goose(contents: u8[:], path: u8[:]) {
    var depth = 0; var cursor = 0;
    while cursor < contents.len {
        let fn_pos = cursor;
        let word = token(contents, cursor);
        if word == "{" { depth++; continue; }
        if word == "}" { depth--; if depth < 0 { abort(str(path, ": parse error: unbalanced braces")); } continue; }
        if depth == 0 && word == "extern" {
            skip_extern(contents, cursor);
            continue;
        }
        if depth != 0 || word != "fn" { continue; }
        let f = token(contents, cursor);
        if starts_with(f, "test_") {
            let replacement = strip_test_prefix(f);
            abort(str(path, ":", line_at(contents, fn_pos), ": test functions belong in *.test.goose files; use fn ", replacement, "(t: Test&) in ", replacement, ".test.goose instead of fn ", f, " in a .goose file"));
        }
        if near_miss(f) && takes_test_ref(contents, cursor) {
            abort(str(path, ":", line_at(contents, fn_pos), ": ", f, " looks like a test; move it to a *.test.goose file without a test_ prefix"));
        }
    }
    if depth != 0 { abort(str(path, ": parse error: unbalanced braces")); }
}
fn imports_testing(src: u8[:]) -> bool {
    var pos = 0; var depth = 0;
    while pos < src.len {
        let word = token(src, pos);
        if word.len == 0 { break; }
        if word == "{" { depth++; continue; }
        if word == "}" { depth--; continue; }
        if depth == 0 && word == "import" {
            let package = token(src, pos);
            if package == "testing" || package == "process" { return true; }
        }
    }
    return false;
}
fn valid_namespace(ns: u8[:], path: u8[:]) {
    let last = base_name(ns);
    if last.len == 0 { abort(str(path, ": invalid test file name")); }
    if find(last, ".") >= 0 { abort(str(path, ": test file name stem may not contain a dot; use a Goose identifier")); }
    if reserved_module(ns) || reserved_module(last) {
        abort(str("suite module name conflicts with framework package: ", last));
    }
}
fn index_file(path: u8[:], with_lines: bool, suite_namespace: u8[:], explicit_namespace: bool) {
    scan_path.clear(); scan_path.append(path);
    var contents: u8[>..] = [];
    if !read_file(path, contents) { abort(path); }
    let clean = clean_path(path);
    let is_test = ends_with(clean, ".test.goose");
    if is_test || imports_testing(contents) { guard_suite(contents, path); }
    if !is_test {
        check_plain_goose(contents, clean);
        return;
    }
    let ns = if explicit_namespace { suite_namespace } else { clean[..clean.len - 11] };
    valid_namespace(ns, clean);
    var found = dictionary<const u8[:], bool> {};
    var tests = 0;
    var depth = 0; var cursor = 0;
    while cursor < contents.len {
        let word_start = cursor;
        let word = token(contents, cursor);
        if word == "{" { depth++; }
        else if word == "}" { depth--; if depth < 0 { abort(str(clean, ": parse error: unbalanced braces")); } }
        else if depth == 0 && word == "namespace" {
            abort(str(clean, ": namespace declarations are not supported in test files"));
        } else if depth == 0 && word == "import" {
            let pkg = token(contents, cursor);
            var after = cursor;
            if (pkg == "std" || pkg == "os" || pkg == "json" || pkg == "goose_test_runner") && token(contents, after) == "from" {
                abort(str("import package name conflicts with framework package: ", pkg));
            }
        } else if depth == 0 && word == "extern" {
            skip_extern(contents, cursor);
        } else if depth == 0 && word == "fn" {
            let fn_pos = cursor;
            let f = token(contents, cursor);
            var probe = cursor;
            if token(contents, probe) == ":" && token(contents, probe) == ":" {
                abort(str(clean, ":", line_at(contents, fn_pos), ": namespaced test functions are not supported: ", f, "::", token(contents, probe)));
            }
            if starts_with(f, "test_") || starts_with(f, "_test_") {
                let replacement = strip_test_prefix(f);
                abort(str(clean, ":", line_at(contents, fn_pos), ": use fn ", replacement, "(t: Test&) instead of fn ", f, "(t: Test&)"));
            }
            if !signature(contents, cursor, clean, f) {
                abort(str(clean, ":", line_at(contents, fn_pos), ": helper ", f, " is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn ", f, "(t: Test&)"));
            }
            if found.get(f) { abort(str("duplicate test: ", f)); }
            found.insert(f, true);
            tests++;
            if with_lines { print(path, " ", ns, "::", f, " ", line_at(contents, fn_pos)); }
            else { print(path, " ", ns, "::", f); }
        }
    }
    if depth != 0 { abort(str(clean, ": parse error: unbalanced braces")); }
    if tests == 0 { abort(str(clean, ": no tests in .test.goose file")); }
}
fn main() {
    let a = args();
    if a.len > 2 && (a[1] == "--index" || a[1] == "--index-lines") {
        let with_lines = a[1] == "--index-lines";
        for path in a[2..] { index_file(path, with_lines, "", false); }
        return;
    }
    if a.len != 6 { abort("expected source, namespace, relative package directory, backend, output"); }
    scan_path.clear(); scan_path.append(a[1]);
    let clean = clean_path(a[1]);
    if !ends_with(clean, ".test.goose") {
        abort(str(clean, ": test files must end in .test.goose; use ", strip_goose(clean), ".test.goose instead"));
    }
    valid_namespace(a[2], clean);
    var text: u8[>..] = [];
    if !read_file(a[1], text) { abort(a[1]); }
    guard_suite(text, a[1]);
    let src = text[..];
    // A module is needed only if a suite or helper references one of its methods.
    let api = embed_file("runner/api.inc");
    var methods = dictionary<const u8[:], bool> {};
    for group in split(api, '\n') {
        let _, names, ok = split_once(group, ' ');
        if ok { for method in split(names, ' ') { methods.insert(method, true); } }
    }
    var used = dictionary<const u8[:], bool> {};
    var external = false;
    var packages: (const u8[:])[>..] = [];
    var paths:    (const u8[:])[>..] = [];
    var local_testing = false; var short_process = false; var generate_used = false; var need_dispatch = false;
    var found = dictionary<const u8[:], bool> {};
    let serial_runner = embed_file("runner/reports.inc");
    let parallel_runner_text = embed_file("runner/common.inc");
    let snapshots_runner = embed_file("runner/snapshots.inc");
    let mode_runner = if a[4] == "parallel" { embed_file("runner/parallel.inc") } else { embed_file("runner/serial.inc") };
    var runner_fns = dictionary<const u8[:], bool> {};
    for rtext in [serial_runner, parallel_runner_text, snapshots_runner, mode_runner] {
        var rp = 0;
        while rp < rtext.len {
            let w = token(rtext, rp);
            if w.len == 0 { break; }
            if w == "fn" {
                let fn_name = token(rtext, rp);
                if fn_name.len > 0 { runner_fns.insert(fn_name, true); }
            }
        }
    }
    var names = str("fn name(id:i64)->const u8[:] {\n");
    var calls = str("fn gt_dispatch_suite(id:i64,t:Test&) {\n");
    var direct_calls = str("fn invoke(id:i64,t:Test&) {\n");
    var i = 0; var depth = 0; var n = 0; var line = 1; var offset = 0;
    while i < src.len {
        let word = token(src, i);
        if word == "{" { depth++; continue; }
        if word == "}" { depth--; continue; }
        if depth != 0 { if methods.get(word) { used.insert(word, true); } if word == "each" && each_has_second_arg(src, i) { generate_used = true; } continue; }
        if word == "namespace" {
            abort(str(a[1], ": namespace declarations are not supported in test files"));
        }
        if word == "import" {
            let pkg = token(src, i);
            if pkg != "testing" && pkg != "process" && pkg != "std" && pkg != "os" && pkg != "json" && pkg != "dictionary" && pkg != "math" { external = true; }
            if token(src, i) == "from" {
                if pkg == "std" || pkg == "os" || pkg == "json" || pkg == "goose_test_runner" {
                    abort(str("import package name conflicts with framework package: ", pkg));
                }
                let path = token(src, i);
                if path.len < 3 || path[0] != '"' || path[1] != '.' { abort("only relative local package imports supported"); }
                let target = path[1..path.len - 1];
                if pkg == "testing" { local_testing = true; }
                packages.push(pkg);
                paths.push(target);
            } else if pkg == "process" {
                short_process = true;
            }
        } else if depth == 0 && word == "extern" {
            skip_extern(src, i);
        } else if word == "fn" {
            let f_pos = i;
            let f = token(src, i);
            var probe = i;
            if token(src, probe) == ":" && token(src, probe) == ":" {
                abort(str(a[1], ":", line_at(src, f_pos), ": namespaced test functions are not supported: ", f, "::", token(src, probe)));
            }
            if starts_with(f, "test_") || starts_with(f, "_test_") {
                let replacement = strip_test_prefix(f);
                abort(str(a[1], ":", line_at(src, f_pos), ": use fn ", replacement, "(t: Test&) instead of fn ", f, "(t: Test&)"));
            }
            if !signature(src, i, a[1], f) {
                abort(str(a[1], ":", line_at(src, f_pos), ": helper ", f, " is not allowed in a .test.goose file; move it to a .goose module and import it; every top-level fn must be fn ", f, "(t: Test&)"));
            }
            if found.get(f) { abort(str("duplicate test: ", f)); }
            found.insert(f, true);
            for c in src[offset..i] { if c == '\n' { line++; } } offset = i;
            format(names, "if id==", n, " {return \"", a[2], "::", f, " (", a[1], ":", line, ")\";}\n");
            format(calls, "if id==", n, " {", f, "(t);return;}\n");
            format(direct_calls, "if id==", n, " {", f, "(t);return;}\n");
            if runner_fns.get(f) { need_dispatch = true; }
            n++;
        }
    }
    if depth != 0 { abort(str(a[1], ": parse error: unbalanced braces")); }
    if n == 0 { abort(str(a[1], ": no tests in .test.goose file")); }
    let suite_parent = parent(a[1]);
    let wrap_base: u8[>..] = if suite_parent == "." { str("./wrap") } else { str("./wrap/", suite_parent) };
    var imports = str("import std;\nimport os;\n");
    format(imports, "import goose_test_suite from \"", wrap_base, "\";\n");
    if need_dispatch { imports.append("import goose_test_dispatch from \"./goose_test_dispatch\";\n"); }
    for j in packages.len { format(imports, "import ", packages[j], " from \"", wrap_base, "/", paths[j], "\";\n"); }
    if !local_testing { imports.append("import testing from \"./framework/testing\";\n"); }
    // Imported helpers can call any assertion outside this file's token stream.
    for group in split(api, '\n') {
        let topic, members, ok = split_once(group, ' ');
        if !ok || topic == "core" || topic == "process" { continue; }
        for member in split(members, ' ') {
            if external || used.get(member) || (topic == "generate" && generate_used) { format(imports, "import testing.", topic, ";\n"); break; }
        }
    }
    if short_process { imports.append("import process from \"./framework/process\";\n"); }
    var invoke_src: u8[>..] = [];
    if need_dispatch {
        let dispatch_dir = str(parent(a[5]), "/goose_test_dispatch");
        if !make_dir(dispatch_dir) { abort(dispatch_dir); }
        var dispatch_src = str("import goose_test_suite from \"../", wrap_base[2..], "\";\n");
        dispatch_src.append(calls); dispatch_src.append("abort(\"invalid test ID\");}\n");
        if !write_file(str(dispatch_dir, "/goose_test_dispatch.goose"), dispatch_src) { abort(dispatch_dir); }
        invoke_src.append("fn invoke(id:i64,t:Test&) {gt_dispatch_suite(id,t);}\n");
    } else {
        invoke_src.append(direct_calls); invoke_src.append("abort(\"invalid test ID\");}\n");
    }
    var output = str(imports, "import json;\nnamespace goose_test_runner;\nlet total_tests=", n, ";\n", names, "abort(\"invalid test ID\"); return \"\";}\n");
    output.append(invoke_src);
    output.append(serial_runner); output.append(parallel_runner_text); output.append(snapshots_runner); output.append(mode_runner);
    if !write_file(a[5], output) { abort(a[5]); }
}
fn strip_goose(path: u8[:]) -> const u8[:] {
    if ends_with(path, ".goose") { return path[..path.len - 6]; }
    return path;
}
