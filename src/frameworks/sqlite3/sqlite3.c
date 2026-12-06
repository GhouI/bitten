/* SQLite3 bridge: forwards Darwin /usr/lib/libsqlite3.dylib calls directly
 * to the host Linux libsqlite3.so.0 via dlopen/dlsym. The C ABI is identical
 * on x86-64 Linux and macOS for all sqlite3_* functions. */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <pthread.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>

#include "dx.h"

static void *sqlite_handle;
static pthread_mutex_t sqlite_lock = PTHREAD_MUTEX_INITIALIZER;

static void *sqlite_sym(const char *name) {
    pthread_mutex_lock(&sqlite_lock);
    if (!sqlite_handle) {
        sqlite_handle = dlopen("libsqlite3.so.0", RTLD_LAZY | RTLD_LOCAL);
        if (!sqlite_handle) sqlite_handle = dlopen("libsqlite3.so", RTLD_LAZY | RTLD_LOCAL);
    }
    void *h = sqlite_handle;
    pthread_mutex_unlock(&sqlite_lock);
    return h ? dlsym(h, name) : NULL;
}

#define SQL_SYM(name, ret, params, args, fallback)                       \
    static ret d_##name params {                                         \
        static ret (*fn) params;                                         \
        if (!fn) fn = (ret (*) params)sqlite_sym(#name);                 \
        return fn ? fn args : (fallback);                                \
    }                                                                    \
    DX_FN(name)

#define SQL_SYM_VOID(name, params, args)                                 \
    static void d_##name params {                                        \
        static void (*fn) params;                                        \
        if (!fn) fn = (void (*) params)sqlite_sym(#name);                \
        if (fn) fn args;                                                 \
    }                                                                    \
    DX_FN(name)

SQL_SYM(sqlite3_open, int, (const char *f, void **db), (f, db), 1);
SQL_SYM(sqlite3_open_v2, int, (const char *f, void **db, int flags, const char *vfs), (f, db, flags, vfs), 1);
SQL_SYM(sqlite3_close, int, (void *db), (db), 0);
SQL_SYM(sqlite3_close_v2, int, (void *db), (db), 0);
SQL_SYM(sqlite3_exec, int, (void *db, const char *sql, int (*cb)(void *, int, char **, char **), void *arg, char **err), (db, sql, cb, arg, err), 1);
SQL_SYM(sqlite3_prepare_v2, int, (void *db, const char *sql, int n, void **stmt, const char **tail), (db, sql, n, stmt, tail), 1);
SQL_SYM(sqlite3_prepare_v3, int, (void *db, const char *sql, int n, unsigned flags, void **stmt, const char **tail), (db, sql, n, flags, stmt, tail), 1);
SQL_SYM(sqlite3_step, int, (void *stmt), (stmt), 1);
SQL_SYM(sqlite3_reset, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_finalize, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_clear_bindings, int, (void *stmt), (stmt), 0);

SQL_SYM(sqlite3_bind_blob, int, (void *stmt, int idx, const void *val, int n, void (*dtor)(void *)), (stmt, idx, val, n, dtor), 1);
SQL_SYM(sqlite3_bind_blob64, int, (void *stmt, int idx, const void *val, uint64_t n, void (*dtor)(void *)), (stmt, idx, val, n, dtor), 1);
SQL_SYM(sqlite3_bind_double, int, (void *stmt, int idx, double val), (stmt, idx, val), 1);
SQL_SYM(sqlite3_bind_int, int, (void *stmt, int idx, int val), (stmt, idx, val), 1);
SQL_SYM(sqlite3_bind_int64, int, (void *stmt, int idx, int64_t val), (stmt, idx, val), 1);
SQL_SYM(sqlite3_bind_null, int, (void *stmt, int idx), (stmt, idx), 1);
SQL_SYM(sqlite3_bind_text, int, (void *stmt, int idx, const char *val, int n, void (*dtor)(void *)), (stmt, idx, val, n, dtor), 1);
SQL_SYM(sqlite3_bind_text64, int, (void *stmt, int idx, const char *val, uint64_t n, void (*dtor)(void *), unsigned char enc), (stmt, idx, val, n, dtor, enc), 1);
SQL_SYM(sqlite3_bind_parameter_count, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_bind_parameter_index, int, (void *stmt, const char *name), (stmt, name), 0);
SQL_SYM(sqlite3_bind_parameter_name, const char *, (void *stmt, int idx), (stmt, idx), NULL);

