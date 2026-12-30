// URLs relative to another, made of paths and data, and taken apart.
#import <Foundation/Foundation.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/stat.h>
#include <unistd.h>

static int failures;
#define CHECK(c) do { if (!(c)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #c); failures++; } } while (0)
#define SAME(a, b) do { id x = (a), y = (b); if (x != y && ![x isEqual:y]) { printf("FAIL %s:%d: %s is %s\n", __FILE__, __LINE__, #a, [x description].UTF8String); failures++; } } while (0)

static NSURL *U(NSString *s) { return [NSURL URLWithString:s]; }

static void relative(void) {
    NSURL *base = U(@"https://user:pw@example.com:8080/a/b?old#x");
    NSURL *u = [NSURL URLWithString:@"c/../d%20e.txt?q=1#f" relativeToURL:base];
    SAME(u.baseURL, base);
    SAME(u.relativeString, @"c/../d%20e.txt?q=1#f");
    SAME(u.absoluteString, @"https://user:pw@example.com:8080/a/d%20e.txt?q=1#f");
    SAME(u.absoluteURL, U(@"https://user:pw@example.com:8080/a/d%20e.txt?q=1#f"));
    CHECK(u.absoluteURL.baseURL == nil && base.absoluteURL == base);
    CHECK(![u isEqual:u.absoluteURL] && [u isEqual:[NSURL URLWithString:@"c/../d%20e.txt?q=1#f" relativeToURL:base]]);
    SAME(u.relativePath, @"c/../d e.txt");
    SAME(u.path, @"/a/d e.txt");
    SAME(u.host, @"example.com");
    SAME(u.port, @8080);
    SAME(u.scheme, @"https");
    SAME(u.query, @"q=1");
    SAME(u.fragment, @"f");
    SAME(u.description, @"c/../d%20e.txt?q=1#f -- https://user:pw@example.com:8080/a/b?old#x");
    /* the query of an empty reference is its base's only once resolved */
    NSURL *same = [NSURL URLWithString:@"" relativeToURL:base];
    CHECK(same.query == nil);
    SAME(same.absoluteString, @"https://user:pw@example.com:8080/a/b?old");
    /* a whole URL needs no base */
    CHECK([NSURL URLWithString:@"mailto:a@b.c" relativeToURL:base].baseURL == nil);

    SAME(u.standardizedURL.relativeString, @"d%20e.txt?q=1#f");
    SAME(u.standardizedURL.baseURL, base);
    SAME(U(@"http://h/a/./b/../../../c/.").standardizedURL.absoluteString, @"http://h/c/");
    SAME([NSURL URLWithString:@"../x/../y" relativeToURL:base].standardizedURL.relativeString, @"../y");
    CHECK(U(@"mailto:a@b.c").standardizedURL == nil);

    /* what is made of one keeps the base */
    NSURL *dir = [NSURL URLWithString:@"one" relativeToURL:base];
    SAME([dir URLByAppendingPathComponent:@"two three"].relativeString, @"one/two%20three");
    SAME([dir URLByAppendingPathComponent:@"two" isDirectory:YES].absoluteString, @"https://user:pw@example.com:8080/a/one/two/");
    SAME([dir URLByAppendingPathExtension:@"txt"].baseURL, base);
    SAME([dir URLByAppendingPathExtension:@"txt"].relativeString, @"one.txt");
    SAME([[dir URLByAppendingPathExtension:@"txt"] URLByDeletingPathExtension], dir);
    SAME([dir URLByDeletingLastPathComponent].absoluteString, @"https://user:pw@example.com:8080/a/");
    SAME([[dir URLByDeletingLastPathComponent] URLByDeletingLastPathComponent].absoluteString, @"https://user:pw@example.com:8080/");
    SAME([U(@"http://h/a/b?q") URLByAppendingPathComponent:@"c"].absoluteString, @"http://h/a/b/c?q");
    SAME([U(@"http://h") URLByAppendingPathComponent:@"/c"].absoluteString, @"http://h/c");
    SAME([U(@"http://h/") URLByDeletingLastPathComponent].absoluteString, @"http://h/");

    NSData *archive = [NSKeyedArchiver archivedDataWithRootObject:u requiringSecureCoding:YES error:NULL];
    NSURL *back = [NSKeyedUnarchiver unarchivedObjectOfClass:[NSURL class] fromData:archive error:NULL];
    SAME(back, u);
    SAME(back.baseURL, base);
}

