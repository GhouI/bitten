// std::filesystem's library half: taking paths apart, walking directories,
// and the operations on files, through error codes and through exceptions.
#include "filesystem.h"
#include "fstream.h"
#include "mutex.h"
extern "C" int mkdir(const char *, unsigned short);
extern "C" char *mkdtemp(char *);

#define CHECK(...) do { if (!(__VA_ARGS__)) { printf("FAIL %s:%d: %s\n", __FILE__, __LINE__, #__VA_ARGS__); exit(1); } } while (0)
using namespace std;
using namespace std::filesystem;

static bool is(const path &p, const char *s) { return p.native().compare(s) == 0; }
static string elements(const char *s) {
    path p(s);
    string forwards, backwards;
    for (path::iterator i = p.begin(), e = p.end(); !(i == e); ++i) forwards += string("[") + (*i).native() + "]";
    for (path::iterator i = p.end(), b = p.begin(); !(i == b);) backwards = string("[") + (*--i).native() + "]" + backwards;
    CHECK(forwards == backwards);
    return forwards;
}
static void paths() {
    CHECK(elements("/a//b/").compare("[/][a][b][]") == 0 && elements("a").compare("[a]") == 0 && elements("///").compare("[/]") == 0 &&
          elements("../x").compare("[..][x]") == 0 && elements("").compare("") == 0);
    struct { const char *p, *parent, *name, *stem, *ext, *rel; } cases[] = {
        {"/usr/lib/a.tar.gz", "/usr/lib", "a.tar.gz", "a.tar", ".gz", "usr/lib/a.tar.gz"},
        {"/a", "/", "a", "a", "", "a"}, {"a", "", "a", "a", "", "a"}, {"/", "/", "", "", "", ""},
        {"a/b/", "a/b", "", "", "", "a/b/"}, {".profile", "", ".profile", ".profile", "", ".profile"},
        {"x/..", "x", "..", "..", "", "x/.."}, {"//a//b", "//a", "b", "b", "", "a//b"}, {"f.", "", "f.", "f", ".", "f."},
    };
    for (auto &c : cases) {
        path p(c.p);
        CHECK(is(p.parent_path(), c.parent) && is(p.filename(), c.name) && is(p.stem(), c.stem) && is(p.extension(), c.ext) &&
              is(p.relative_path(), c.rel));
    }
    path image("dir/image.png");
    CHECK(is(image.replace_extension("jpg"), "dir/image.jpg") && is(image.replace_extension(), "dir/image"));
    CHECK(is(path("a") / "b", "a/b") && is(path("a/") / "b", "a/b") && is(path("a") / "/b", "/b"));

    const char *normal[][2] = {{"a/./b/..", "a/"}, {"a/..", "."}, {"/..", "/"}, {"../a/..", ".."}, {"a//b", "a/b"}, {"./a", "a"},
                               {"a/.", "a/"}, {"/a/../b", "/b"}, {"../..", "../.."}, {"", ""}, {"./", "."}, {"/a/..", "/"}};
    for (auto &c : normal) CHECK(is(path(c[0]).lexically_normal(), c[1]));
    CHECK(is(path("/a/d").lexically_relative("/a/b/c"), "../../d") && is(path("/a/b/c").lexically_relative("/a"), "b/c") &&
          is(path("a").lexically_relative("a"), ".") && is(path("a").lexically_relative("/a"), ""));
    CHECK(!path("a//b").compare("a/b") && path("a/b").compare("a.b") < 0 && path("/a").compare("a") > 0 && path("a").compare("a/b") < 0);
    CHECK(hash_value(path("a//b")) == hash_value(path("a/b")) && hash_value(path("ab")) != hash_value(path("a/b")));
}

static void write(const path &p, const char *text) {
    FILE *f = fopen(p.c_str(), "w");
    CHECK(f && fputs(text, f) >= 0);
    fclose(f);
}
static int count(const path &p, directory_options o, int *deepest) {
    int n = 0;
    *deepest = 0;
    for (recursive_directory_iterator i(p, o, nullptr); i; i.__increment()) {
        n++;
        *deepest = max(*deepest, i.depth());
    }
    return n;
}

