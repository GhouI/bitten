#!/usr/bin/env python3
"""SecTrust against an authority here that publishes who is revoked, by OCSP
and by a list, and an issuer that a server forgot to send."""
import base64
import http.server
import os
import shutil
import subprocess
import sys
import tempfile
import threading
import urllib.parse
from pathlib import Path

MAIN = """
typedef const void *Ref;
int printf(const char *, ...), strcmp(const char *, const char *), atoi(const char *);
void *fopen(const char *, const char *);
unsigned long fread(void *, unsigned long, unsigned long, void *);
int fclose(void *);
Ref CFDataCreate(Ref, const unsigned char *, long), CFArrayCreate(Ref, const Ref *, long, const void *);
extern const char kCFTypeArrayCallBacks[];
extern Ref kCFBooleanTrue, kSecTrustRevocationChecked, kSecTrustRevocationValidUntilDate, kSecTrustResultValue;
Ref CFDictionaryGetValue(Ref, Ref);
long CFArrayGetCount(Ref), CFErrorGetCode(Ref), CFDataGetLength(Ref);
unsigned char CFNumberGetValue(Ref, long, void *);
double CFDateGetAbsoluteTime(Ref), CFAbsoluteTimeGetCurrent(void);
Ref SecCertificateCreateWithData(Ref, Ref), SecPolicyCreateBasicX509(void), SecPolicyCreateSSL(unsigned char, Ref);
Ref SecPolicyCreateRevocation(unsigned long), SecTrustCopyResult(Ref), SecTrustCopyExceptions(Ref);
int SecTrustCreateWithCertificates(Ref, Ref, Ref *), SecTrustSetAnchorCertificates(Ref, Ref);
int SecTrustSetNetworkFetchAllowed(Ref, unsigned char), SecTrustGetNetworkFetchAllowed(Ref, unsigned char *);
int SecTrustSetOCSPResponse(Ref, Ref), SecTrustCopyAnchorCertificates(Ref *);
int SecTrustSettingsCopyCertificates(unsigned, Ref *), SecTrustSettingsCopyTrustSettings(Ref, unsigned, Ref *), SecItemCopyMatching(Ref, Ref *);
Ref SecCertificateCopyData(Ref), CFArrayGetValueAtIndex(Ref, long);
Ref CFDictionaryCreate(Ref, const Ref *, const Ref *, long, const void *, const void *);
unsigned char CFEqual(Ref, Ref);
extern const char kCFTypeDictionaryKeyCallBacks[], kCFTypeDictionaryValueCallBacks[];
extern Ref kSecClass, kSecClassCertificate, kSecMatchLimit, kSecMatchLimitAll;
_Bool SecTrustEvaluateWithError(Ref, Ref *), SecTrustSetExceptions(Ref, Ref);
int SecTrustEvaluateAsyncWithError(Ref, void *, void (^)(Ref, _Bool, Ref));
void *dispatch_queue_create(const char *, void *), *dispatch_semaphore_create(long);
long dispatch_semaphore_signal(void *), dispatch_semaphore_wait(void *, unsigned long);
static Ref file(const char *path) {
    static unsigned char bytes[65536];
    void *f = fopen(path, "r");
    long n = fread(bytes, 1, sizeof bytes, f);
    fclose(f);
    return CFDataCreate(0, bytes, n);
}
static Ref certificate(const char *path) { return SecCertificateCreateWithData(0, file(path)); }
/* anchor, flags, "ssl" or "basic", a response or "-", then the chain */
int main(int argc, char **argv) {
    if (argc == 3) { /* what the user trusts here beyond the machine */
        Ref mine = certificate(argv[2]), all = 0, settings = 0, found = 0;
        Ref keys[] = {kSecClass, kSecMatchLimit}, values[] = {kSecClassCertificate, kSecMatchLimitAll};
        Ref query = CFDictionaryCreate(0, keys, values, 2, kCFTypeDictionaryKeyCallBacks, kCFTypeDictionaryValueCallBacks);
        printf("user %d %ld", SecTrustSettingsCopyCertificates(0, &all), all ? CFArrayGetCount(all) : -1);
        printf(" settings %d %ld", SecTrustSettingsCopyTrustSettings(mine, 0, &settings), settings ? CFArrayGetCount(settings) : -1);
        printf(" system %d", SecTrustSettingsCopyTrustSettings(mine, 2, &settings));
        int seen = 0;
        for (long i = 0; !SecItemCopyMatching(query, &found) && i < CFArrayGetCount(found); i++)
            seen += CFEqual(SecCertificateCopyData(CFArrayGetValueAtIndex(found, i)), SecCertificateCopyData(mine));
        printf(" found %d", seen);
        printf(" machine %d", !SecTrustSettingsCopyCertificates(2, &all) && CFArrayGetCount(all) > 1);
        return 0;
    }
    if (argc == 1) {
        Ref anchors = 0;
        printf("anchors %d %d", SecTrustCopyAnchorCertificates(&anchors), CFArrayGetCount(anchors) > 0);
        return 0;
    }
    Ref chain[8], policies[2], trust = 0, anchor = certificate(argv[1]), error = 0;
    int n = 0, flags = atoi(argv[2]);
    for (int i = 5; i < argc; i++) chain[n++] = certificate(argv[i]);
    policies[0] = strcmp(argv[3], "ssl") ? SecPolicyCreateBasicX509() : SecPolicyCreateSSL(1, 0);
    policies[1] = SecPolicyCreateRevocation(flags);
    SecTrustCreateWithCertificates(CFArrayCreate(0, chain, n, kCFTypeArrayCallBacks),
                                   CFArrayCreate(0, policies, flags ? 2 : 1, kCFTypeArrayCallBacks), &trust);
    SecTrustSetAnchorCertificates(trust, CFArrayCreate(0, &anchor, 1, kCFTypeArrayCallBacks));
    if (strcmp(argv[4], "-")) SecTrustSetOCSPResponse(trust, file(argv[4]));
    unsigned char fetches = 9;
    SecTrustGetNetworkFetchAllowed(trust, &fetches);
    printf("%d %d", !SecTrustCopyResult(trust), fetches);
    _Bool trusted = SecTrustEvaluateWithError(trust, &error);
    Ref result = SecTrustCopyResult(trust), checked = CFDictionaryGetValue(result, kSecTrustRevocationChecked);
    Ref until = CFDictionaryGetValue(result, kSecTrustRevocationValidUntilDate);
    int value = 0;
    CFNumberGetValue(CFDictionaryGetValue(result, kSecTrustResultValue), 3, &value);
    printf(" %d %ld %d %s %s", trusted, error ? CFErrorGetCode(error) : 0, value,
           !checked ? "unasked" : checked == kCFBooleanTrue ? "checked" : "unknown",
           until && CFDateGetAbsoluteTime(until) > CFAbsoluteTimeGetCurrent() ? "until" : "-");
    void *done = dispatch_semaphore_create(0);
    __block int same = 0;
    SecTrustEvaluateAsyncWithError(trust, dispatch_queue_create("trust", 0), ^(Ref t, _Bool again, Ref e) {
        same = t == trust && again == trusted && !e == trusted;
        dispatch_semaphore_signal(done);
    });
    dispatch_semaphore_wait(done, ~0ul);
    int accepted = SecTrustSetExceptions(trust, SecTrustCopyExceptions(trust)) && SecTrustEvaluateWithError(trust, 0);
    printf(" %d %d", same, accepted);
    return 0;
}
"""
CONFIG = """
[ca]
default_ca = here
[here]
database = {tmp}/index
serial = {tmp}/serial
crlnumber = {tmp}/crlnumber
new_certs_dir = {tmp}
default_md = sha256
default_days = 30
default_crl_days = 7
policy = any
unique_subject = no
copy_extensions = none
[any]
commonName = supplied
[root]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign,digitalSignature
subjectKeyIdentifier = hash
[middle]
basicConstraints = critical,CA:TRUE
keyUsage = critical,keyCertSign,cRLSign,digitalSignature
subjectKeyIdentifier = hash
authorityKeyIdentifier = keyid
[by_ocsp]
authorityKeyIdentifier = keyid
authorityInfoAccess = OCSP;URI:http://127.0.0.1:{port}/ocsp
[by_list]
authorityKeyIdentifier = keyid
crlDistributionPoints = URI:http://127.0.0.1:{port}/list
[silent]
authorityKeyIdentifier = keyid
authorityInfoAccess = OCSP;URI:http://127.0.0.1:{port}/nobody
[forgotten]
authorityKeyIdentifier = keyid
authorityInfoAccess = caIssuers;URI:http://127.0.0.1:{port}/middle.der
"""


