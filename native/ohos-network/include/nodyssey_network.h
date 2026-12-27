#ifndef NODYSSEY_NETWORK_H
#define NODYSSEY_NETWORK_H

#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// Blocking execution intended to be invoked from a background N-API async worker thread.
// Ownership of the returned NUL-terminated JSON string passes to the caller; release via nodyssey_network_free.
char *nodyssey_network_execute(const char *request_json);

// RFC 8484 wire-format DoH lookup helper (queries A, optional AAAA, and HTTPS Type 65 ECH records).
char *nodyssey_network_doh_lookup(const char *request_json);

// Async polling API (kept compatible with nodyssey-network C ABI).
uint64_t nodyssey_network_start(const char *request_json);
char *nodyssey_network_take(uint64_t request_id);
void nodyssey_network_cancel(uint64_t request_id);
void nodyssey_network_free(char *result);

#ifdef __cplusplus
}
#endif

#endif