static void parts(void) {
    SAME(U(@"http://www.example.com/index.html?key1=value1#jumplink").resourceSpecifier, @"//www.example.com/index.html?key1=value1#jumplink");
    SAME(U(@"file:///file.txt").resourceSpecifier, @"/file.txt");
    SAME(U(@"mailto:a@b.c").resourceSpecifier, @"a@b.c");
    CHECK(U(@"http://h/a;b").parameterString == nil);
    SAME(U(@"http://h/a;b").path, @"/a;b");
    CHECK(U(@"http://h/a/?q").hasDirectoryPath && !U(@"http://h/a?q/").hasDirectoryPath);
    SAME(NSURLFileScheme, @"file");
    SAME([[NSURL alloc] initWithScheme:@"file" host:nil path:@"/a b"], U(@"file:///a%20b"));
    SAME([[NSURL alloc] initWithScheme:@"https" host:@"example.com" path:@"/index.html"], U(@"https://example.com/index.html"));

    NSURL *base = U(@"http://h/d/");
    NSData *data = [@"x/y" dataUsingEncoding:NSUTF8StringEncoding];
    NSURL *u = [NSURL URLWithDataRepresentation:data relativeToURL:base];
    SAME(u, [NSURL URLWithString:@"x/y" relativeToURL:base]);
    SAME(u.dataRepresentation, data);
    SAME([NSURL absoluteURLWithDataRepresentation:data relativeToURL:base], U(@"http://h/d/x/y"));
}

static void paths(void) {
    char dir[] = "/tmp/urlsXXXXXX";
    CHECK(mkdtemp(dir));
    NSString *home = [NSString stringWithUTF8String:dir];
    mkdir([home stringByAppendingPathComponent:@"in side"].fileSystemRepresentation, 0755);
    /* the disk says what is a directory, and what is not there is a file */
    CHECK([NSURL fileURLWithPath:home].hasDirectoryPath && ![NSURL fileURLWithPath:home isDirectory:NO].hasDirectoryPath);
    CHECK(![NSURL fileURLWithPath:[home stringByAppendingString:@"/none"]].hasDirectoryPath);
    NSURL *base = [NSURL fileURLWithPath:home isDirectory:YES];
    CHECK([base URLByAppendingPathComponent:@"in side"].hasDirectoryPath && ![base URLByAppendingPathComponent:@"in side" isDirectory:NO].hasDirectoryPath);
    NSURL *u = [NSURL fileURLWithPath:@"in side" relativeToURL:base];
    SAME(u.relativeString, @"in%20side/");
    SAME(u.baseURL, base);
    SAME(u.path, [home stringByAppendingPathComponent:@"in side"]);
    CHECK(u.isFileURL && [u checkResourceIsReachableAndReturnError:NULL]);
    CHECK([NSURL fileURLWithPath:@"/x" relativeToURL:base].baseURL == nil);
    SAME([NSURL fileURLWithPath:@"a:b" isDirectory:NO relativeToURL:base].path, [home stringByAppendingString:@"/a:b"]);
    /* a path with no root starts in the working directory */
    CHECK([[NSFileManager defaultManager] changeCurrentDirectoryPath:home]);
    NSURL *here = [NSURL fileURLWithPath:@"in side"];
    SAME(here.relativePath, @"in side");
    SAME(here.path.lastPathComponent, @"in side");
    CHECK(here.path.isAbsolutePath && here.baseURL.hasDirectoryPath && [here checkResourceIsReachableAndReturnError:NULL]);
    char buffer[1024];
    CHECK([here getFileSystemRepresentation:buffer maxLength:sizeof buffer] && buffer[0] == '/');
    [[NSFileManager defaultManager] removeItemAtPath:home error:NULL];
}

int main(void) {
    setvbuf(stdout, NULL, _IOLBF, 0);
    @autoreleasepool {
        relative();
        parts();
        paths();
    }
    if (failures) return 1;
    printf("urls: ok\n");
    return 0;
}
