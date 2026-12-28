#!/usr/bin/env python3
"""SecureTransport against a TLS server here: a trusted one, one nobody signed, one with another name."""
import os
import shutil
import ssl
import socket
import subprocess
import sys
import tempfile
import threading
from pathlib import Path

MAIN = """
typedef unsigned long size_t;
typedef int (*io)(const void *, void *, size_t *);
int printf(const char *, ...), atoi(const char *);
long read(int, void *, size_t), write(int, const void *, size_t);
int socket(int, int, int), connect(int, const void *, unsigned), fcntl(int, int, ...), usleep(unsigned);
int *__error(void);
size_t strlen(const char *);
void *CFArrayCreate(const void *, const void **, long, const void *);
long CFArrayGetCount(const void *);
const void *CFArrayGetValueAtIndex(const void *, long);
unsigned char CFEqual(const void *, const void *);
extern const char kCFTypeArrayCallBacks[];
const void *CFStringCreateWithCString(const void *, const char *, unsigned);
void CFRelease(const void *);
void *SSLCreateContext(const void *, int, int);
int SSLSetIOFuncs(void *, io, io), SSLSetConnection(void *, const void *), SSLSetPeerDomainName(void *, const char *, size_t);
int SSLSetProtocolVersionMin(void *, int), SSLSetALPNProtocols(void *, const void *), SSLCopyALPNProtocols(void *, const void **);
int SSLSetSessionOption(void *, int, unsigned char), SSLCopyPeerTrust(void *, const void **);
const void *SecTrustCopyCertificateChain(const void *);
int SSLGetNumberSupportedCiphers(void *, size_t *), SSLGetSupportedCiphers(void *, unsigned *, size_t *), SSLSetEnabledCiphers(void *, const unsigned *, size_t);
int SSLGetNegotiatedCipher(void *, unsigned *), SSLGetNegotiatedProtocolVersion(void *, int *);
int SSLHandshake(void *), SSLRead(void *, void *, size_t, size_t *), SSLWrite(void *, const void *, size_t, size_t *), SSLClose(void *);
/* An unblocking socket that takes little at a time. */
static int get(const void *c, void *data, size_t *length) {
    size_t want = *length;
    long n = read((int)(long)c, data, want);
    *length = n > 0 ? n : 0;
    return n == 0 ? -9816 : (size_t)n == want ? 0 : -9803;
}
static int put(const void *c, void *data, size_t *length) {
    size_t want = *length;
    long n = write((int)(long)c, data, want > 5000 ? 5000 : want);
    *length = n > 0 ? n : 0;
    return (size_t)n == want ? 0 : -9803;
}
static char big[200000], back[200000];
int main(int argc, char **argv) {
    struct { unsigned char length, family; unsigned short port; unsigned address; char zero[8]; } to = {16, 2, 0, 0x0100007f};
    int port = atoi(argv[1]), fd = socket(2, 1, 0), status, version = 0, judge = argc > 3;
    to.port = (unsigned short)(port >> 8 | port << 8);
    if (connect(fd, &to, 16)) return 2;
    fcntl(fd, 4, 4);
    void *s = SSLCreateContext(0, 1, 0);
    SSLSetIOFuncs(s, get, put);
    SSLSetConnection(s, (void *)(long)fd);
    SSLSetPeerDomainName(s, argv[2], strlen(argv[2]));
    SSLSetProtocolVersionMin(s, 8);
    if (judge) SSLSetSessionOption(s, 0, 1);
    unsigned ciphers[200], cipher = 0;
    size_t n = 200, count = 0;
    SSLGetNumberSupportedCiphers(s, &count);
    if (SSLGetSupportedCiphers(s, ciphers, &n) || n != count || SSLSetEnabledCiphers(s, ciphers, n)) return 3;
    const void *names[] = {CFStringCreateWithCString(0, "h2", 0x08000100), CFStringCreateWithCString(0, "http/1.1", 0x08000100)};
    SSLSetALPNProtocols(s, CFArrayCreate(0, names, 2, kCFTypeArrayCallBacks));
    while ((status = SSLHandshake(s)) == -9803) usleep(1000);
    if (judge && status == -9841) {
        const void *trust = 0;
        SSLCopyPeerTrust(s, &trust);
        printf("judge %ld ", CFArrayGetCount(SecTrustCopyCertificateChain(trust)));
        status = SSLHandshake(s);
    }
    printf("%d", status);
    if (!status) {
        const void *chosen = 0;
        SSLCopyALPNProtocols(s, &chosen);
        SSLGetNegotiatedProtocolVersion(s, &version);
        printf(" version %d alpn %d cipher %d", version, chosen && CFEqual(CFArrayGetValueAtIndex(chosen, 0), names[1]), !SSLGetNegotiatedCipher(s, &cipher) && cipher);
        for (size_t i = 0; i < sizeof big; i++) big[i] = (char)(i * 7 + i / 256);
        status = SSLWrite(s, big, sizeof big, &n);
        while (status == -9803) { usleep(100); status = SSLWrite(s, 0, 0, &n); }
        size_t got = 0;
        do {
            status = SSLRead(s, back + got, sizeof back - got, &n);
            got += n;
            if (status == -9803) usleep(100);
        } while (status == -9803 && got < sizeof back);
        int same = got == sizeof back;
        for (size_t i = 0; same && i < got; i++) same = big[i] == back[i];
        while ((status = SSLRead(s, back, 1, &n)) == -9803) usleep(100);
        printf(" echo %d end %d", same, status);
    }
    SSLClose(s);
    CFRelease(s);
    printf("\\n");
    return 0;
}
"""


