/* NSURLSessionConfiguration. */
#import "FoundationInternal.h"

@implementation NSURLSessionConfiguration {
    NSString *_identifier;
}
@synthesize requestCachePolicy = _requestCachePolicy, timeoutIntervalForRequest = _timeoutIntervalForRequest,
            timeoutIntervalForResource = _timeoutIntervalForResource, networkServiceType = _networkServiceType,
            allowsCellularAccess = _allowsCellularAccess, allowsExpensiveNetworkAccess = _allowsExpensiveNetworkAccess,
            allowsConstrainedNetworkAccess = _allowsConstrainedNetworkAccess,
            requiresDNSSECValidation = _requiresDNSSECValidation, waitsForConnectivity = _waitsForConnectivity,
            discretionary = _discretionary, sharedContainerIdentifier = _sharedContainerIdentifier,
            sessionSendsLaunchEvents = _sessionSendsLaunchEvents, connectionProxyDictionary = _connectionProxyDictionary,
            TLSMinimumSupportedProtocolVersion = _TLSMinimumSupportedProtocolVersion,
            TLSMaximumSupportedProtocolVersion = _TLSMaximumSupportedProtocolVersion,
            HTTPShouldUsePipelining = _HTTPShouldUsePipelining, HTTPShouldSetCookies = _HTTPShouldSetCookies,
            HTTPCookieAcceptPolicy = _HTTPCookieAcceptPolicy, HTTPAdditionalHeaders = _HTTPAdditionalHeaders,
            HTTPMaximumConnectionsPerHost = _HTTPMaximumConnectionsPerHost, HTTPCookieStorage = _HTTPCookieStorage,
            URLCredentialStorage = _URLCredentialStorage, URLCache = _URLCache,
            shouldUseExtendedBackgroundIdleMode = _shouldUseExtendedBackgroundIdleMode, protocolClasses = _protocolClasses,
            multipathServiceType = _multipathServiceType;
- (instancetype)init {
    if ((self = [super init])) {
        _timeoutIntervalForRequest = 60;
        _timeoutIntervalForResource = 7 * 24 * 3600;
        _allowsCellularAccess = _allowsExpensiveNetworkAccess = _allowsConstrainedNetworkAccess = YES;
        _HTTPShouldSetCookies = YES;
        _HTTPCookieAcceptPolicy = NSHTTPCookieAcceptPolicyOnlyFromMainDocumentDomain;
        _HTTPMaximumConnectionsPerHost = 6;
        _HTTPCookieStorage = [NSHTTPCookieStorage sharedHTTPCookieStorage];
        _URLCache = [NSURLCache sharedURLCache];
        _TLSMinimumSupportedProtocolVersion = tls_protocol_version_TLSv10;
        _TLSMaximumSupportedProtocolVersion = tls_protocol_version_TLSv13;
        _protocolClasses = @[];
    }
    return self;
}
+ (NSURLSessionConfiguration *)defaultSessionConfiguration { return [self new]; }
+ (NSURLSessionConfiguration *)ephemeralSessionConfiguration {
    NSURLSessionConfiguration *c = [self new];
    c->_HTTPCookieStorage = [NSHTTPCookieStorage new];
    c->_URLCache = [[NSURLCache alloc] initWithMemoryCapacity:4 << 20 diskCapacity:0 directoryURL:nil];
    return c;
}
+ (NSURLSessionConfiguration *)backgroundSessionConfigurationWithIdentifier:(NSString *)identifier {
    NSURLSessionConfiguration *c = [self new];
    c->_identifier = [identifier copy];
    return c;
}
- (NSString *)identifier { return _identifier; }
- (id)copyWithZone:(NSZone *)zone {
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration new];
    c->_identifier = _identifier;
    c->_requestCachePolicy = _requestCachePolicy;
    c->_timeoutIntervalForRequest = _timeoutIntervalForRequest;
    c->_timeoutIntervalForResource = _timeoutIntervalForResource;
    c->_networkServiceType = _networkServiceType;
    c->_allowsCellularAccess = _allowsCellularAccess;
    c->_allowsExpensiveNetworkAccess = _allowsExpensiveNetworkAccess;
    c->_allowsConstrainedNetworkAccess = _allowsConstrainedNetworkAccess;
    c->_requiresDNSSECValidation = _requiresDNSSECValidation;
    c->_waitsForConnectivity = _waitsForConnectivity;
    c->_discretionary = _discretionary;
    c->_sharedContainerIdentifier = _sharedContainerIdentifier;
    c->_connectionProxyDictionary = _connectionProxyDictionary;
    c->_TLSMinimumSupportedProtocolVersion = _TLSMinimumSupportedProtocolVersion;
    c->_TLSMaximumSupportedProtocolVersion = _TLSMaximumSupportedProtocolVersion;
    c->_HTTPShouldUsePipelining = _HTTPShouldUsePipelining;
    c->_HTTPShouldSetCookies = _HTTPShouldSetCookies;
    c->_HTTPCookieAcceptPolicy = _HTTPCookieAcceptPolicy;
    c->_HTTPAdditionalHeaders = _HTTPAdditionalHeaders;
    c->_HTTPMaximumConnectionsPerHost = _HTTPMaximumConnectionsPerHost;
    c->_HTTPCookieStorage = _HTTPCookieStorage;
    c->_URLCredentialStorage = _URLCredentialStorage;
    c->_URLCache = _URLCache;
    c->_protocolClasses = _protocolClasses;
    c->_multipathServiceType = _multipathServiceType;
    return c;
}
@end
