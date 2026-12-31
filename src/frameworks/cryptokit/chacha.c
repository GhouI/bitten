/* ChaCha20-Poly1305 (RFC 8439) behind CryptoKit's ChaChaPoly. Poly1305 works
 * on three limbs of 44, 44 and 42 bits. */
#include <stdint.h>
#include <string.h>

#include "dx.h"

static uint32_t le32(const uint8_t *p) {
    return (uint32_t)p[0] | (uint32_t)p[1] << 8 | (uint32_t)p[2] << 16 | (uint32_t)p[3] << 24;
}
static uint64_t le64(const uint8_t *p) { return le32(p) | (uint64_t)le32(p + 4) << 32; }
static void put64(uint8_t *p, uint64_t v) {
    for (int i = 0; i < 8; i++) p[i] = (uint8_t)(v >> (8 * i));
}
static uint32_t rotl(uint32_t v, int n) { return v << n | v >> (32 - n); }

static void quarter(uint32_t *s, int a, int b, int c, int d) {
    s[a] += s[b]; s[d] = rotl(s[d] ^ s[a], 16);
    s[c] += s[d]; s[b] = rotl(s[b] ^ s[c], 12);
    s[a] += s[b]; s[d] = rotl(s[d] ^ s[a], 8);
    s[c] += s[d]; s[b] = rotl(s[b] ^ s[c], 7);
}

static void block(uint8_t out[64], const uint8_t key[32], const uint8_t nonce[12], uint32_t counter) {
    uint32_t s[16] = {0x61707865, 0x3320646e, 0x79622d32, 0x6b206574}, w[16];
    for (int i = 0; i < 8; i++) s[4 + i] = le32(key + 4 * i);
    s[12] = counter;
    for (int i = 0; i < 3; i++) s[13 + i] = le32(nonce + 4 * i);
    memcpy(w, s, sizeof w);
    for (int i = 0; i < 10; i++) {
        quarter(w, 0, 4, 8, 12); quarter(w, 1, 5, 9, 13); quarter(w, 2, 6, 10, 14); quarter(w, 3, 7, 11, 15);
        quarter(w, 0, 5, 10, 15); quarter(w, 1, 6, 11, 12); quarter(w, 2, 7, 8, 13); quarter(w, 3, 4, 9, 14);
    }
    for (int i = 0; i < 16; i++) {
        uint32_t v = w[i] + s[i];
        for (int k = 0; k < 4; k++) out[4 * i + k] = (uint8_t)(v >> (8 * k));
    }
}

static void chacha20(uint8_t *out, const uint8_t *in, size_t len, const uint8_t *key, const uint8_t *nonce) {
    uint8_t ks[64];
    for (uint32_t counter = 1; len; counter++) {
        size_t n = len < 64 ? len : 64;
        block(ks, key, nonce, counter);
        for (size_t i = 0; i < n; i++) out[i] = in[i] ^ ks[i];
        in += n; out += n; len -= n;
    }
    explicit_bzero(ks, sizeof ks);
}

#define M44 0xfffffffffffULL
#define M42 0x3ffffffffffULL
struct poly { uint64_t r[3], h[3], pad[2]; };

static void poly_init(struct poly *p, const uint8_t key[32]) {
    uint64_t t0 = le64(key), t1 = le64(key + 8);
    p->r[0] = t0 & 0xffc0fffffffULL;
    p->r[1] = ((t0 >> 44) | (t1 << 20)) & 0xfffffc0ffffULL;
    p->r[2] = (t1 >> 24) & 0x00ffffffc0fULL;
    p->h[0] = p->h[1] = p->h[2] = 0;
    p->pad[0] = le64(key + 16);
    p->pad[1] = le64(key + 24);
}