class Authority(http.server.BaseHTTPRequestHandler):
    tmp = None
    asked = []

    def do_GET(self):
        self.asked.append(self.path.split("/")[1])
        body = None
        if self.path.startswith("/ocsp/"):
            request = base64.b64decode(urllib.parse.unquote(self.path[len("/ocsp/"):]), validate=True)
            body = answer(self.tmp, request)
        elif self.path == "/list":
            body = (self.tmp / "list.der").read_bytes()
        elif self.path == "/middle.der":
            body = (self.tmp / "middle.der").read_bytes()
        self.send_response(200 if body else 404)
        self.send_header("Content-Length", str(len(body or b"")))
        self.end_headers()
        self.wfile.write(body or b"")

    def log_message(self, *arguments):
        pass


def openssl(*arguments, **options):
    return subprocess.run(["openssl", *map(str, arguments)], check=True, capture_output=True, **options).stdout


def answer(tmp, request):
    asked, given = tmp / "request.der", tmp / "response.der"
    asked.write_bytes(request)
    openssl("ocsp", "-index", tmp / "index", "-CA", tmp / "root.pem", "-rsigner", tmp / "root.pem", "-rkey", tmp / "root.key",
            "-reqin", asked, "-respout", given, "-ndays", "2")
    return given.read_bytes()


