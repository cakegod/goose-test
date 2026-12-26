// Compare the entire set, including unchanged snapshots, before writing any file.
// The serial backend stages proposals in the per-invocation scratch directory.
fn publish_snapshots(ids:i64[:], order:Result&?[:], backend:u8[:], tag:u8[:], count:i64&, paths:u8[>..]&) -> i64,u8[>..] {
    if !enabled("--approve") {return -1,[];}
    var stage:u8[>..]=[];
    if !env("GOOSE_TEST_APPROVE_DIR",stage) {return ids[0],"missing snapshot directory";}
    let verify=a[1]=="verify";
    let staging=verify && backend=="debug";
    var seen:dictionary<const u8[:],bool> = dictionary<const u8[:],bool>{};
    var n=0;
    for id in ids {
        let r=order[id];
        if !r || r.failed {return -1,[];}
        if r.pending || r.skipped {return id,"snapshot approval requires a complete run";}
        for row in r.rows {
            if row_pending(row) || row_skipped(row) {return id,"snapshot approval requires a complete run";}
        }
        for item in r.snapshots {
            let path=item.path[..];
            if seen.contains(path) {return id,str("duplicate snapshot destination: ",path);}
            seen.insert(path,true);
            if is_dir(path) {return id,str("invalid snapshot destination: ",path);}
            if verify {
                let target=str(stage,"/",n);
                let candidate=str(path,"\0",item.data);
                if staging {
                    if !write_file(target,candidate) {return id,str("cannot stage snapshot: ",path);}
                } else {
                    var previous:u8[>..]=[];
                    if !read_file(target,previous) || candidate!=previous {return id,str("snapshot disagreement between debug and native: ",path);}
                }
            }
            n++;
        }
    }
    if staging {
        if !write_file(str(stage,"/count"),str(n)) {return ids[0],"cannot stage snapshot count";}
        return -1,[];
    }
    if verify {
        var total:u8[>..]=[];
        if !read_file(str(stage,"/count"),total) || total!=str(n) {return ids[0],"snapshot disagreement between debug and native: different counts";}
    }
    for id in ids {
        let r=order[id];
        if !r {continue;}
        for item in r.snapshots {
            let path=item.path[..];
            var previous:u8[>..]=[];
            let exists=read_file(path,previous);
            if exists && previous==item.data {continue;}
            if !write_file_atomic(path,item.data) {return id,str("cannot publish snapshot: ",path);}
            if exists {let diff,_=byte_difference(item.data,previous,path,""); print("SNAPSHOT UPDATED ",diff);}
            else {print("SNAPSHOT CREATED ",path," (",item.data.len," bytes)");}
            format(paths,path,"\n");count++;
            print(tag,"APPROVE ",shown_label(key(id)),": ",path);
        }
    }
    return -1,[];
}
