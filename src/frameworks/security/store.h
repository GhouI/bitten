/* The login keychain's file and what protects it. */
#ifndef DX_SEC_STORE_H
#define DX_SEC_STORE_H

#include "sec.h"

enum {
    INTERACTION_NOT_ALLOWED = -25308, NOT_AVAILABLE = -25291, AUTHENTICATION_FAILED = -25293, USER_CANCELED = -128,
    DECODE_FAILED = -26275, IO_FAILED = -36, WRITE_PERMISSION = -61, DISK_FULL = -34,
};
enum { STORE_KEY_SIZE = 32, STORE_KEYS = 8 };

/* secret_service.c: the keys that the desktop's Secret Service holds for
 * bitten; one is made when there is none and `create`. Without `interact`
 * the user is asked nothing. Returns 0, an error, or SERVICE_ABSENT when
 * nothing on this machine offers the service. */
enum { SERVICE_ABSENT = 1 };
int32_t sec_service_keys(bool interact, bool create, uint8_t keys[STORE_KEYS][STORE_KEY_SIZE], int *count);

/* store.c */
bool sec_store_exists(void);
bool sec_store_locked(void);
extern _Atomic bool sec_interaction; /* SecKeychainSetUserInteractionAllowed */

#endif
