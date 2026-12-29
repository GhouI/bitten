/* libcurl's older forms, built from a list of arguments and from an array,
 * and what they come to; and the encoding libiconv says the locale has. */
#include "darwin.h"
struct curl_httppost;
struct curl_forms { int option; const char *value; };
int curl_formadd(struct curl_httppost **, struct curl_httppost **, ...);
int curl_formget(struct curl_httppost *, void *, size_t (*)(void *, const char *, size_t));
void curl_formfree(struct curl_httppost *);
int curl_global_sslset(int, const char *, const void ***);
int curl_global_init(long);
const char *locale_charset(void);
char *nl_langinfo(int);
char *strstr(const char *, const char *);
void *memcpy(void *, const void *, size_t);
enum { COPYNAME = 1, PTRCONTENTS = 5, CONTENTSLENGTH = 6, COPYCONTENTS = 4, ARRAY = 8, FILENAME = 16, END = 17, CONTENTTYPE = 14,
       BUFFER = 11, BUFFERPTR = 12, BUFFERLENGTH = 13 };
static char body[4096];
static size_t used;
static size_t append(void *arg, const char *p, size_t n) {
    CHECK(arg == body && used + n < sizeof body);
    memcpy(body + used, p, n);
    used += n;
    return n;
}

int main(void) {
    const void **backends = 0;
    int set = curl_global_sslset(-1, "none such", &backends);
    if (set == 3 && !backends) { /* CURLSSLSET_NO_BACKENDS: no libcurl on this machine, or one without TLS */
        puts("curl forms: skipped");
        return 0;
    }
    CHECK(set == 1 && backends && backends[0]); /* unknown, and here are those there are */
    CHECK(curl_global_init(3) == 0);
    struct curl_httppost *first = 0, *last = 0;
    CHECK(curl_formadd(&first, &last, COPYNAME, "plain", COPYCONTENTS, "value one", END) == 0);
    CHECK(curl_formadd(&first, &last, COPYNAME, "long", PTRCONTENTS, "cut here, not there", CONTENTSLENGTH, 8L, CONTENTTYPE, "text/x-test", END) == 0);
    struct curl_forms array[] = {{BUFFERPTR, "contents of a file"}, {BUFFERLENGTH, (const char *)18L}, {END, 0}};
    CHECK(curl_formadd(&first, &last, COPYNAME, "upload", BUFFER, "name.bin", ARRAY, array, CONTENTTYPE, "application/x-one", END) == 0);
    CHECK(curl_formadd(&first, &last, COPYNAME, "bad", COPYNAME, "twice", END) == 2); /* CURL_FORMADD_OPTION_TWICE */
    CHECK(curl_formget(first, body, append) == 0);
    body[used] = 0;
    CHECK(strstr(body, "name=\"plain\"\r\n\r\nvalue one\r\n"));
    CHECK(strstr(body, "Content-Type: text/x-test\r\n\r\ncut here\r\n"));
    CHECK(strstr(body, "filename=\"name.bin\"\r\nContent-Type: application/x-one\r\n\r\ncontents of a file\r\n"));
    curl_formfree(first);

    CHECK(!strcmp(locale_charset(), nl_langinfo(0 /* CODESET */)));
    puts("curl forms ok");
    return 0;
}
