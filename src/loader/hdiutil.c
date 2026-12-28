/* hdiutil, for programs that ask which disk images are attached (`mrun
 * --hdiutil`; exec of /usr/bin/hdiutil comes here, see
 * src/libsystem/proc.c). bitten unpacks images rather than mounting them,
 * so there are never any, and nothing can be attached. */
#include <stdio.h>
#include <string.h>

int dx_hdiutil_main(int argc, char **argv) {
    int plist = 0;
    for (int i = 1; i < argc; i++) plist |= !strcmp(argv[i], "-plist");
    if (argc && !strcmp(argv[0], "info")) {
        puts(!plist ? "framework       : 0"
                    : "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n"
                      "<!DOCTYPE plist PUBLIC \"-//Apple//DTD PLIST 1.0//EN\" \"http://www.apple.com/DTDs/PropertyList-1.0.dtd\">\n"
                      "<plist version=\"1.0\">\n<dict>\n\t<key>framework</key>\n\t<string>0</string>\n"
                      "\t<key>images</key>\n\t<array/>\n</dict>\n</plist>");
        return 0;
    }
    fprintf(stderr, "hdiutil: %s: there are no disk images in bitten\n", argc ? argv[0] : "no verb");
    return 1;
}