static void files(const path &root) {
    error_code e;
    path tree = root / "tree";
    CHECK(__create_directories(tree / "x/y") && !__create_directories(tree / "x/y") && !__create_directory(tree));
    write(tree / "one", "one");
    write(tree / "x/two", "two2");
    __create_symlink("one", tree / "link");
    CHECK(__status(tree / "link").type() == file_type::regular && __symlink_status(tree / "link").type() == file_type::symlink);
    CHECK(__status(tree / "none", &e).type() == file_type::not_found && e.value() == ENOENT);
    CHECK(is(__read_symlink(tree / "link"), "one") && __equivalent(tree / "link", tree / "one") && !__equivalent(tree / "x", tree / "one"));

    int seen = 0, links = 0, deepest;
    for (directory_iterator i(tree, nullptr); i; i.__increment()) {
        seen++;
        links += (*i).cached_type() == file_type::symlink;
        CHECK(is((*i).path().parent_path(), tree.c_str()));
    }
    CHECK(seen == 3 && links == 1);
    CHECK(count(tree, directory_options::none, &deepest) == 5 && deepest == 1);
    recursive_directory_iterator flat(tree, directory_options::none, nullptr);
    for (seen = 0; flat; flat.__increment()) {
        flat.disable_recursion_pending();
        seen++;
    }
    CHECK(seen == 3);
    CHECK(__fs_is_empty(tree / "x/y") && !__fs_is_empty(tree) && !directory_iterator(tree / "x/y", &e) && !e);
    directory_entry one((tree / "one").c_str());
    CHECK(one.cached_size() == 3 && one.cached_type() == file_type::regular);

    CHECK(__file_size(tree / "x/two") == 4 && __file_size(tree, &e) == (uintmax_t)-1 && e.value() == EISDIR);
    __create_hard_link(tree / "one", root / "hard");
    CHECK(__hard_link_count(root / "hard") == 2);
    __resize_file(root / "hard", 1);
    CHECK(__file_size(tree / "one") == 1);
    __permissions(tree / "one", perms(0600), perm_options::replace);
    __permissions(tree / "one", perms(0011), perm_options::add);
    __permissions(tree / "one", perms(0200), perm_options::remove);
    CHECK((unsigned)__status(tree / "one").permissions() == 0411);
    __permissions(tree / "one", perms(0644), perm_options::replace);
    file_time_type t(_FilesystemClock::duration((__int128)1000000000 * 1000000000 + 5000));
    __last_write_time(tree / "one", t);
    CHECK(__last_write_time(tree / "one").time_since_epoch().count() == t.time_since_epoch().count());
    CHECK(__last_write_time(tree / "x/two").time_since_epoch().count() <= _FilesystemClock::now().time_since_epoch().count());

    CHECK(__copy_file(tree / "x/two", root / "copy", copy_options::none) && __file_size(root / "copy") == 4);
    CHECK(!__copy_file(tree / "one", root / "copy", copy_options::none, &e) && e.value() == EEXIST);
    CHECK(!__copy_file(tree / "one", root / "copy", copy_options::skip_existing, &e) && !e);
    CHECK(!__copy_file(tree / "one", root / "copy", copy_options::update_existing, &e) && !e);
    CHECK(__copy_file(tree / "one", root / "copy", copy_options::overwrite_existing, &e) && __file_size(root / "copy") == 1);
    __copy(tree, root / "all", copy_options((int)copy_options::recursive | (int)copy_options::copy_symlinks));
    CHECK(count(root / "all", directory_options::none, &deepest) == 5 && __file_size(root / "all/x/two") == 4 &&
          __symlink_status(root / "all/link").type() == file_type::symlink);
    __copy(tree, root / "top", copy_options::none);
    CHECK(count(root / "top", directory_options::none, &deepest) == 2 && deepest == 0);
    __copy(tree, root / "all", copy_options::recursive, &e);
    CHECK(e.value() == EEXIST);

    CHECK(is(__canonical(root / "all/x/../link").filename(), "one"));
    CHECK(is(__weakly_canonical(tree / "x/no/../new"), (__canonical(tree) / "x/new").c_str()));
    path before = __current_path();
    __current_path(root);
    CHECK(__equivalent(__current_path(), root) && __equivalent(__absolute("tree"), tree) && is(__absolute("/q"), "/q"));
    __current_path(before);
    __rename(root / "copy", root / "moved");
    CHECK(__remove(root / "moved") && !__remove(root / "moved") && !__remove(tree, &e) && e.value() == ENOTEMPTY);
    CHECK(__remove_all(root / "all") == 6 && __remove_all(root / "all") == 0 && __status(tree / "one").type() == file_type::regular);
    space_info s = __space(root);
    CHECK(s.capacity >= s.free && s.free >= s.available && s.capacity);
    CHECK(__status(__temp_directory_path()).type() == file_type::directory);
}

static void errors(const path &root) {
    path missing = root / "missing", other = root / "other";
    try {
        __file_size(missing);
        CHECK(!"thrown");
    } catch (const filesystem_error &x) {
        filesystem_error copy = x;
        string want = string("filesystem error: in file_size: No such file or directory [\"") + missing.native() + "\"]";
        CHECK(want.compare(copy.what()) == 0 && is(copy.path1(), missing.c_str()) && copy.path2().empty() && x.code().value() == ENOENT);
    }
    try {
        __rename(missing, other);
        CHECK(!"thrown");
    } catch (const system_error &x) {
        const filesystem_error *f = dynamic_cast<const filesystem_error *>(&x);
        CHECK(f && is(f->path2(), other.c_str()) && f->code().category() == generic_category());
    }
    try {
        directory_iterator i(missing, nullptr);
        CHECK(!"thrown");
    } catch (const filesystem_error &) {}
    error_code e;
    CHECK(!directory_iterator(missing, &e) && e.value() == ENOENT);
    CHECK(!recursive_directory_iterator(missing, directory_options::none, &e) && e.value() == ENOENT);
    CHECK(!__create_directory(missing / "deep", &e) && e.value() == ENOENT);
}

namespace std {
inline namespace __1 {
class recursive_timed_mutex {
    long space[(sizeof(mutex) + sizeof(condition_variable)) / 8 + 2];
public:
    recursive_timed_mutex();
    ~recursive_timed_mutex();
    void lock();
    bool try_lock() noexcept;
    void unlock() noexcept;
};
}
}
static recursive_timed_mutex guard;
static void *try_it(void *) { return (void *)(long)(guard.try_lock() ? 1 : 2); }
static long elsewhere() {
    pthread_t t;
    void *r;
    CHECK(!pthread_create(&t, nullptr, try_it, nullptr) && !pthread_join(t, &r));
    return (long)r;
}
static void locks() {
    guard.lock();
    CHECK(guard.try_lock());
    guard.unlock();
    CHECK(elsewhere() == 2);
    guard.unlock();
    CHECK(elsewhere() == 1);
}

extern "C" int main() {
    paths();
    char dir[] = "/tmp/bitten-fs-XXXXXX";
    CHECK(mkdtemp(dir));
    files(dir);
    errors(dir);
    CHECK(__remove_all(dir) > 5);
    locks();
    printf("lib filesystem ok\n");
    return 0;
}