def issue(tmp, name, section, issuer="root"):
    openssl("req", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-subj", f"/CN={name}", "-keyout", tmp / f"{name}.key",
            "-out", tmp / f"{name}.csr")
    openssl("ca", "-batch", "-notext", "-config", tmp / "config", "-extensions", section, "-cert", tmp / f"{issuer}.pem",
            "-keyfile", tmp / f"{issuer}.key", "-in", tmp / f"{name}.csr", "-out", tmp / f"{name}.pem")
    openssl("x509", "-in", tmp / f"{name}.pem", "-outform", "DER", "-out", tmp / f"{name}.der")


def main():
    mrun, cc, ld, sdk = sys.argv[1], sys.argv[2].split(), sys.argv[3].split(), sys.argv[4]
    if not shutil.which("openssl"):
        print("certificate revocation: skipped, no openssl command here")
        return
    with tempfile.TemporaryDirectory() as tmp:
        tmp = Path(tmp)
        Authority.tmp = tmp
        server = http.server.ThreadingHTTPServer(("127.0.0.1", 0), Authority)
        threading.Thread(target=server.serve_forever, daemon=True).start()
        (tmp / "config").write_text(CONFIG.format(tmp=tmp, port=server.server_port))
        (tmp / "index").write_text("")
        (tmp / "serial").write_text("1000\n")
        (tmp / "crlnumber").write_text("01\n")
        openssl("req", "-x509", "-newkey", "ec", "-pkeyopt", "ec_paramgen_curve:P-256", "-nodes", "-days", "30", "-subj", "/CN=root",
                "-config", tmp / "config", "-extensions", "root", "-keyout", tmp / "root.key", "-out", tmp / "root.pem")
        openssl("x509", "-in", tmp / "root.pem", "-outform", "DER", "-out", tmp / "root.der")
        for name, section in (("good", "by_ocsp"), ("bad", "by_ocsp"), ("listed_good", "by_list"), ("listed_bad", "by_list"),
                              ("quiet", "silent"), ("middle", "middle")):
            issue(tmp, name, section)
        issue(tmp, "orphan", "forgotten", "middle")
        for name in ("bad", "listed_bad"):
            openssl("ca", "-config", tmp / "config", "-cert", tmp / "root.pem", "-keyfile", tmp / "root.key", "-revoke", tmp / f"{name}.pem")
        openssl("ca", "-gencrl", "-config", tmp / "config", "-cert", tmp / "root.pem", "-keyfile", tmp / "root.key", "-out", tmp / "list.pem")
        openssl("crl", "-in", tmp / "list.pem", "-outform", "DER", "-out", tmp / "list.der")
        for name in ("good", "bad"):
            openssl("ocsp", "-issuer", tmp / "root.pem", "-cert", tmp / f"{name}.pem", "-no_nonce", "-reqout", tmp / f"{name}.request")
            (tmp / f"{name}.response").write_bytes(answer(tmp, (tmp / f"{name}.request").read_bytes()))

        (tmp / "main.c").write_text(MAIN)
        subprocess.run([*cc, "-target", "x86_64-apple-macos11", "-fblocks", "-O1", "-w", "-c", "-o", tmp / "main.o", tmp / "main.c"], check=True)
        subprocess.run([*ld, "-arch", "x86_64", "-platform_version", "macos", "11.0", "11.0", "-e", "_main", "-L", sdk, "-lSystem",
                        "-undefined", "dynamic_lookup",
                        "-o", tmp / "main", tmp / "main.o"], check=True)

        def run(*arguments, **environment):
            return subprocess.run([mrun, tmp / "main", *map(str, arguments)], capture_output=True, text=True, timeout=60,
                                  env={**os.environ, **environment})

        # no result before; may fetch; trusted, error, result, revocation; the same on a queue; accepted with an exception
        either, needed, offline, prefer_list = 3, 8, 16, 4
        for flags, policy, response, chain, expected, asked in (
                (either, "basic", None, "good", "1 0 1 0 4 checked until 1 1", ["ocsp"]),
                (either, "basic", None, "bad", "1 0 0 -67820 6 unasked - 1 0", ["ocsp"]),
                (either | prefer_list, "basic", None, "listed_good", "1 0 1 0 4 checked until 1 1", ["list"]),
                (either, "basic", None, "listed_bad", "1 0 0 -67820 6 unasked - 1 0", ["list"]),
                (either, "basic", None, "quiet", "1 0 1 0 4 unknown - 1 1", ["nobody"]),
                (either | needed, "basic", None, "quiet", "1 0 0 -67635 5 unknown - 1 1", ["nobody"]),
                (either | offline, "basic", None, "bad", "1 0 1 0 4 unknown - 1 1", []),
                (0, "basic", None, "bad", "1 0 1 0 4 unasked - 1 1", []),
                (0, "basic", "bad", "bad", "1 0 0 -67820 6 unasked - 1 0", []),
                (either | needed, "basic", "good", "good", "1 0 1 0 4 checked until 1 1", []),
                (0, "basic", "good", "bad", "1 0 1 0 4 unknown - 1 1", []),
                (0, "basic", None, "orphan", "1 0 0 -67843 5 unasked - 1 1", []),
                (0, "ssl", None, "orphan", "1 1 1 0 4 unasked - 1 1", ["middle.der"])):
            Authority.asked.clear()
            p = run(tmp / "root.der", flags, policy, tmp / f"{response}.response" if response else "-", tmp / f"{chain}.der")
            if p.returncode or p.stdout != expected or Authority.asked != asked:
                sys.exit(f"certificate revocation: {chain} with {flags} {policy} {response}: got {p.stdout!r} after {Authority.asked}, "
                         f"expected {expected!r} after {asked}, exit {p.returncode}\n{p.stderr}")
        if Path("/etc/ssl/certs/ca-certificates.crt").exists():
            if run().stdout != "anchors 0 1":
                sys.exit("certificate revocation: no anchors")
            p = run("trust", tmp / "root.der", SSL_CERT_FILE=str(tmp / "root.pem"), HOME=str(tmp))
            if p.stdout != "user 0 1 settings 0 0 system -25300 found 1 machine 1":
                sys.exit(f"certificate revocation: what the user trusts: {p.stdout!r}\n{p.stderr}")
        server.shutdown()
    print("certificate revocation: ok")


main()
