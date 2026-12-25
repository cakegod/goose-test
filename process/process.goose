import std;
import os;
import testing from "../testing";
import testing.fixtures;
extern fn gt_spawn(argv: const u8[:], directory: const u8[:], input: const u8[:], environment: const u8[:], output: u8[:], errors: u8[:], sizes: i64[:], timeout: i64, clear_env: i32) -> i32;
extern fn gt_error_text(out: u8[:]) -> i32;

fn gt_packed_strings(t, strings: const (const u8[:])[:], label: u8[:], file: u8[:], line: i64) -> u8[>..] {
    var result: u8[>..] = [];
    for value in strings {
        if find(value, "\0") >= 0 { t.gt_fail_raw(str("NUL in ", label), file, line); }
        result.append(value); result.push(0);
    }
    return result;
}
fn quote_arg(value: u8[:]) -> u8[>..] {
    var out: u8[>..] = [];
    if value.len == 0 { return str("''"); }
    var simple = true;
    for c in value {
        if !((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '_' || c == '-' || c == '.' || c == '/' || c == ':') { simple = false; break; }
    }
    if simple { return str(value); }
    let hex = "0123456789abcdef";
    out.push('\'');
    for c in value {
        if c == '\'' { out.append("'\\''"); }
        else if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 || c == 127 { out.append("\\x"); out.push(hex[c >> 4]); out.push(hex[c & 15]); }
        else { out.push(c); }
    }
    out.push('\'');
    return out;
}
fn argv_display(argv: const (const u8[:])[:]) -> u8[>..] {
    let limit = 1024;
    var out: u8[>..] = [];
    for value, i in argv {
        var piece: u8[>..] = [];
        if i > 0 { piece.push(' '); }
        piece.append(quote_arg(value));
        if out.len + piece.len > limit {
            if out.len == 0 {
                let keep = if limit < piece.len { limit } else { piece.len };
                out.append(piece[..keep]);
            }
            format(out, " ... (", argv.len - i, " arguments truncated)");
            break;
        }
        out.append(piece);
    }
    return out;
}
fn env_display(environment: const (const u8[:])[:], clear: bool) -> u8[>..] {
    var out: u8[>..] = [];
    if clear { out.append("replace"); } else { out.append("inherit+overlay"); }
    if environment.len == 0 { out.append(" []"); return out; }
    out.append(" [");
    for value, i in environment {
        if i > 0 { out.append(", "); }
        let key, _, valid = split_once(value, '=');
        if valid { out.append(quote_arg(key)); }
        else if valid_env_name(value) { out.append(quote_arg(value)); }
        else { out.append("<invalid>"); }
    }
    out.push(']');
    return out;
}
fn preview_escape(out: u8[>..]&, data: u8[:]) {
    let hex = "0123456789abcdef";
    for c in data {
        if c == '\n' { out.append("\\n"); }
        else if c == '\r' { out.append("\\r"); }
        else if c == '\t' { out.append("\\t"); }
        else if c < 32 || c == 127 { out.append("\\x"); out.push(hex[c >> 4]); out.push(hex[c & 15]); }
        else { out.push(c); }
    }
}
fn stream_preview(data: u8[:], name: u8[:]) -> u8[>..] {
    let limit = 1024;
    var out: u8[>..] = [];
    format(out, name, " (", data.len, " bytes): ");
    if data.len <= limit + 512 { preview_escape(out, data); return out; }
    preview_escape(out, data[..limit]);
    format(out, "\n... [", data.len - limit - 512, " bytes omitted] ...\n");
    preview_escape(out, data[data.len - 512..]);
    return out;
}
fn cwd_display(cwd: u8[:]) -> u8[>..] {
    if cwd.len > 0 { return str(cwd); }
    var pwd: u8[>..] = [];
    if env("PWD", pwd) && pwd.len > 0 { return str(pwd, " (inherited)"); }
    return str("(inherited)");
}
fn gt_failure_context(t, argv: const (const u8[:])[:], opts: ProcessOptions, out: u8[:], err: u8[:]) -> u8[>..] {
    var text: u8[>..] = [];
    let root = gt_root(t);
    format(text, "\n  argv: ", argv_display(argv), "\n  cwd: ", cwd_display(if root.len > 0 { root } else { opts.cwd }), "\n  env: ", env_display(opts.environment, opts.clear_environment));
    format(text, "\n  ", stream_preview(out, "stdout"));
    format(text, "\n  ", stream_preview(err, "stderr"));
    var scratch: u8[>..] = [];
    if env("GOOSE_TEST_KEEP", scratch) && scratch == "1" {
        var kept: u8[>..] = [];
        if env("GOOSE_TEST_SCRATCH", kept) { format(text, "\n  preserved scratch: ", kept); }
    }
    return text;
}
fn valid_env_name(name: u8[:]) -> bool {
    if name.len == 0 { return false; }
    for c, i in name {
        let alpha = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_';
        let digit = i > 0 && c >= '0' && c <= '9';
        if !alpha && !digit { return false; }
    }
    return true;
}
fn gt_env_strings(t, environment: const (const u8[:])[:], file: u8[:], line: i64) -> u8[>..] {
    var result: u8[>..] = [];
    for entry in environment {
        let eq = find(entry, "=");
        let name = if eq >= 0 { entry[..eq] } else { entry[..] };
        if find(entry, "\0") >= 0 || !valid_env_name(name) {
            t.gt_fail_raw(str("invalid environment entry: ", show(entry)), file, line);
        }
        result.append(entry); result.push(0);
    }
    return result;
}
fn gt_invoke_process(t, argv: const (const u8[:])[:], input: u8[:], cwd: u8[:], timeout_ms: i64, limit: i64, environment: const (const u8[:])[:], clear: bool, file: u8[:] = src_file(), line: i64 = src_line()) -> i64, u8[>..], u8[>..] {
    if argv.len == 0 || argv[0].len == 0 || timeout_ms < 1 || timeout_ms > 86400000 || limit < 1 || limit > 16777216 || find(cwd, "\0") >= 0 { t.gt_fail_raw("invalid command arguments", file, line); }
    let packed_argv = gt_packed_strings(t, argv, "argument", file, line);
    let packed_env = gt_env_strings(t, environment, file, line);
    var out: u8[>..] = []; var err: u8[>..] = [];
    out.resize(limit, 0); err.resize(limit, 0);
    var sizes = [0, 0];
    let status = gt_spawn(packed_argv, str(cwd, "\0"), input, packed_env, out, err, sizes, timeout_ms, if clear { 1 } else { 0 });
    if status == -4 { exit(124); }
    if status == -1 {
        var why: u8[>..] = []; why.resize(256, 0);
        let n = gt_error_text(why);
        let detail = if n > 0 { str(": ", why[..n]) } else { str("") };
        t.gt_fail_raw(str("cannot start or capture ", argv[0], detail, "\n  argv: ", argv_display(argv), "\n  cwd: ", cwd_display(cwd), "\n  env: ", env_display(environment, clear), "\n  stdout (0 bytes): \n  stderr (0 bytes): "), file, line);
    }
    return status as i64, str(out[..sizes[0]]), str(err[..sizes[1]]);
}
// Named arguments for integration tests. Environment entries overlay the
// ambient environment by default; clear_environment selects replace mode.
// Ambient GOOSE_TEST_*/GT_* runner keys are stripped. A bare NAME unsets a
// key, duplicates keep the last entry, and limit is capped at 16 MiB/stream.
struct ProcessOptions {
    input:             const u8[:]            = "",
    cwd:               const u8[:]            = "",
    timeout_ms:        i64                    = 10000,
    limit:             i64                    = 65536,
    environment:       const (const u8[:])[:] = [],
    clear_environment: bool                   = false,
}
fn gt_capture(owner, argv: const (const u8[:])[:], opts: ProcessOptions = ProcessOptions {}, file: u8[:] = src_file(), line: i64 = src_line()) -> i64, u8[>..], u8[>..] {
    let t .= gt_test(owner);
    let root = gt_root(owner);
    if root.len > 0 && opts.cwd.len > 0 { t.gt_fail_raw("sandbox already sets cwd", file, line); }
    let cwd = if root.len == 0 { opts.cwd } else { root };
    return t.gt_invoke_process(argv, opts.input, cwd, opts.timeout_ms, opts.limit, opts.environment, opts.clear_environment, file, line);
}
fn gt_checked_process(owner, argv: const (const u8[:])[:], opts: ProcessOptions, expected: i64, reason: u8[:], file: u8[:], line: i64, check: u8[:] = "setup") -> u8[>..], u8[>..] {
    let t .= gt_test(owner);
    if expected < 0 || expected > 255 { t.gt_fail_raw("expected exit code in 0..255", file, line); }
    let status, out, err = owner.gt_capture(argv, opts, file, line);
    if status >= 0 && status == expected { return out, err; }
    let context = gt_failure_context(owner, argv, opts, out, err);
    let suffix = if reason.len > 0 { str(" [", reason, "]") } else { str("") };
    if status < -128 { t.gt_fail_raw(str("terminated by signal ", -128 - status, suffix, context), file, line); }
    if status == -2 { t.gt_fail_raw(str("timed out after ", opts.timeout_ms, " ms", suffix, context), file, line); }
    if status == -3 { t.gt_fail_raw(str("output exceeded ", opts.limit, " bytes per stream", suffix, context), file, line); }
    if status != expected { t.gt_fail_raw(str("expected exit ", expected, ", got ", status, suffix, context), file, line, check, str(status), str(expected)); }
    return out, err;
}
enum Exit { Code { value: i64 }, Reject { hint: const u8[:], code: i64 = 1 }, Raw }
fn command(owner, argv: const (const u8[:])[:], opts: ProcessOptions = ProcessOptions {}, exit: Exit = Exit.Code { 0 }, reason: u8[:] = "", site: Site = Site { src_file(), src_line() }) -> i64, u8[>..], u8[>..] {
    let t .= gt_test(owner);
    match exit {
        Raw => { return owner.gt_capture(argv, opts, site.file, site.line); },
        Code code => {
            gt_record(t);
            let out, err = owner.gt_checked_process(argv, opts, code.value, reason, site.file, site.line, "command");
            return code.value, out, err;
        },
        Reject rejection => {
            gt_record(t);
            if rejection.code < 1 || rejection.code > 255 || rejection.hint.len == 0 { t.gt_fail_raw("expected nonzero status and diagnostic", site.file, site.line); }
            let out, err = owner.gt_checked_process(argv, opts, rejection.code, reason, site.file, site.line, "command");
            if out.len > 0 { t.gt_fail_raw(str("expected empty value, got ", show(out[..]), note(reason)), site.file, site.line, "command", show(out[..]), "empty"); }
            if find(err, rejection.hint) < 0 { t.gt_fail_raw(str("expected to contain ", show(rejection.hint), " in ", show(err[..]), note(reason)), site.file, site.line, "command", show(err[..]), show(rejection.hint)); }
            return rejection.code, out, err;
        },
    }
}
// Scope a directory to one block without holding an owning reference in Test.
fn in_sandbox<Body>(t, site: Site = Site { src_file(), src_line() }) {
    let root = t.temp_dir("", Scratch.Fresh, site);
    var dir = Sandbox { t, root };
    t.callbacks++;
    let message = execute(t, false) { Body(dir); };
    t.callbacks--;
    if message.len > 0 || t.row_done { return message from execute; }
}
fn preserve<Body>(t, path: u8[:], site: Site = Site { src_file(), src_line() }) {
    var before: u8[>..] = [];
    if !read_file(path, before) { t.check(false, str("cannot read file: ", path), site); }
    // Catch a non-local done_row in a nested execute boundary so the file
    // comparison still runs, then propagate the early exit to the caller.
    t.callbacks++;
    let message = execute(t, false) { Body(); };
    t.callbacks--;
    if message.len > 0 { return message from execute; }
    gt_file_bytes(t, path, before, "", site.file, site.line, "preserve");
    if t.row_done { return "" from execute; }
}
enum Link { Hard, Symbolic }
fn link(owner, source: u8[:], dest: u8[:], kind: Link, site: Site = Site { src_file(), src_line() }) -> u8[>..] {
    let root = gt_root(owner);
    if root.len > 0 {
        let paths: (const u8[:])[2] = [source, dest];
        for path in paths {
            if path.len == 0 || path == "." || path == ".." || find(path, "/") >= 0 { gt_test(owner).gt_fail_raw("links require sibling names", site.file, site.line); }
        }
    }
    let _, _ = owner.gt_checked_process(["/bin/ln", if kind == Link.Symbolic { "-sT" } else { "-T" }, "--", source, dest], ProcessOptions {}, 0, "", site.file, site.line);
    if root.len > 0 { return str(root, "/", dest); }
    return str(dest);
}
