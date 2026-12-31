/* Shared by the parts of URL loading: NSURLSession.m (the session),
 * NSURLSessionTask.m (what its tasks have in common), NSURLSessionDataTask.m
 * and NSURLSessionWebSocketTask.m (the kinds of tasks), NSURLRequest.m,
 * NSURLResponse.m and NSHTTPCookie.m. */
#import <Foundation/Foundation.h>
#import "FoundationInternal.h"
#include "bn_http.h"
#include <objc/runtime.h>

/* The value of a header, or the header itself, its name matched without
 * regard to case (NSURLRequest.m). */
NSString *BNHeaderValue(NSDictionary *h, NSString *name);
NSString *BNHeaderKey(NSDictionary *h, NSString *name);

NSString *BNMIMETypeForExtension(NSString *ext); /* NSURLResponse.m */
NSError *BNURLError(NSInteger code, NSURL *url, NSString *detail);
NSURLSessionTaskTransactionMetrics *BNTransactionMetrics(NSURLRequest *req, NSURLResponse *resp, NSDate *start, const bn_http_result *r); /* NSURLSessionTask.m */
NSString *BNDefaultUserAgent(void); /* NSURLSessionDataTask.m */

/* Programs give infinity or distantFuture for "no limit": times of a century
 * or more never come, and nanoseconds could not count them. */
static const NSTimeInterval BNNever = 3e9;
static inline dispatch_time_t BNTimeAfter(NSTimeInterval seconds) {
    if (!(seconds < BNNever)) return DISPATCH_TIME_FOREVER;
    return dispatch_time(DISPATCH_TIME_NOW, seconds > 0 ? (int64_t)(seconds * NSEC_PER_SEC) : 0);
}

@interface NSURLSession () {
@public
    NSURLSessionConfiguration *_configuration;
    BOOL _usesRegisteredProtocols; /* as the shared session and NSURLConnection do */
}
- (void)_bn_onDelegateQueue:(void (^)(void))block;
- (void)_bn_taskFinished:(NSURLSessionTask *)task;
- (id)_bn_delegate;
/* Starts tasks in the order they were resumed. */
- (void)_bn_start:(void (^)(void))block;
/* A connection to a host (as _bn_host names it) for a task: ready is
 * called at once when the host has fewer than the configuration allows, and
 * otherwise when another task has given one back. It is told NO when the
 * task was cancelled, or its time ran out, first. */
- (void)_bn_connect:(NSURLSessionTask *)task to:(NSString *)host ready:(void (^)(BOOL connected))ready;
- (void)_bn_disconnect:(NSString *)host;
- (void)_bn_stopWaiting:(NSURLSessionTask *)task;
/* HTTP/2 and later carry any number of requests, so nothing waits. */
- (void)_bn_host:(NSString *)host sharesConnections:(BOOL)shares;
@end
/* Runs a block on a thread of its own: a transfer waits for the network and
 * for its delegate, and the workers all of a program's queues share must not
 * wait with it. Zero, or why no thread could be had. */
int BNOnOwnThread(void (^block)(void)); /* NSURLSessionTask.m */

/* A program's own protocol loading a task's request (NSURLProtocol.m). */
typedef enum {
    BNProtocolResponse, BNProtocolData, BNProtocolRedirected, BNProtocolChallenged, BNProtocolFinished, BNProtocolFailed,
    BNProtocolTimedOut
} BNProtocolEventKind;
@interface BNProtocolEvent : NSObject {
@public
    BNProtocolEventKind kind;
    id object;
    NSURLResponse *response;
}
@end
@interface BNProtocolRun : NSObject <NSURLProtocolClient>
- (instancetype)initWithClass:(Class)c task:(NSURLSessionTask *)task;
- (void)start;
- (void)stop;
- (void)interrupt;
/* The next thing the protocol said; nil once interrupted. */
- (BNProtocolEvent *)nextWithin:(NSTimeInterval)seconds;
- (void)answer:(NSURLAuthenticationChallenge *)challenge disposition:(NSURLSessionAuthChallengeDisposition)disposition
    credential:(NSURLCredential *)credential;
