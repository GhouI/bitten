/* Who may have the display's page. The page shows a program's windows and
 * types in them, and any page open in the user's browser can try to connect
 * to a server on this machine. Two things a browser says cannot be set by
 * such a page: Origin, which page is asking, and Host, the name the server
 * was reached by (a name of the page's own can be made to lead here). */
#include <ctype.h>
#include <stddef.h>
#include <stdio.h>
#include <string.h>
#include <strings.h>

#include "access.h"

int display_header(const char *request, const char *name, char *out, unsigned long size) {
    const size_t length = strlen(name);
    int found = 0;
    out[0] = 0;
    for (const char *line = strstr(request, "\r\n"); line; line = strstr(line, "\r\n")) {
        line += 2;
        if (strncasecmp(line, name, length) || line[length] != ':') continue;
        const char *v = line + length + 1 + strspn(line + length + 1, " \t"), *end = v + strcspn(v, "\r\n");
        while (end > v && (end[-1] == ' ' || end[-1] == '\t')) end--;
        if ((size_t)(end - v) >= size) return -1;
        memcpy(out, v, (size_t)(end - v));
        out[end - v] = 0;
        found++;
    }
    return found;
}

/* A host and port ("name", "name:80", "[::1]:80") taken apart; the port is
 * `usual` when there is none. */
static bool authority(char *text, int usual, const char **host, int *port) {
    char *colon = *text == '[' ? strchr(text, ']') : text + strcspn(text, ":");
    if (!colon) return false;
    if (*text == '[') colon++;
    *port = usual;
    if (*colon) {
        int n = 0;
        if (*colon != ':' || strspn(colon + 1, "0123456789") != strlen(colon + 1) || strlen(colon + 1) > 5) return false;
        if (colon[1]) sscanf(colon + 1, "%d", &n), *port = n;
        *colon = 0;
    }
    *host = text;
    return *text;
}

/* Whether the target has token=... as one of its parameters. Every byte is
 * compared, so that how long it takes says nothing. */
static bool has_token(const char *request, const char *token) {
    const char *line = request + strcspn(request, "\r\n"), *p = request + strcspn(request, "?\r\n");
    const size_t length = strlen(token);
    if (!length) return false;
    while (p < line && *p != ' ') {
        const char *value = ++p;
        p += strcspn(p, "& \r\n");
        if (strncmp(value, "token=", 6)) continue;
        value += 6;
        if ((size_t)(p - value) != length) continue;
        unsigned char wrong = 0;
        for (size_t i = 0; i < length; i++) wrong |= (unsigned char)(value[i] ^ token[i]);
        if (!wrong) return true;
    }
    return false;
}

int display_access(const char *request, const char *token, bool near) {
    char host_line[300], again[300], origin[300], key[100];
    if (!strstr(request, "\r\n\r\n")) return 431; /* a header not seen could be the one that counts */
    const int hosts = display_header(request, "Host", host_line, sizeof host_line),
              origins = display_header(request, "Origin", origin, sizeof origin),
              keys = display_header(request, "Sec-WebSocket-Key", key, sizeof key);
    if (hosts != 1 || origins < 0 || origins > 1 || keys < 0 || keys > 1) return 400;
    memcpy(again, host_line, sizeof again);
    const char *host, *from;
    int port, from_port;
    if (!authority(host_line, 80, &host, &port)) return 400;
    const bool local = !strcasecmp(host, "localhost") || !strcmp(host, "127.0.0.1") || !strcmp(host, "[::1]");
    if (!(local && near) && !has_token(request, token)) return 403;
    if (keys && origins) {
        const int usual = !strncasecmp(origin, "http://", 7) ? 80 : !strncasecmp(origin, "https://", 8) ? 443 : 0;
        if (!usual || !authority(again, usual, &host, &port) || !authority(origin + (usual == 80 ? 7 : 8), usual, &from, &from_port) ||
            strcasecmp(host, from) || port != from_port)
            return 403;
    }
    return 200;
}
