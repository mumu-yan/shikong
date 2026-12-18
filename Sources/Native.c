#include "Native.h"
#include "zstd.h"
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <libproc.h>
#include <unistd.h>
#include <malloc/malloc.h>

// Identical fields to Node, with no padding or ambiguous path delimiters.
int cache_entry(CC_SHA256_CTX *ctx, const char *path, int32_t device,
                uint64_t inode, int64_t length, int64_t allocated,
                int64_t modified, int64_t changed, uint16_t links, uint16_t type) {
    const uint64_t fields[] = {(uint64_t)device, inode, (uint64_t)length,
        (uint64_t)allocated, (uint64_t)modified, (uint64_t)changed, links, type};
    return CC_SHA256_Update(ctx,fields,sizeof(fields)) &&
           CC_SHA256_Update(ctx,path,(CC_LONG)(strlen(path)+1));
}

void trim_idle_memory(void) {
    // Return unused allocator pages only. No cache files or live allocations
    // are touched. Called after a window is parked or a large scan finishes.
    malloc_zone_pressure_relief(NULL,0);
}

int codex_running(void) {
    int size = proc_listpids(PROC_ALL_PIDS,0,NULL,0);
    if (size <= 0) return 1;
    size += 4096;
    pid_t *all = malloc(size);
    if (!all) return 1;
    int used = proc_listpids(PROC_ALL_PIDS,0,all,size);
    int busy = used <= 0 || used >= size;
    for (int i=0; !busy && i<used/(int)sizeof(pid_t); i++) {
        char path[PROC_PIDPATHINFO_MAXSIZE];
        if (all[i] <= 0 || proc_pidpath(all[i],path,sizeof(path)) <= 0) continue;
        const char *base = strrchr(path,'/');
        if (base && (!strcmp(base,"/codex") || !strcmp(base,"/Codex") ||
                     !strcmp(base,"/ChatGPT") || !strcmp(base,"/codex-app-server") ||
                     strstr(path,"/Codex Framework.framework/"))) busy=1;
    }
    free(all);
    return busy;
}

// Keep the possible tail of a path between chunks. Never parse large base64 fields or
// materialize a transcript. The receiver validates every match against local roots.
enum { chunk=256*1024, tail=4096 };
static int delimiter(unsigned char c) {
    return c<' ' || c=='"' || c=='\\' || c=='<' || c=='>';
}

// Bound the verification cost even on gigabyte logs. Keep a digest, never
// transcript bytes. A sample cannot prove that the whole prefix is unchanged:
// manual scans and cleanup discard all results derived from appends.
int reference_stamp(int fd, int64_t length, ReferenceStamp *stamp) {
    if (length<=0) return 0;
    enum { pages=5 };
    unsigned char sample[pages*tail];
    size_t used=0;
    for (int i=0; i<pages && (int64_t)used<length; i++) {
        int64_t pos=(int64_t)used;
        if (length>pages*tail)
            pos=i==pages-1 ? length-tail : (length-tail)/(pages-1)*i;
        size_t count=length-pos<tail ? (size_t)(length-pos) : tail;
        if (pread(fd,sample+used,count,pos)!=(ssize_t)count) return 0;
        used+=count;
    }
    if (!CC_SHA256(sample,(CC_LONG)used,stamp->digest)) return 0;
    // Replay a possible unfinished path, including incomplete UTF-8 and URL
    // escapes. This matches the maximum lookahead used by paths().
    size_t replay=0;
    while (replay<tail && replay<used && !delimiter(sample[used-1-replay])) replay++;
    stamp->resume=length-(int64_t)replay;
    return 1;
}
int same_stamp(const ReferenceStamp *a, const ReferenceStamp *b) {
    return a->resume==b->resume && !memcmp(a->digest,b->digest,sizeof(a->digest));
}

static size_t paths(char *buf, size_t n, int final, int64_t base, void *ctx, PathMatch match) {
    size_t limit = final ? n : (n>tail ? n-tail : 0);
    size_t i=0;
    while (i<limit) {
        char *hit=memchr(buf+i,'/',limit-i);
        if (!hit) break;
        size_t pos=hit-buf;
        i=pos+1;
        if (n-pos<7) continue;
        if (memcmp(hit,"/Users/",7) && memcmp(hit,"/.codex",7) &&
            !(n-pos>=13 && !memcmp(hit,"/attachments/",13)) &&
            !(n-pos>=18 && !memcmp(hit,"/generated_images/",18)) &&
            !(n-pos>=16 && !memcmp(hit,"/visualizations/",16))) continue;
        size_t end=pos;
        while(end<n && end-pos<tail) {
            unsigned char c=buf[end];
            if(delimiter(c)) break;
            end++;
        }
        if(end-pos>7) match(ctx,hit,(int)(end-pos),base+(int64_t)pos);
    }
    memmove(buf,buf+limit,n-limit);
    return n-limit;
}
int scan_references(int fd, int compressed, int64_t start, int64_t length, void *ctx, PathMatch match) {
    if(start<0 || start>length || (compressed && start)) return 0;
    char *in=compressed ? malloc(chunk) : NULL, *out=malloc(chunk+tail);
    ZSTD_DStream *z=compressed ? ZSTD_createDStream() : NULL;
    int ok=out && (!compressed || (in && z && !ZSTD_isError(ZSTD_initDStream(z)) &&
        !ZSTD_isError(ZSTD_DCtx_setParameter(z,ZSTD_d_windowLogMax,27))));
    size_t held=0, remaining=compressed;
    int64_t pos=start;
    while(ok && pos<length) {
        size_t n=length-pos<chunk ? (size_t)(length-pos) : chunk;
        if (pread(fd,compressed ? in : out+held,n,pos)!=(ssize_t)n) {ok=0;break;}
        pos+=n;
        if(!compressed) {
            held=paths(out,held+n,0,pos-n-held,ctx,match);
            continue;
        }
        ZSTD_inBuffer src={in,n,0};
        while(src.pos<src.size) {
            ZSTD_outBuffer dst={out+held,chunk,0};
            remaining=ZSTD_decompressStream(z,&dst,&src);
            if(ZSTD_isError(remaining)) {ok=0;break;}
            held=paths(out,held+dst.pos,0,0,ctx,match);
        }
    }
    if(ok) paths(out,held,1,compressed ? 0 : pos-(int64_t)held,ctx,match);
    ok=ok && !remaining;
    free(in); free(out);
    ZSTD_freeDStream(z);
    return ok;
}
