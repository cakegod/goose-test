// Preserve readable UTF-8. Invalid byte sequences, C0 controls and XML
// noncharacters are rendered as ASCII byte escapes, never raw terminal codes.
fn diagnostic(raw:u8[:])->u8[>..] {
    var result:u8[>..]=[];
    var i=0;
    let hex="0123456789abcdef";
    while i<raw.len {
        if result.len>=4096 {format(result,"... (",raw.len-i," bytes omitted)");break;}
        let c=raw[i];
        if c<128 {
            if (c>=32 && c<127) || c==10 || c==9 {result.push(c);i++;continue;}
        } else {
            let width=if c<194 {0} else if c<224 {2} else if c<240 {3} else if c<245 {4} else {0};
            if width>0 && width<=raw.len-i {
                let part=raw[i..i+width];
                var valid=true;
                each_utf8(part) {cp => if (cp==65533 && part!="\xef\xbf\xbd") || cp==65534 || cp==65535 || cp<160 {valid=false;}};
                if valid {result.append(part);i+=width;continue;}
            }
        }
        result.append("\\x");result.push(hex[c>>4]);result.push(hex[c&15]);i++;
    }
    return result;
}
fn xml(out:u8[>..]&, text:u8[:]) {
    for c in text {
        if c=='&' {out.append("&amp;");}
        else if c=='<' {out.append("&lt;");}
        else if c=='>' {out.append("&gt;");}
        else if c=='"' {out.append("&quot;");}
        else if c>=32 || c=='\n' || c=='\t' || c=='\r' {out.push(c);}
    }
}
// Reports always show path > test > it with underscores as spaces. Raw IDs
// keep underscores and :: for filters and failure history.
fn shown_label(raw:u8[:])->u8[>..] {
    var out:u8[>..]=[];
    var i=0;
    while i<raw.len {
        let c=raw[i];
        if c=='_' {out.push(' ');i++;}
        else if c==':' && i+1<raw.len && raw[i+1]==':' {out.append(" > ");i+=2;}
        else if c=='[' {out.append(" > ");i++;}
        else if c==']' {i++;}
        else {out.push(c);i++;}
    }
    return out;
}
fn report(backend:u8[:],suite:u8[:],label:u8[:],raw:u8[:],info:Evidence?,bad:bool,skipped:bool,pending:bool,ns:i64,msg:u8[:],iterations:i64,jsonl:u8[>..]&,junit:u8[>..]&,want_json:bool,want_xml:bool) {
    if want_json {
        jsonl.append("{\"name\":");json::format_string(jsonl,label);
        jsonl.append(",\"backend\":");json::format_string(jsonl,backend);
        jsonl.append(",\"status\":");json::format_string(jsonl,if bad {"fail"} else if skipped {"skip"} else if pending {"pending"} else {"pass"});
        format(jsonl,",\"iterations\":",iterations,",\"ns\":",ns,",\"message\":");
        json::format_string(jsonl,msg);
        if bad {
            jsonl.append(",\"suite\":");json::format_string(jsonl,suite);
            if info {
                jsonl.append(",\"file\":");json::format_string(jsonl,diagnostic(info.file));
                format(jsonl,",\"line\":",info.line,",\"check\":");json::format_string(jsonl,info.check);
                if info.actual.len>0 || info.expected.len>0 {
                    jsonl.append(",\"actual\":");json::format_string(jsonl,diagnostic(info.actual));
                    jsonl.append(",\"expected\":");json::format_string(jsonl,diagnostic(info.expected));
                }
                if info.path.len>0 {jsonl.append(",\"path\":");json::format_string(jsonl,diagnostic(info.path));}
                if info.offset>=0 {format(jsonl,",\"offset\":",info.offset);}
            }
            jsonl.append(",\"replay\":[\"goose-test\",");
            var profile:u8[>..]=[];
            if env("GT_PROJECT_PROFILE",profile) && profile.len>0 {
                json::format_string(jsonl,raw);
                jsonl.append(",\"--profile\",");json::format_string(jsonl,profile);
                jsonl.push(',');json::format_string(jsonl,str("--",backend));
            } else {
                jsonl.append("\"run\",");json::format_string(jsonl,suite);
                jsonl.push(',');json::format_string(jsonl,str("--",backend));jsonl.append(",\"--filter\",");
                json::format_string(jsonl,raw);
            }
            if find(raw,"[seed=")<0 {
                jsonl.append(",\"--seed\",");json::format_string(jsonl,a[3]);
                if find(raw,"[")<0 && a[4]!="-1" {jsonl.append(",\"--case\",");json::format_string(jsonl,a[4]);}
            }
            if enabled("--allow-skipped") {jsonl.append(",\"--allow-skipped\"");}
            if enabled("--permissive") {jsonl.append(",\"--permissive\"");}
            if a.len>12 {
                jsonl.append(",\"--\"");
                for arg in a[12..] {jsonl.push(','); json::format_string(jsonl,arg);}
            }
            jsonl.push(']');
        }
        jsonl.append("}\n");
    }
    if want_xml {
        junit.append("<testcase name=\"");xml(junit,label);junit.append("\"");
        if backend.len>0 {junit.append(" classname=\"");xml(junit,backend);junit.append("\"");}
        junit.append(">");
        if bad {junit.append("<failure>");xml(junit,msg);junit.append("</failure>");}
        else if skipped {junit.append("<skipped type=\"skip\" message=\"");xml(junit,msg);junit.append("\"/>");}
        else if pending {junit.append("<skipped type=\"pending\" message=\"");xml(junit,msg);junit.append("\"/>");}
        junit.append("</testcase>\n");
    }
}