SQL_SYM(sqlite3_column_count, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_data_count, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_column_type, int, (void *stmt, int col), (stmt, col), 5);
SQL_SYM(sqlite3_column_bytes, int, (void *stmt, int col), (stmt, col), 0);
SQL_SYM(sqlite3_column_blob, const void *, (void *stmt, int col), (stmt, col), NULL);
SQL_SYM(sqlite3_column_double, double, (void *stmt, int col), (stmt, col), 0.0);
SQL_SYM(sqlite3_column_int, int, (void *stmt, int col), (stmt, col), 0);
SQL_SYM(sqlite3_column_int64, int64_t, (void *stmt, int col), (stmt, col), 0);
SQL_SYM(sqlite3_column_text, const unsigned char *, (void *stmt, int col), (stmt, col), NULL);
SQL_SYM(sqlite3_column_name, const char *, (void *stmt, int col), (stmt, col), NULL);
SQL_SYM(sqlite3_column_decltype, const char *, (void *stmt, int col), (stmt, col), NULL);

SQL_SYM(sqlite3_changes, int, (void *db), (db), 0);
SQL_SYM(sqlite3_total_changes, int, (void *db), (db), 0);
SQL_SYM(sqlite3_last_insert_rowid, int64_t, (void *db), (db), 0);
SQL_SYM(sqlite3_errcode, int, (void *db), (db), 0);
SQL_SYM(sqlite3_extended_errcode, int, (void *db), (db), 0);
SQL_SYM(sqlite3_errmsg, const char *, (void *db), (db), "sqlite3 unavailable");
SQL_SYM(sqlite3_errstr, const char *, (int code), (code), "sqlite3 error");
SQL_SYM(sqlite3_busy_timeout, int, (void *db, int ms), (db, ms), 0);
SQL_SYM(sqlite3_busy_handler, int, (void *db, int (*cb)(void *, int), void *arg), (db, cb, arg), 0);
SQL_SYM(sqlite3_extended_result_codes, int, (void *db, int onoff), (db, onoff), 0);
SQL_SYM(sqlite3_get_autocommit, int, (void *db), (db), 1);
SQL_SYM(sqlite3_sql, const char *, (void *stmt), (stmt), NULL);
SQL_SYM(sqlite3_expanded_sql, char *, (void *stmt), (stmt), NULL);
SQL_SYM(sqlite3_stmt_readonly, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_stmt_busy, int, (void *stmt), (stmt), 0);
SQL_SYM(sqlite3_db_handle, void *, (void *stmt), (stmt), NULL);
SQL_SYM(sqlite3_next_stmt, void *, (void *db, void *stmt), (db, stmt), NULL);
SQL_SYM(sqlite3_libversion, const char *, (void), (), "3.45.0");
SQL_SYM(sqlite3_libversion_number, int, (void), (), 3045000);
SQL_SYM(sqlite3_threadsafe, int, (void), (), 1);
SQL_SYM(sqlite3_initialize, int, (void), (), 0);
SQL_SYM(sqlite3_shutdown, int, (void), (), 0);
SQL_SYM(sqlite3_malloc, void *, (int n), (n), NULL);
SQL_SYM_VOID(sqlite3_free, (void *p), (p));
SQL_SYM_VOID(sqlite3_interrupt, (void *db), (db));
SQL_SYM(sqlite3_create_function_v2, int,
        (void *db, const char *name, int nargs, int enc, void *app,
         void (*xFunc)(void *, int, void **), void (*xStep)(void *, int, void **),
         void (*xFinal)(void *), void (*xDestroy)(void *)),
        (db, name, nargs, enc, app, xFunc, xStep, xFinal, xDestroy), 0);
SQL_SYM(sqlite3_create_collation_v2, int,
        (void *db, const char *name, int enc, void *arg,
         int (*cmp)(void *, int, const void *, int, const void *), void (*destroy)(void *)),
        (db, name, enc, arg, cmp, destroy), 0);

static int d_sqlite3_config(int op, intptr_t a1, intptr_t a2, intptr_t a3) {
    static int (*fn)(int, ...);
    if (!fn) fn = (int (*)(int, ...))sqlite_sym("sqlite3_config");
    return fn ? fn(op, a1, a2, a3) : 0;
}
DX_FN(sqlite3_config);

static int d_sqlite3_db_config(void *db, int op, intptr_t a1, intptr_t a2, intptr_t a3) {
    static int (*fn)(void *, int, ...);
    if (!fn) fn = (int (*)(void *, int, ...))sqlite_sym("sqlite3_db_config");
    return fn ? fn(db, op, a1, a2, a3) : 0;
}
DX_FN(sqlite3_db_config);