def serve(listener, context):
    while True:
        try:
            plain, _ = listener.accept()
        except OSError:
            return
        try:
            with context.wrap_socket(plain, server_side=True) as s:
                data = b""
                while len(data) < 200000:
                    more = s.recv(65536)
                    if not more:
                        break
                    data += more
                s.sendall(data)
                s.unwrap()
        except (OSError, ssl.SSLError):
            plain.close()


def main():
    mrun, cc, ld, sdk = sys.argv[1], sys.argv[2].split(), sys.argv[3].split(), sys.argv[4]
    if not shutil.which("openssl"):
        print("secure transport: skipped, no openssl command here")
        return
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        subprocess.run(["openssl", "req", "-x509", "-newkey", "rsa:2048", "-nodes", "-days", "2", "-subj", "/CN=bitten.test",
                        "-addext", "subjectAltName=DNS:bitten.test", "-keyout", tmp / "key.pem", "-out", tmp / "cert.pem"],
                       check=True, capture_output=True)
        context = ssl.SSLContext(ssl.PROTOCOL_TLS_SERVER)
        context.load_cert_chain(tmp / "cert.pem", tmp / "key.pem")
        context.set_alpn_protocols(["http/1.1"])
        listener = socket.create_server(("127.0.0.1", 0))
        threading.Thread(target=serve, args=(listener, context), daemon=True).start()
        (tmp / "main.c").write_text(MAIN)
        subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-O1", "-w", "-c", "-o", tmp / "main.o", tmp / "main.c"], check=True)
        subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", "-e", "_main", "-L", sdk,
                        "-lSystem", "-o", tmp / "main", tmp / "main.o"], check=True)
        good = " version 10 alpn 1 cipher 1 echo 1 end -9805\n"
        cases = [("trusted", ["bitten.test"], tmp / "cert.pem", "0" + good), ("nobody's", ["bitten.test"], os.devnull, "-9813\n"),
                 ("misnamed", ["other.test"], tmp / "cert.pem", "-9843\n"), ("judged", ["other.test", "judge"], os.devnull, "judge 1 0" + good)]
        for name, args, roots, expected in cases:
            out = subprocess.run([mrun, tmp / "main", str(listener.getsockname()[1]), *args], capture_output=True, text=True, timeout=60,
                                 env={**os.environ, "SSL_CERT_FILE": str(roots), "SSL_CERT_DIR": str(tmp / "none")})
            if out.stdout != expected or out.returncode:
                sys.exit(f"secure transport, {name}: got {out.stdout!r}, expected {expected!r}\n{out.stderr}")
        listener.close()
    print("secure transport: ok")


main()