// Write through a sibling temporary file and rename it over the target. This
// is atomic for readers without the fsync cost of write_file_atomic.
fn gt_store_atomic(path:u8[:], data:u8[:]) -> bool {
    let tmp=str(path,".next");
    if !write_file(tmp,data) {return false;}
    if !rename_file(tmp,path) {
        if !delete_file(tmp) {}
        return false;
    }
    return true;
}
fn gt_history_line_less(text:u8[:], a:i64, b:i64) -> bool {
    var i=0;
    loop {
        let ca=if a+i<text.len && text[a+i]!='\n' {text[a+i]} else {0};
        let cb=if b+i<text.len && text[b+i]!='\n' {text[b+i]} else {0};
        if ca!=cb {return ca<cb;}
        if ca==0 {return false;}
        i++;
    }
}
fn gt_history_line_equal(text:u8[:], a:i64, b:i64) -> bool {
    var i=0;
    loop {
        let ca=if a+i<text.len && text[a+i]!='\n' {text[a+i]} else {0};
        let cb=if b+i<text.len && text[b+i]!='\n' {text[b+i]} else {0};
        if ca!=cb {return false;}
        if ca==0 {return true;}
        i++;
    }
}
fn gt_last_space(line:u8[:]) -> i64 {
    var i=line.len;
    while i>0 {i--; if line[i]==' ' {return i;}}
    return -1;
}
// Merge this run's failure record into the suite history. The caller holds
// the per-suite lock (or uses the existing shell path for process artifacts).
fn gt_update_history(record:u8[:]) -> bool {
    var path:u8[>..]=[];
    if !env("GT_HISTORY_PATH",path) || path.len==0 {return true;}
    var owner:u8[>..]=[];
    if !env("GT_HISTORY_OWNER",owner) {owner.clear();}
    var prune_text:u8[>..]=[];
    let prune=env("GT_HISTORY_PRUNE",prune_text) && prune_text=="1";
    var seen=dictionary<const u8[:],bool> {};
    var failed=dictionary<const u8[:],bool> {};
    var order:(const u8[:])[>..]=[];
    for line in split(record,'\n') {
        let fail=starts_with(line,"fail ");
        if !fail && !starts_with(line,"done ") {continue;}
        let id=line[5..];
        if id.len==0 {continue;}
        if !seen.contains(id) {seen.insert(id,true); order.push(id);}
        if fail {failed.insert(id,true);}
        else if failed.contains(id) {let removed=failed.remove(id);}
    }
    var all:u8[>..]=[];
    var old:u8[>..]=[];
    if file_exists(path) && read_file(path,old) {
        for line in split(old,'\n') {
            if line.len==0 {continue;}
            let sp=gt_last_space(line);
            if sp>0 {
                let selector=line[..sp];
                let old_owner=line[sp+1..];
                if old_owner==owner {
                    if prune {continue;}
                    if seen.contains(selector) {continue;}
                }
            }
            all.append(line); all.push('\n');
        }
    }
    for id in order {
        if failed.contains(id) {
            all.append(id); all.push(' '); all.append(owner); all.push('\n');
        }
    }
    var offsets:i64[>..]=[];
    var i=0;
    while i<all.len {
        offsets.push(i);
        let next=find(all[i..],"\n");
        if next<0 {break;}
        i+=next+1;
    }
    sort(offsets) {a,b => gt_history_line_less(all,a,b)};
    var out:u8[>..]=[];
    var last=-1;
    for off in offsets {
        if last>=0 && gt_history_line_equal(all,last,off) {continue;}
        var end=find(all[off..],"\n");
        if end<0 {end=all.len-off;}
        out.append(all[off..off+end]); out.push('\n');
        last=off;
    }
    if file_exists(path) {
        var current:u8[>..]=[];
        if read_file(path,current) && current==out {return true;}
    }
    return gt_store_atomic(path,out);
}
