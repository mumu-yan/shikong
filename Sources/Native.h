#include <stdint.h>
#include <sqlite3.h>
#include <CommonCrypto/CommonDigest.h>
int cache_entry(CC_SHA256_CTX *ctx, const char *path, int32_t device,
                uint64_t inode, int64_t length, int64_t allocated,
                int64_t modified, int64_t changed, uint16_t links, uint16_t type);
void trim_idle_memory(void);
typedef void (*PathMatch)(void *, const char *, int, int64_t);
typedef struct {
    int64_t resume;
    unsigned char digest[32];
} ReferenceStamp;
int reference_stamp(int fd, int64_t length, ReferenceStamp *stamp);
int same_stamp(const ReferenceStamp *a, const ReferenceStamp *b);
int scan_references(int fd, int compressed, int64_t start, int64_t length, void *context, PathMatch found);
int codex_running(void);