@end
Class BNProtocolClassFor(NSURLSession *session, NSURLSessionTask *task);
BOOL BNRegisteredProtocolHandles(NSURLRequest *request);
@interface NSURLRequest (BNProtocolProperties)
- (id)_bn_protocolProperty:(NSString *)key;
@end
@interface NSMutableURLRequest (BNProtocolProperties)
- (void)_bn_setProtocolProperty:(id)value forKey:(NSString *)key;
@end

typedef void (^BNDataCompletion)(NSData *, NSURLResponse *, NSError *);
typedef void (^BNDownloadCompletion)(NSURL *, NSURLResponse *, NSError *);

@interface NSURLSessionTask () {
@public
    __weak NSURLSession *_session;
    NSURLSession *_sessionWhileRunning;
    NSUInteger _identifier;
    NSURLRequest *_originalRequest, *_currentRequest;
    NSURLResponse *_response;
    id<NSURLSessionTaskDelegate> _delegate;
    NSProgress *_progress;
    NSString *_taskDescription;
    NSDate *_earliestBeginDate;
    BOOL _awaitingDate; /* started, but not before _earliestBeginDate */
    int64_t _clientSend, _clientReceive, _sent, _received, _expectedSend, _expectedReceive;
    NSURLSessionTaskState _state;
    NSError *_error;
    float _priority;
    BOOL _incremental, _started;
    volatile int _cancelled;
    NSDate *_deadline; /* when the whole of it must be done */
    NSString *_connectedTo; /* the host whose connection it holds */
    Class _protocol; /* the program's own for the current request, or Nil */
    NSCondition *_asking; /* held by a transfer waiting for its delegate */
    BNProtocolRun *_protocolRun;
    NSURL *_uploadFile;
    NSData *_uploadData;
    BOOL _uploadStreamed;
    BNDataCompletion _dataCompletion;
    void (^_streamResponse)(NSURLResponse *);
    void (^_streamData)(NSData *);
    void (^_streamFinish)(NSURLResponse *, NSError *);
    void (^_streamCancel)(void);
    BNDownloadCompletion _downloadCompletion;
    NSMutableData *_collected;
    NSURLSessionTaskMetrics *_metrics;
}
- (instancetype)initWithBNSession:(NSURLSession *)s request:(NSURLRequest *)r;
/* Starts the work, once; this must not block. */
- (void)_bn_begin;
/* The work, on the task's own thread. */
- (void)_bn_run;
- (void)_bn_runOnOwnThread;
- (void)_bn_giveBackConnection;
/* The delegate to ask: the task's own, else the session's. */
- (id)_bn_delegateFor:(SEL)sel;
/* Asks the delegate, on its queue, and waits until the question's block is
 * called. NO when the task was cancelled, whether or not an answer came. */
- (BOOL)_bn_ask:(void (^)(dispatch_block_t answered))question;
/* The outcome, from a worker thread. */
- (void)_bn_finishWithData:(NSData *)data location:(NSURL *)location error:(NSError *)error;
@end
@interface NSURLSessionWebSocketTask ()
- (instancetype)initWithBNSession:(NSURLSession *)s request:(NSURLRequest *)r protocols:(NSArray *)protocols;
@end

@interface NSURLSessionTaskTransactionMetrics () {
@public
    NSURLRequest *_request;
    NSURLResponse *_response;
    NSDate *_fetchStart, *_lookupStart, *_lookupEnd, *_connectStart, *_tlsStart, *_tlsEnd, *_connectEnd, *_requestStart,
        *_requestEnd, *_responseStart, *_responseEnd;
    NSString *_protocolName, *_localAddress, *_remoteAddress;
    NSNumber *_localPort, *_remotePort, *_tlsVersion, *_tlsCipher;
    int64_t _headerSent, _bodySent, _headerReceived, _bodyReceived;
}
@end

@interface NSURLSessionTaskMetrics () {
@public
    NSMutableArray<NSURLSessionTaskTransactionMetrics *> *_transactions;
    NSUInteger _redirects;
}
@end
