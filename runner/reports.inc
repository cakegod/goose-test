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
