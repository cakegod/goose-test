fn contains(t, text: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if find(text, part) < 0 { gt_fail_raw(t, str("expected to contain ", show(part), " in ", show(text), note(reason)), file, line, "contains", show(text), show(part)); }
}
fn excludes(t, text: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if find(text, part) >= 0 { gt_fail_raw(t, str("expected not to contain ", show(part), " in ", show(text), note(reason)), file, line, "excludes", show(text), show(part)); }
}
fn starts_with(t, value: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !starts_with(value, part) { gt_fail_raw(t, str("expected prefix ", show(part), ", got ", show(value), note(reason)), file, line, "starts_with", show(value), show(part)); }
}
fn ends_with(t, value: u8[:], part: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t);
    if !ends_with(value, part) { gt_fail_raw(t, str("expected suffix ", show(part), ", got ", show(value), note(reason)), file, line, "ends_with", show(value), show(part)); }
}
fn bytes_equal(t, actual: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) { gt_record(t); gt_compare_bytes(t, actual, expected, "bytes", file, line, reason, "bytes_equal"); }
// Object order is irrelevant, arrays are ordered, and numbers compare by exact
// JSON token: 1, 1.0 and 1e0 differ. Use numeric assertions for tolerance.
struct JsonDiff { path: u8[] = [], issue: u8[] = [], actual: u8[] = [], expected: u8[] = [] }
fn gt_json_value(n: json::Node?) -> u8[>..] {
    if !n { return "<missing>"; }
    match n.val {
        Str x => {
            if x.s[0] == 'n' { return show(x.s[1..]); }
            var quoted: u8[>..] = [];
            json::format_string(quoted, show(x.s[1..]));
            return quoted;
        },
        Obj x => { return str("object(", x.count, ")"); },
        Arr x => { return str("array(", x.count, ")"); },
        Bool x => { return str(x.v); },
        _ => { return "null"; },
    }
}
// Each failed frame records a child ordinal. Traverse only that branch
// to format the path, without allocating path strings on successful checks.
recursive fn gt_same_json(a: json::Node?, b: json::Node?, depth: i64, steps: i64[:]) -> bool {
    if depth >= steps.len || !a || !b { return false; }
    match a.val {
        Obj x => {
            match b.val { Obj => {}, _ => { return false; }, }
            var child = a.first; var index = 0;
            while child {
                let first = json::member(a, child.key);
                let other = json::member(b, child.key);
                if !first || first.next != child.next || !gt_same_json(child, other, depth + 1, steps) {
                    steps[depth] = index; return false;
                }
                index++; child .= child.next;
            }
            match b.val { Obj y => { if x.count == y.count { return true; } }, _ => {}, }
            var other = b.first; index = 0;
            while other {
                let first = json::member(b, other.key);
                if !first || first.next != other.next || !json::member(a, other.key) { steps[depth] = -2 - index; return false; }
                index++; other .= other.next;
            }
            return false;
        },
        Arr => {
            match b.val { Arr => {}, _ => { return false; }, }
            var left = a.first; var right = b.first; var i = 0;
            while left || right {
                if !gt_same_json(left, right, depth + 1, steps) { steps[depth] = i; return false; }
                if left { left .= left.next; }
                if right { right .= right.next; }
                i++;
            }
            return true;
        },
        Str x => { match b.val { Str y => { return x.s == y.s; }, _ => { return false; }, } },
        _ => { return a.val == b.val; },
    }
}
fn gt_child(n: json::Node?, index: i64) -> json::Node? {
    if !n { return null; }
    var child = n.first;
    for _ in index { if child { child .= child.next; } }
    return child;
}
fn gt_json_diff(actual: json::Node&, expected: json::Node&, steps: i64[:]) -> JsonDiff {
    var a: json::Node? = actual; var b: json::Node? = expected;
    var path = str("$");
    for step, depth in steps {
        if step == -1 || !a || !b { break; }
        match a.val {
            Arr => { format(path, "[", step, "]"); a .= gt_child(a, step); b .= gt_child(b, step); },
            Obj => {
                var parent: json::Node? = a; if step < 0 { parent .= b; }
                let node = gt_child(parent, if step >= 0 { step } else { -2 - step });
                if !node { break; }
                path.push('[');
                if node.key.len > 161 { json::format_string(path, show(node.key[1..])); }
                else { json::format_string(path, node.key[1..]); }
                path.push(']');
                let first = json::member(parent, node.key);
                if !first || first.next != node.next {
                    return JsonDiff { path: copy(path), issue: str("duplicate JSON key in ", if step >= 0 { "actual" } else { "expected" }) };
                }
                a .= json::member(a, node.key); b .= json::member(b, node.key);
            },
            _ => { break; },
        }
        if depth == steps.len - 1 { return JsonDiff { path: copy(path), issue: "JSON depth exceeds 256" }; }
    }
    if a && b {
        match a.val {
            Str x => {
                match b.val {
                    Str y => {
                        if (x.s.len > 157 || y.s.len > 157) && x.s[0] == y.s[0] {
                            let detail, i = byte_difference(x.s[1..], y.s[1..], "token", "");
                            return JsonDiff { path: copy(path), issue: str("JSON differs: ", detail), actual: hex_window(x.s[1..], i), expected: hex_window(y.s[1..], i) };
                        }
                    },
                    _ => {},
                }
            },
            _ => {},
        }
    }
    return JsonDiff { path: copy(path), actual: gt_json_value(a), expected: gt_json_value(b) };
}
// Tag strings and numeric tokens before parsing so distinct number spellings
// cannot collapse to one floating-point value. Number syntax is validated here
// because the parser later sees quoted tokens. Returns an error message instead
// of tokens when a number is malformed.
fn tokenize_json(text: u8[:]) -> bool, u8[>..] {
    var out: u8[>..] = [];
    var i = 0;
    while i < text.len {
        let c = text[i];
        if c == '"' {
            out.append("\"s"); i++;
            while i < text.len {
                let ch = text[i]; i++; out.push(ch);
                if ch == '"' { break; }
                if ch == '\\' && i < text.len { out.push(text[i]); i++; }
            }
        } else if c == '-' || (c >= '0' && c <= '9') {
            let start = i;
            if c == '-' { i++; }
            if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
            if text[i] == '0' {
                i++;
                if i < text.len && text[i] >= '0' && text[i] <= '9' { return false, str("json: invalid number at byte ", start); }
            } else {
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len && text[i] == '.' {
                i++;
                if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len && (text[i] == 'e' || text[i] == 'E') {
                i++;
                if i < text.len && (text[i] == '+' || text[i] == '-') { i++; }
                if i >= text.len || text[i] < '0' || text[i] > '9' { return false, str("json: invalid number at byte ", start); }
                while i < text.len && text[i] >= '0' && text[i] <= '9' { i++; }
            }
            if i < text.len {
                let next = text[i];
                if !(next == ' ' || next == '\n' || next == '\r' || next == '\t' || next == ',' || next == ']' || next == '}') {
                    return false, str("json: invalid number at byte ", start);
                }
            }
            var look = i;
            while look < text.len && (text[look] == ' ' || text[look] == '\n' || text[look] == '\r' || text[look] == '\t') { look++; }
            if look < text.len && text[look] == ':' { return false, str("json: invalid number at byte ", start); }
            out.append("\"n"); out.append(text[start..i]); out.push('"');
        } else { out.push(c); i++; }
    }
    return true, out;
}
fn json_equal(t, actual: u8[:], expected: u8[:], reason: u8[:] = "", file: u8[:] = src_file(), line: i64 = src_line()) {
    gt_record(t);
    let left_ok, left_tokens = tokenize_json(actual);
    if !left_ok { gt_fail_raw(t, str("invalid JSON in actual: ", left_tokens, note(reason)), file, line, "json_equal"); return; }
    let right_ok, right_tokens = tokenize_json(expected);
    if !right_ok { gt_fail_raw(t, str("invalid JSON in expected: ", right_tokens, note(reason)), file, line, "json_equal"); return; }
    var ad: json::Node[>..] = []; var ab: u8[>..] = [];
    var bd: json::Node[>..] = []; var bb: u8[>..] = [];
    let l, le = json::parse(left_tokens, ad, ab); let r, re = json::parse(right_tokens, bd, bb);
    if !l { gt_fail_raw(t, str("invalid JSON in actual: ", le, note(reason)), file, line, "json_equal"); return; }
    if !r { gt_fail_raw(t, str("invalid JSON in expected: ", re, note(reason)), file, line, "json_equal"); return; }
    var steps = [-1; 257];
    if !gt_same_json(l, r, 0, steps) {
        let diff = gt_json_diff(l, r, steps);
        let path = diff.path[..];
        let message = if diff.issue.len > 0 { str(diff.issue, " at ", path) } else { str("JSON differs at ", path, ": expected ", diff.expected, ", got ", diff.actual) };
        gt_fail_raw(t, str(message, note(reason)), file, line, "json_equal", diff.actual, diff.expected, path);
    }
}
