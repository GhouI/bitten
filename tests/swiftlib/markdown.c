// Driver for markdown.swift.
#include "darwin.h"

long swl_markdown_all(void);

int main(void) {
    long bad = swl_markdown_all();
    CHECK(bad == 0);
    puts("swift markdown ok");
    return 0;
}