/* Data padded with zeros to whole blocks, as the construction wants. */
static void poly_update(struct poly *p, const uint8_t *m, size_t len) {
    uint64_t r0 = p->r[0], r1 = p->r[1], r2 = p->r[2], s1 = r1 * 20, s2 = r2 * 20;
    while (len) {
        uint8_t last[16] = {0};
        const uint8_t *b = m;
        size_t n = len < 16 ? len : 16;
        if (n < 16) { memcpy(last, m, n); b = last; }
        uint64_t t0 = le64(b), t1 = le64(b + 8);
        uint64_t h0 = p->h[0] + (t0 & M44);
        uint64_t h1 = p->h[1] + (((t0 >> 44) | (t1 << 20)) & M44);
        uint64_t h2 = p->h[2] + ((t1 >> 24) & M42) + (1ULL << 40);
        unsigned __int128 d0 = (unsigned __int128)h0 * r0 + (unsigned __int128)h1 * s2 + (unsigned __int128)h2 * s1;
        unsigned __int128 d1 = (unsigned __int128)h0 * r1 + (unsigned __int128)h1 * r0 + (unsigned __int128)h2 * s2;
        unsigned __int128 d2 = (unsigned __int128)h0 * r2 + (unsigned __int128)h1 * r1 + (unsigned __int128)h2 * r0;
        d1 += (uint64_t)(d0 >> 44);
        d2 += (uint64_t)(d1 >> 44);
        h0 = ((uint64_t)d0 & M44) + (uint64_t)(d2 >> 42) * 5;
        p->h[2] = (uint64_t)d2 & M42;
        p->h[1] = ((uint64_t)d1 & M44) + (h0 >> 44);
        p->h[0] = h0 & M44;
        m += n; len -= n;
    }
}

static void poly_final(struct poly *p, uint8_t tag[16]) {
    uint64_t h0 = p->h[0], h1 = p->h[1], h2 = p->h[2], c;
    for (int i = 0; i < 2; i++) {
        c = h1 >> 44; h1 &= M44; h2 += c;
        c = h2 >> 42; h2 &= M42; h0 += c * 5;
        c = h0 >> 44; h0 &= M44; h1 += c;
    }
    /* h - p, taken when that is not negative */
    uint64_t g0 = h0 + 5, g1, g2;
    c = g0 >> 44; g0 &= M44;
    g1 = h1 + c; c = g1 >> 44; g1 &= M44;
    g2 = h2 + c - (1ULL << 42);
    uint64_t take = (g2 >> 63) - 1;
    h0 = (h0 & ~take) | (g0 & take);
    h1 = (h1 & ~take) | (g1 & take);
    h2 = (h2 & ~take) | (g2 & take);
    unsigned __int128 v = (unsigned __int128)(h0 | (h1 << 44)) + p->pad[0];
    put64(tag, (uint64_t)v);
    put64(tag + 8, ((h1 >> 20) | (h2 << 24)) + p->pad[1] + (uint64_t)(v >> 64));
}

/* argv: key (32 bytes), its length, nonce (12), its length, aad, aadlen, in,
 * inlen, out, tag (16 bytes). op 0 seals, 1 opens (and checks the tag). */
int bitten_ck_chachapoly(int op, const intptr_t *argv) {
    const uint8_t *key = (const uint8_t *)argv[0], *nonce = (const uint8_t *)argv[2];
    const uint8_t *aad = (const uint8_t *)argv[4], *in = (const uint8_t *)argv[6];
    size_t aadlen = (size_t)argv[5], len = (size_t)argv[7];
    uint8_t *out = (uint8_t *)argv[8], *tag = (uint8_t *)argv[9];
    if (argv[1] != 32 || argv[3] != 12) return -1;
    uint8_t first[64], lengths[16], mine[16];
    struct poly p;
    if (!op) chacha20(out, in, len, key, nonce);
    block(first, key, nonce, 0);
    poly_init(&p, first);
    poly_update(&p, aad, aadlen);
    poly_update(&p, op ? in : out, len);
    put64(lengths, aadlen);
    put64(lengths + 8, len);
    poly_update(&p, lengths, 16);
    poly_final(&p, mine);
    explicit_bzero(first, sizeof first);
    explicit_bzero(&p, sizeof p);
    if (!op) { memcpy(tag, mine, 16); return 0; }
    uint8_t diff = 0;
    for (int i = 0; i < 16; i++) diff |= mine[i] ^ tag[i];
    if (diff) return -1;
    chacha20(out, in, len, key, nonce);
    return 0;
}
DX_EXPORT("_bitten_ck_chachapoly", bitten_ck_chachapoly);
