#if __has_include(<sqlite3.h>)
#include <sqlite3.h>
#else
#include <stdint.h>
typedef struct sqlite3 sqlite3;
typedef struct sqlite3_stmt sqlite3_stmt;
typedef void (*sqlite3_destructor_type)(void *);
#define SQLITE_OK 0
#define SQLITE_ROW 100
#define SQLITE_DONE 101
#define SQLITE_INTEGER 1
#define SQLITE_FLOAT 2
#define SQLITE_TEXT 3
#define SQLITE_NULL 5
#define SQLITE_OPEN_READWRITE 2
#define SQLITE_OPEN_CREATE 4
#define SQLITE_OPEN_FULLMUTEX 65536
int sqlite3_open_v2(const char *, sqlite3 **,int,const char *);
int sqlite3_close_v2(sqlite3 *);
int sqlite3_busy_timeout(sqlite3 *,int);
int sqlite3_prepare_v2(sqlite3 *,const char *,int,sqlite3_stmt **,const char **);
int sqlite3_step(sqlite3_stmt *);
int sqlite3_finalize(sqlite3_stmt *);
int sqlite3_bind_parameter_count(sqlite3_stmt *);
const char *sqlite3_bind_parameter_name(sqlite3_stmt *,int);
int sqlite3_bind_null(sqlite3_stmt *,int);
int sqlite3_bind_int64(sqlite3_stmt *,int,int64_t);
int sqlite3_bind_text(sqlite3_stmt *,int,const char *,int,sqlite3_destructor_type);
int sqlite3_column_count(sqlite3_stmt *);
const char *sqlite3_column_name(sqlite3_stmt *,int);
int sqlite3_column_type(sqlite3_stmt *,int);
int64_t sqlite3_column_int64(sqlite3_stmt *,int);
double sqlite3_column_double(sqlite3_stmt *,int);
const unsigned char *sqlite3_column_text(sqlite3_stmt *,int);
int sqlite3_column_bytes(sqlite3_stmt *,int);
int sqlite3_changes(sqlite3 *);
#endif
