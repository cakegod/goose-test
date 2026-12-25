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
fn parent(path: u8[:]) -> const u8[:] {
    var i = path.len;
    while i > 0 {
        i--;
        if path[i] == '/' { return path[..i]; }
    }
    return ".";
}
fn signature(src: u8[:], start: i64, path: u8[:], name: u8[:]) {
    var pos = start;
    let open = token(src, pos); let arg = token(src, pos);
    if open != "(" || arg.len == 0 || !ident(arg[0]) || token(src, pos) != ":" || token(src, pos) != "Test" || token(src, pos) != "&" || token(src, pos) != ")" || token(src, pos) != "{" {
        abort(str(path, ": expected fn ", name, "(t: Test&) { ... }"));
    }
}
fn reserved_module(name: u8[:]) -> bool {
    return name == "std" || name == "os" || name == "json" || name == "dictionary" || name == "goose_test_runner";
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
    return name == "gt_record" || name == "gt_fail_raw" || name == "gt_run_row" || name == "gt_apply_policy" || name == "gt_compare_bytes" || name == "gt_file_bytes" || name == "gt_unique_label" || name == "execute" || name == "Row" || name == "Outcome" || name == "RowKind" || name == "SnapshotCandidate";
}
// Goose has no private struct fields. Reject direct suite access to runner state
// and internals so strict counting cannot be rewritten accidentally.
fn guard_suite(src: u8[:], path: u8[:]) {
    var pos = 0;
    var prev_dot = false;
    while pos < src.len {
        let word = token(src, pos);
        if word.len == 0 { break; }
        if forbidden_internal(word) || (prev_dot && forbidden_member(word)) {
            abort(str(path, ":", line_at(src, pos), ": suite may not access runner internals: ", word));
        }
        prev_dot = word == ".";
    }
}
fn main() {
    let a = args();
    if a.len > 2 && (a[1] == "--index" || a[1] == "--index-lines") {
        let with_lines = a[1] == "--index-lines";
        for path in a[2..] {
            scan_path.clear(); scan_path.append(path);
            var contents: u8[>..] = [];
            if !read_file(path, contents) { abort(path); }
            guard_suite(contents, path);
            var start = 0;
            for c, i in path { if c == '/' { start = i + 1; } }
            let module = path[start..path.len - 6];
            if reserved_module(module) {
                abort(str("suite module name conflicts with framework package: ", module));
            }
            var found = dictionary<const u8[:], bool> {};
            var tests = 0;
            var depth = 0; var cursor = 0;
            while cursor < contents.len {
                let word_start = cursor;
                let word = token(contents, cursor);
                if word == "{" { depth++; }
                else if word == "}" { depth--; }
                else if depth == 0 && word == "namespace" {
                    abort(str(path, ": namespace declarations are not supported in test suites"));
                } else if depth == 0 && word == "import" {
                    let pkg = token(contents, cursor);
                    var after = cursor;
                    if pkg == module && pkg != "testing" && pkg != "process" && token(contents, after) != "from" {
                        abort(str(path, ": suite module name conflicts with imported package: ", module));
                    }
                } else if depth == 0 && word == "fn" {
                    let fn_pos = cursor;
                    let f = token(contents, cursor);
                    var probe = cursor;
                    if token(contents, probe) == ":" && token(contents, probe) == ":" {
                        let namespaced = token(contents, probe);
                        if starts_with(f, "test_") || starts_with(namespaced, "test_") {
                            abort(str(path, ": namespaced test functions are not supported: ", f, "::", namespaced));
                        }
                    }
                    if starts_with(f, "test_") {
                        if found.get(f) { abort(str("duplicate test: ", f)); }
                        signature(contents, cursor, path, f);
                        found.insert(f, true);
                        tests++;
                        if with_lines { print(path, " ", module, "::", f, " ", line_at(contents, fn_pos)); }
                        else { print(path, " ", module, "::", f); }
                    } else if near_miss(f) && takes_test_ref(contents, cursor) {
                        write_stderr(str("goose-test: warning: ", path, ":", line_at(contents, cursor), ": ", f, " looks like a test but does not start with test_\n"));
                    }
                }
            }
            if depth != 0 { abort(str(path, ": parse error: unbalanced braces")); }
            if tests == 0 { abort(str(path, ": no test_ functions")); }
        }
        return;
    }
    if a.len != 6 { abort("expected source, module, relative package directory, backend, output"); }
    scan_path.clear(); scan_path.append(a[1]);
    if reserved_module(a[2]) {
        abort(str("suite module name conflicts with framework package: ", a[2]));
    }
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
    var local_testing = false; var short_process = false;
    var need_wrap = false;
    var found = dictionary<const u8[:], bool> {};
    var names = str("fn name(id:i64)->const u8[:] {\n");
    var calls = str("fn invoke(id:i64,t:Test&) {\n");
    var i = 0; var depth = 0; var n = 0; var line = 1; var offset = 0;
    while i < src.len {
        let word = token(src, i);
        if word == "{" { depth++; continue; }
        if word == "}" { depth--; continue; }
        if depth != 0 { if methods.get(word) { used.insert(word, true); } continue; }
        if word == "namespace" {
            abort(str(a[1], ": namespace declarations are not supported in test suites"));
        }
        if word == "import" {
            let pkg = token(src, i);
            if pkg == a[2] && pkg != "testing" && pkg != "process" {
                var after = i;
                if token(src, after) != "from" {
                    abort(str(a[1], ": suite module name conflicts with imported package: ", a[2]));
                }
            }
            if pkg != "testing" && pkg != "process" && pkg != "std" && pkg != "os" && pkg != "json" && pkg != "dictionary" { external = true; }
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
                if pkg == a[2] || file_exists(str(parent(a[1]), "/", target, "/", a[2], ".goose")) { need_wrap = true; }
            } else if pkg == "process" {
                short_process = true;
                if pkg == a[2] || file_exists(str(parent(a[1]), "/", pkg, ".goose")) { need_wrap = true; }
            } else if pkg == "testing" {
                if pkg == a[2] || file_exists(str(parent(a[1]), "/", pkg, ".goose")) { need_wrap = true; }
            }
        } else if word == "fn" {
            let f_pos = i;
            let f = token(src, i);
            var probe = i;
            if token(src, probe) == ":" && token(src, probe) == ":" {
                let namespaced = token(src, probe);
                if starts_with(f, "test_") || starts_with(namespaced, "test_") {
                    abort(str(a[1], ": namespaced test functions are not supported: ", f, "::", namespaced));
                }
            }
            if !starts_with(f, "test_") {
                // Preflight: a non-generic helper taking Test& cannot call a
                // boundary assertion; report the fix before the compiler's
                // internal "return from execute" error obscures it.
                var is_generic = false;
                var receiver: const u8[:] = src[..0];
                var in_params = 0;
                var previous: const u8[:] = src[..0];
                while i < src.len {
                    let tok = token(src, i);
                    if tok == "" || tok == "{" || tok == ";" { break; }
                    if tok == "(" { in_params++; }
                    else if tok == ")" && in_params > 0 { in_params--; }
                    else if tok == "<" && in_params == 0 { is_generic = true; }
                    else if tok == ":" && in_params == 1 {
                        var next = i;
                        if token(src, next) == "Test" && token(src, next) == "&" { receiver = previous; }
                    }
                    previous = tok;
                }
                var body_depth = if i > 0 && src[i - 1] == '{' { 1 } else { 0 };
                var boundary: u8[>..] = [];
                while i < src.len && body_depth > 0 {
                    let tok = token(src, i);
                    if methods.get(tok) { used.insert(tok, true); }
                    if tok == "{" { body_depth++; }
                    else if tok == "}" { body_depth--; }
                    else if tok == "." && receiver.len > 0 && previous == receiver && !is_generic {
                        var next = i;
                        let member = token(src, next);
                        if token(src, next) == "(" && methods.get(member) {
                            boundary.clear(); boundary.append(member);
                        }
                    }
                    previous = tok;
                }
                if boundary.len > 0 {
                    var line_no = 1;
                    for c in src[..f_pos] { if c == '\n' { line_no++; } }
                    abort(str("helper ", f, " at ", a[1], ":", line_no, " takes Test& and calls ", receiver, ".", boundary, "; make it generic in ", receiver, ": fn ", f, "<T>(", receiver, ": T&, ...)"));
                }
                continue;
            }
            if found.get(f) { abort(str("duplicate test: ", f)); }
            signature(src, i, a[1], f);
            found.insert(f, true);
            for c in src[offset..i] { if c == '\n' { line++; } } offset = i;
            format(names, "if id==", n, " {return \"", a[2], "::", f, " (", a[1], ":", line, ")\";}\n");
            format(calls, "if id==", n, " {", f, "(t);return;}\n"); n++;
        }
    }
    if n == 0 { abort(str(a[1], ": no test_ functions")); }
    let base: u8[>..] = if need_wrap { str("./wrap/", parent(a[1])) } else { a[3] };
    var imports = str("import std;\nimport os;\n");
    if need_wrap { format(imports, "import goose_test_suite from \"", base, "\";\n"); }
    else { format(imports, "import ", a[2], " from \"", base, "\";\n"); }
    for j in packages.len { format(imports, "import ", packages[j], " from \"", base, "/", paths[j], "\";\n"); }
    if !local_testing { imports.append("import testing from \"./framework/testing\";\n"); }
    // Imported helpers can call any assertion outside this file's token stream.
    for group in split(api, '\n') {
        let topic, members, ok = split_once(group, ' ');
        if !ok || topic == "core" || topic == "process" { continue; }
        for member in split(members, ' ') {
            if external || used.get(member) { format(imports, "import testing.", topic, ";\n"); break; }
        }
    }
    if short_process { imports.append("import process from \"./framework/process\";\n"); }
    var output = str(imports, "import json;\nnamespace goose_test_runner;\nlet total_tests=", n, ";\n", names, "abort(\"invalid test ID\"); return \"\";}\n", calls, "abort(\"invalid test ID\");}\n", embed_file("runner/reports.inc"), embed_file("runner/common.inc"), embed_file("runner/snapshots.inc"));
    if a[4] == "parallel" { output.append(embed_file("runner/parallel.inc")); }
    else { output.append(embed_file("runner/serial.inc")); }
    if !write_file(a[5], output) { abort(a[5]); }
}
