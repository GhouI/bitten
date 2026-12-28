/* <filesystem>: taking paths apart, walking directories, and the operations
 * on files. */
#include "filesystem.h"
extern "C" {
#include <dirent.h>
#include <fcntl.h>
#include <sys/stat.h>
struct statvfs {
    unsigned long f_bsize, f_frsize;
    unsigned f_blocks, f_bfree, f_bavail, f_files, f_ffree, f_favail;
    unsigned long f_fsid, f_flag, f_namemax;
};
int statvfs(const char *, struct statvfs *);
}

namespace std {
inline namespace __1 {
inline namespace __fs {
namespace filesystem {

/* ---- paths ----
 * "/a//b/" has the elements "/", "a", "b" and "" (what follows a trailing
 * separator). Repeated separators count as one, and there are no root names. */
namespace {
enum : unsigned char { AT_ROOT = 3, AT_NAME = 4, AT_TRAILING = 5, AT_END = 6 };

string_view view(const path &p) { return p.native(); }
size_t skip_separators(string_view s, size_t i) {
    while (i < s.size() && s[i] == '/') i++;
    return i;
}
size_t skip_name(string_view s, size_t i) {
    while (i < s.size() && s[i] != '/') i++;
    return i;
}
/* Where the last element's name starts; the path's end after a separator. */
size_t last_name(string_view s) {
    size_t i = s.size();
    while (i && s[i - 1] != '/') i--;
    return i;
}
/* The dot that starts the extension of a file name, or the name's end. */
size_t extension_at(string_view name) {
    if (name == ".." || name == ".") return name.size();
    for (size_t i = name.size(); i > 1; i--)
        if (name[i - 1] == '.') return i - 1;
    return name.size();
}
}

constexpr char path::preferred_separator;

string_view path::__root_name() const { return {__pn_.data(), 0}; }
string_view path::__root_directory() const { return {__pn_.data(), !empty() && __pn_[0] == '/'}; }
string_view path::__root_path_raw() const { return __root_directory(); }
string_view path::__relative_path() const { return view(*this).substr(skip_separators(__pn_, 0)); }
string_view path::__parent_path() const {
    string_view s = __pn_;
    size_t root = skip_separators(s, 0);
    if (root == s.size()) return s.substr(0, root ? 1 : 0);
    size_t n = last_name(s);
    while (n > root && s[n - 1] == '/') n--;
    return s.substr(0, n <= root ? (root ? 1 : 0) : n);
}
string_view path::__filename() const { return view(*this).substr(last_name(__pn_)); }
string_view path::__stem() const {
    string_view name = __filename();
    return name.substr(0, extension_at(name));
}
string_view path::__extension() const {
    string_view name = __filename();
    return name.substr(extension_at(name));
}
path &path::replace_extension(const path &with) {
    __pn_.erase(__pn_.size() - __extension().size());
    if (with.empty()) return *this;
    if (with.__pn_[0] != '.') __pn_ += '.';
    __pn_.append(with.__pn_);
    return *this;
}
path &path::operator/=(const path &p) {
    if (p.is_absolute()) return *this = p;
    if (!__filename().empty()) __pn_ += '/';
    __pn_.append(p.__pn_);
    return *this;
}

void path::iterator::__show(const char *token, size_t n, unsigned char state) {
    __state_ = state;
    __entry_ = state == AT_END ? string_view() : string_view(token, n);
    __stashed_elem_ = state == AT_ROOT ? path("/") : state == AT_NAME ? path(__entry_) : path();
}
path::iterator &path::iterator::__increment() {
    string_view s = __path_ptr_->__pn_;
    size_t at = (size_t)(__entry_.data() - s.data()) + __entry_.size();
    size_t name = skip_separators(s, at);
    if (__state_ == AT_TRAILING || (at == s.size())) __show(nullptr, 0, AT_END);
    else if (name == s.size()) __show(s.data() + at, name - at, AT_TRAILING);
    else __show(s.data() + name, skip_name(s, name) - name, AT_NAME);
    return *this;
}
path::iterator &path::iterator::__decrement() {
    string_view s = __path_ptr_->__pn_;
    size_t root = skip_separators(s, 0);
    size_t at = __state_ == AT_END ? s.size() : (size_t)(__entry_.data() - s.data());
    if (__state_ == AT_END && at > root && s[at - 1] == '/') {
        size_t first = at;
        while (s[first - 1] == '/') first--;
        __show(s.data() + first, at - first, AT_TRAILING);
        return *this;
    }
    while (at > root && s[at - 1] == '/') at--;
    if (at <= root) {
        __show(s.data(), root, AT_ROOT);
        return *this;
    }
    size_t name = last_name(s.substr(0, at));
    __show(s.data() + name, at - name, AT_NAME);
    return *this;
}
path::iterator path::begin() const {
    iterator i;
    i.__path_ptr_ = this;
    size_t root = skip_separators(__pn_, 0);
    if (root) i.__show(__pn_.data(), root, AT_ROOT);
    else if (empty()) i.__show(nullptr, 0, AT_END);
    else i.__show(__pn_.data(), skip_name(__pn_, 0), AT_NAME);
    return i;
}
path::iterator path::end() const {
    iterator i;
    i.__path_ptr_ = this;
    i.__show(nullptr, 0, AT_END);
    return i;
}

int path::__compare(string_view other) const {
    path o(other);
    iterator a = begin(), b = o.begin(), a_end = end(), b_end = o.end();
    bool a_rooted = is_absolute(), b_rooted = o.is_absolute();
    if (a_rooted != b_rooted) return a_rooted ? 1 : -1;
    for (; !(a == a_end) && !(b == b_end); ++a, ++b)
        if (int c = (*a).__pn_.compare((*b).c_str())) return c < 0 ? -1 : 1;
    return a == a_end ? (b == b_end ? 0 : -1) : 1;
}
size_t hash_value(const path &p) noexcept {
    size_t h = 14695981039346656037ul;
    for (path::iterator i = p.begin(), e = p.end(); !(i == e); ++i) {
        for (char c : (*i).native()) h = (h ^ (unsigned char)c) * 1099511628211ul;
        h = (h ^ '/') * 1099511628211ul;
    }
    return h;
}

path path::lexically_normal() const {
    if (empty()) return *this;
    const bool rooted = is_absolute();
    string out(rooted ? "/" : "");
    size_t names = 0; /* that a ".." can take back */
    bool trailing = false;
    for (iterator i = begin(), e = end(); !(i == e); ++i) {
        if (i.__state_ == AT_ROOT) continue;
        const string &name = (*i).__pn_;
        const bool up = name.compare("..") == 0;
        trailing = i.__state_ == AT_TRAILING || name.compare(".") == 0 || (up && (names || rooted));
        if (up && names) {
            names--;
            size_t cut = last_name(out);
            out.erase(cut > (size_t)rooted ? cut - 1 : cut);
        } else if (!trailing) {
            if (!out.empty() && out.back() != '/') out += '/';
            out += name;
            if (!up) names++;
        }
    }
    if (out.empty()) return path(".");
    if (trailing && names) out += '/';
    return path(move(out));
}
path path::lexically_relative(const path &base) const {
    if (is_absolute() != base.is_absolute()) return path();
    iterator a = begin(), b = base.begin(), a_end = end(), b_end = base.end();
    while (!(a == a_end) && !(b == b_end) && (*a).__pn_ == (*b).__pn_) ++a, ++b;
    if (a == a_end && b == b_end) return path(".");
    int up = 0;
    for (; !(b == b_end); ++b) {
        const string &name = (*b).__pn_;
        if (name.compare("..") == 0) up--;
        else if (!name.empty() && name.compare(".") != 0) up++;
    }
    if (up < 0) return path();
    if (!up && (a == a_end || (*a).empty())) return path(".");
    path out;
    while (up--) out /= path("..");
    for (; !(a == a_end); ++a) out /= *a;
    return out;
}

/* ---- errors ---- */
filesystem_error::~filesystem_error() {}
void filesystem_error::__create_what(int paths) {
    string s("filesystem error: ");
    s += system_error::what();
    if (paths > 0) s += string(" [\"") + path1().native() + "\"]";
    if (paths > 1) s += string(" [\"") + path2().native() + "\"]";
    __storage_->__what_ = s;
}

namespace {
/* How a call says what went wrong: in the caller's error_code or by
 * throwing. `return call.failed(errno, value)`. */
struct call {
    const char *name;
    error_code *ec;
    const path *p1, *p2;
    call(const char *n, error_code *e, const path *a = nullptr, const path *b = nullptr) : name(n), ec(e), p1(a), p2(b) {
        if (ec) ec->clear();
    }
    void fail(error_code e) const {
        if (ec) {
            *ec = e;
            return;
        }
        string what = string("in ") + name;
        if (p2) throw filesystem_error(what, *p1, *p2, e);
        if (p1) throw filesystem_error(what, *p1, e);
        throw filesystem_error(what, e);
    }
    void fail(int e) const { fail(error_code(e, generic_category())); }
    template <class T> T failed(int e, T value) const {
        fail(e);
        return value;
    }
};

file_type type_of(mode_t m) {
    return S_ISREG(m)    ? file_type::regular
           : S_ISDIR(m)  ? file_type::directory
           : S_ISLNK(m)  ? file_type::symlink
           : S_ISBLK(m)  ? file_type::block
           : S_ISCHR(m)  ? file_type::character
           : S_ISFIFO(m) ? file_type::fifo
           : S_ISSOCK(m) ? file_type::socket
                         : file_type::unknown;
}
/* A path's status and, when it exists, its stat. e is 0 or the errno, which
 * is set for an absent file too. */
file_status look(const path &p, bool follow, struct stat &st, int &e) {
    e = (follow ? stat(p.c_str(), &st) : lstat(p.c_str(), &st)) ? errno : 0;
    if (!e) return file_status(type_of(st.st_mode), perms(st.st_mode & 07777));
    return file_status(e == ENOENT || e == ENOTDIR ? file_type::not_found : file_type::none);
}
bool exists(const file_status &s) { return s.type() != file_type::none && s.type() != file_type::not_found; }
file_status status_for(const char *name, const path &p, bool follow, error_code *ec) {
    call c(name, ec, &p);
    struct stat st;
    int e;
    file_status s = look(p, follow, st, e);
    if (ec && e) c.fail(e);
    else if (s.type() == file_type::none) c.fail(e);
    return s;
}
/* stat for a call that needs the file to be there. */
bool must_exist(const call &c, const path &p, struct stat &st) {
    if (!stat(p.c_str(), &st)) return true;
    return c.failed(errno, false);
}
file_time_type time_of(const struct timespec &t) {
    return file_time_type(_FilesystemClock::duration((__int128)t.tv_sec * 1000000000 + t.tv_nsec));
}
}

file_status __status(const path &p, error_code *ec) { return status_for("status", p, true, ec); }
file_status __symlink_status(const path &p, error_code *ec) { return status_for("symlink_status", p, false, ec); }

const bool _FilesystemClock::is_steady = false;
_FilesystemClock::time_point _FilesystemClock::now() noexcept {
    struct timespec t;
    clock_gettime(CLOCK_REALTIME, &t);
    return time_of(t);
}

/* ---- directories ---- */
error_code directory_entry::__do_refresh() noexcept {
    __data_ = __cached_data();
    struct stat st;
    int e;
    file_status s = look(__p_, false, st, e);
    if (s.type() == file_type::none) return error_code(e, generic_category());
    __data_.__cache_type_ = _RefreshNonSymlink;
    if (s.type() == file_type::symlink) {
        __data_.__sym_perms_ = s.permissions();
        s = look(__p_, true, st, e);
        /* A link whose target cannot be examined is no error of the entry's. */
        __data_.__cache_type_ = s.type() == file_type::none ? _RefreshSymlinkUnresolved : _RefreshSymlink;
        if (s.type() == file_type::none) return error_code(0, generic_category());
    }
    __data_.__type_ = s.type();
    __data_.__non_sym_perms_ = s.permissions();
    if (!exists(s)) return error_code(e, generic_category());
    if (s.type() == file_type::regular) __data_.__size_ = (uintmax_t)st.st_size;
    __data_.__nlink_ = st.st_nlink;
    __data_.__write_time_ = time_of(st.st_mtimespec);
    return error_code(0, generic_category());
}

class __dir_stream {
    DIR *__dir_;
    path __root_;
public:
    directory_entry __entry_;
    __dir_stream(const path &p) : __dir_(opendir(p.c_str())), __root_(p) {}
    __dir_stream(const __dir_stream &) = delete;
    ~__dir_stream() { if (__dir_) closedir(__dir_); }
    bool open() const { return __dir_; }
    /* The next entry; false at the end, or on an error with e set. */
    bool advance(int &e) {
        for (;;) {
            errno = 0;
            struct dirent *d = readdir(__dir_);
            e = d ? 0 : errno;
            if (!d) return false;
            if (!strcmp(d->d_name, ".") || !strcmp(d->d_name, "..")) continue;
            __entry_.__p_ = __root_ / path(d->d_name);
            __entry_.__data_ = directory_entry::__cached_data();
            file_type t = d->d_type == DT_UNKNOWN ? file_type::none : type_of((mode_t)(d->d_type << 12));
            __entry_.__data_.__type_ = t;
            __entry_.__data_.__cache_type_ = t == file_type::none      ? directory_entry::_Empty
                                             : t == file_type::symlink ? directory_entry::_IterSymlink
                                                                       : directory_entry::_IterNonSymlink;
            return true;
        }
    }
};
namespace {
/* A stream at its first entry, or none: the directory is empty, may not be
 * read and the options allow that, or e says why not. */
shared_ptr<__dir_stream> open_directory(const path &p, directory_options options, int &e) {
    shared_ptr<__dir_stream> s = shared_ptr<__dir_stream>::make(p);
    if (!s->open()) {
        e = errno;
        if (e == EACCES && has(options, directory_options::skip_permission_denied)) e = 0;
        return {};
    }
    return s->advance(e) ? s : shared_ptr<__dir_stream>();
}
}

directory_iterator::directory_iterator(const path &p, error_code *ec, directory_options options) {
    call c("directory_iterator::directory_iterator(...)", ec, &p);
    int e = 0;
    __imp_ = open_directory(p, options, e);
    if (e) c.fail(e);
}
directory_iterator &directory_iterator::__increment(error_code *ec) {
    call c("directory_iterator::operator++()", ec);
    int e = 0;
    if (!__imp_->advance(e)) __imp_.reset();
    if (e) c.fail(e);
    return *this;
}
const directory_entry &directory_iterator::__dereference() const { return __imp_->__entry_; }

struct recursive_directory_iterator::__shared_imp {
    struct level {
        shared_ptr<__dir_stream> stream;
        level *up;
    } *top = nullptr;
    int depth = -1;
    directory_options options;
    explicit __shared_imp(directory_options o) : options(o) {}
    __shared_imp(const __shared_imp &) = delete;
    ~__shared_imp() { while (top) pop(); }
    void push(const shared_ptr<__dir_stream> &s) {
        top = new level{s, top};
        depth++;
    }
    void pop() {
        level *l = top;
        top = l->up;
        depth--;
        delete l;
    }
};
recursive_directory_iterator::recursive_directory_iterator(const path &p, directory_options options, error_code *ec) : __rec_(true) {
    call c("recursive_directory_iterator", ec, &p);
    int e = 0;
    shared_ptr<__dir_stream> s = open_directory(p, options, e);
    if (e) c.fail(e);
    if (!s) return;
    __imp_ = shared_ptr<__shared_imp>::make(options);
    __imp_->push(s);
}
const directory_entry &recursive_directory_iterator::__dereference() const { return __imp_->top->stream->__entry_; }
directory_options recursive_directory_iterator::options() const { return __imp_->options; }
int recursive_directory_iterator::depth() const { return __imp_->depth; }
recursive_directory_iterator &recursive_directory_iterator::__increment(error_code *ec) {
    if (ec) ec->clear();
    const bool enter = __rec_;
    __rec_ = true;
    if (enter && (__try_recursion(ec) || (ec && *ec))) return *this;
    __advance(ec);
    return *this;
}
void recursive_directory_iterator::__pop(error_code *ec) {
    if (ec) ec->clear();
    __imp_->pop();
    if (!__imp_->top) __imp_.reset();
    else __advance(ec);
}
/* The next entry of this directory or of the ones it is in. */
void recursive_directory_iterator::__advance(error_code *ec) {
    call c("recursive_directory_iterator::operator++()", ec);
    int e = 0;
    while (__imp_->top) {
        if (__imp_->top->stream->advance(e)) return;
        if (e) break;
        __imp_->pop();
    }
    __imp_.reset();
    if (e) c.fail(e);
}
bool recursive_directory_iterator::__try_recursion(error_code *ec) {
    call c("recursive_directory_iterator::operator++()", ec);
    const path p = __dereference().path();
    struct stat st;
    int e;
    file_status s = look(p, has(__imp_->options, directory_options::follow_directory_symlink), st, e);
    if (s.type() == file_type::none) {
        if (e == EACCES && has(__imp_->options, directory_options::skip_permission_denied)) return false;
    } else {
        e = 0;
        if (s.type() != file_type::directory) return false;
        if (shared_ptr<__dir_stream> d = open_directory(p, __imp_->options, e)) {
            __imp_->push(d);
            return true;
        }
    }
    if (e) {
        __imp_.reset();
        c.fail(e);
    }
    return false;
}

/* ---- where a path leads ---- */
path __current_path(error_code *ec) {
    call c("current_path", ec);
    char *cwd = getcwd(nullptr, 0);
    if (!cwd) return c.failed(errno, path());
    path p(cwd);
    free(cwd);
    return p;
}
void __current_path(const path &p, error_code *ec) {
    call c("current_path", ec, &p);
    if (chdir(p.c_str())) c.fail(errno);
}
path __absolute(const path &p, error_code *ec) {
    call c("absolute", ec, &p);
    if (p.is_absolute()) return p;
    path cwd = __current_path(ec);
    return ec && *ec ? path() : cwd / p;
}
path __canonical(const path &p, error_code *ec) {
    call c("canonical", ec, &p);
    char *real = realpath(p.c_str(), nullptr);
    if (!real) return c.failed(errno, path());
    path r(real);
    free(real);
    return r;
}
/* The part that exists resolved, and the rest tidied. */
path __weakly_canonical(const path &p, error_code *ec) {
    call c("weakly_canonical", ec, &p);
    path head;
    size_t resolved = 0, n = 0;
    for (path::iterator i = p.begin(), e = p.end(); !(i == e); ++i) {
        head /= *i;
        n++;
        struct stat st;
        int err;
        file_status s = look(head, true, st, err);
        if (s.type() == file_type::none) return c.failed(err, path());
        if (!exists(s)) break;
        resolved = n;
    }
    if (!resolved) return p.lexically_normal();
    head = path();
    path::iterator i = p.begin(), e = p.end();
    for (n = 0; n < resolved; n++, ++i) head /= *i;
    path out = __canonical(head, ec);
    if (ec && *ec) return path();
    if (i == e) return out;
    for (; !(i == e); ++i) out /= *i;
    return out.lexically_normal();
}
path __read_symlink(const path &p, error_code *ec) {
    call c("read_symlink", ec, &p);
    for (size_t room = 256;; room *= 2) {
        string s(room, '\0');
        ssize_t n = readlink(p.c_str(), s.data(), room);
        if (n < 0) return c.failed(errno, path());
        if ((size_t)n == room) continue;
        s.resize((size_t)n);
        return path(move(s));
    }
}
path __temp_directory_path(error_code *ec) {
    const char *dir = nullptr;
    static const char *const names[] = {"TMPDIR", "TMP", "TEMP", "TEMPDIR"};
    for (const char *name : names)
        if (!dir) dir = getenv(name);
    path p(dir ? dir : "/tmp");
    call c("temp_directory_path", ec, &p);
    struct stat st;
    if (!must_exist(c, p, st)) return path();
    return S_ISDIR(st.st_mode) ? p : c.failed(ENOTDIR, path());
}
bool __equivalent(const path &a, const path &b, error_code *ec) {
    call c("equivalent", ec, &a, &b);
    struct stat x, y;
    return must_exist(c, a, x) && must_exist(c, b, y) && x.st_dev == y.st_dev && x.st_ino == y.st_ino;
}

/* ---- what a file is like ---- */
uintmax_t __file_size(const path &p, error_code *ec) {
    call c("file_size", ec, &p);
    struct stat st;
    if (!must_exist(c, p, st)) return -1;
    if (S_ISREG(st.st_mode)) return (uintmax_t)st.st_size;
    return c.failed(S_ISDIR(st.st_mode) ? EISDIR : ENOTSUP, (uintmax_t)-1);
}
uintmax_t __hard_link_count(const path &p, error_code *ec) {
    call c("hard_link_count", ec, &p);
    struct stat st;
    return must_exist(c, p, st) ? st.st_nlink : (uintmax_t)-1;
}
bool __fs_is_empty(const path &p, error_code *ec) {
    call c("is_empty", ec, &p);
    struct stat st;
    if (!must_exist(c, p, st)) return false;
    if (S_ISREG(st.st_mode)) return !st.st_size;
    if (!S_ISDIR(st.st_mode)) return c.failed(ENOTSUP, false);
    directory_iterator first(p, ec);
    return !(ec && *ec) && !first;
}
file_time_type __last_write_time(const path &p, error_code *ec) {
    call c("last_write_time", ec, &p);
    struct stat st;
    if (!must_exist(c, p, st)) return __no_time();
    return time_of(st.st_mtimespec);
}
void __last_write_time(const path &p, file_time_type t, error_code *ec) {
    call c("last_write_time", ec, &p);
    __int128 ns = t.time_since_epoch().count(), s = ns / 1000000000;
    ns -= s * 1000000000;
    if (ns < 0) ns += 1000000000, s--;
    if (s != (time_t)s) return c.fail(EOVERFLOW);
    struct timespec times[2] = {};
    times[0].tv_nsec = UTIME_OMIT;
    times[1].tv_sec = (time_t)s;
    times[1].tv_nsec = (long)ns;
    if (utimensat(AT_FDCWD, p.c_str(), times, 0)) c.fail(errno);
}
void __permissions(const path &p, perms wanted, perm_options how, error_code *ec) {
    call c("permissions", ec, &p);
    const bool add = has(how, perm_options::add), remove = has(how, perm_options::remove);
    int flags = 0;
    unsigned mode = (unsigned)wanted & 07777;
    if (add || remove || has(how, perm_options::nofollow)) {
        struct stat st;
        int e;
        file_status s = look(p, !has(how, perm_options::nofollow), st, e);
        if (!exists(s)) return c.fail(e);
        if (add) mode |= (unsigned)s.permissions();
        else if (remove) mode = (unsigned)s.permissions() & ~mode;
        if (s.type() == file_type::symlink) flags = AT_SYMLINK_NOFOLLOW;
    }
    if (fchmodat(AT_FDCWD, p.c_str(), (mode_t)mode, flags)) c.fail(errno);
}
space_info __space(const path &p, error_code *ec) {
    call c("space", ec, &p);
    struct statvfs v;
    if (statvfs(p.c_str(), &v)) return c.failed(errno, space_info{(uintmax_t)-1, (uintmax_t)-1, (uintmax_t)-1});
    return {v.f_blocks * v.f_frsize, v.f_bfree * v.f_frsize, v.f_bavail * v.f_frsize};
}

/* ---- making, moving and removing ---- */
namespace {
bool make_directory(const call &c, const path &p, mode_t mode) {
    if (!mkdir(p.c_str(), mode)) return true;
    int e = errno;
    struct stat st;
    if (e == EEXIST && !stat(p.c_str(), &st) && S_ISDIR(st.st_mode)) return false;
    return c.failed(e, false);
}
}
bool __create_directory(const path &p, error_code *ec) { return make_directory(call("create_directory", ec, &p), p, 0777); }
bool __create_directory(const path &p, const path &attributes, error_code *ec) {
    call c("create_directory", ec, &p, &attributes);
    struct stat st;
    if (!must_exist(c, attributes, st)) return false;
    return S_ISDIR(st.st_mode) ? make_directory(c, p, st.st_mode & 07777) : c.failed(ENOTDIR, false);
}
bool __create_directories(const path &p, error_code *ec) {
    call c("create_directories", ec, &p);
    struct stat st;
    int e;
    file_status s = look(p, true, st, e);
    if (s.type() == file_type::none) return c.failed(e, false);
    if (exists(s)) return s.type() == file_type::directory ? false : c.failed(ENOTDIR, false);
    path parent = p.parent_path();
    if (!parent.empty()) {
        __create_directories(parent, ec);
        if (ec && *ec) return false;
    }
    return __create_directory(p, ec);
}
void __create_symlink(const path &to, const path &p, error_code *ec) {
    call c("create_symlink", ec, &to, &p);
    if (symlink(to.c_str(), p.c_str())) c.fail(errno);
}
void __create_directory_symlink(const path &to, const path &p, error_code *ec) {
    call c("create_directory_symlink", ec, &to, &p);
    if (symlink(to.c_str(), p.c_str())) c.fail(errno);
}
void __create_hard_link(const path &to, const path &p, error_code *ec) {
    call c("create_hard_link", ec, &to, &p);
    if (link(to.c_str(), p.c_str())) c.fail(errno);
}
void __rename(const path &from, const path &to, error_code *ec) {
    call c("rename", ec, &from, &to);
    if (rename(from.c_str(), to.c_str())) c.fail(errno);
}
void __resize_file(const path &p, uintmax_t size, error_code *ec) {
    call c("resize_file", ec, &p);
    if (truncate(p.c_str(), (off_t)size)) c.fail(errno);
}
bool __remove(const path &p, error_code *ec) {
    call c("remove", ec, &p);
    if (!remove(p.c_str())) return true;
    return errno == ENOENT ? false : c.failed(errno, false);
}
namespace {
uintmax_t remove_tree(const path &p, int &e) {
    struct stat st;
    if (lstat(p.c_str(), &st)) {
        e = errno == ENOENT || errno == ENOTDIR ? 0 : errno;
        return 0;
    }
    uintmax_t n = 0;
    if (S_ISDIR(st.st_mode)) {
        __dir_stream dir(p);
        if (!dir.open()) e = errno;
        while (!e && dir.advance(e)) n += remove_tree(dir.__entry_.path(), e);
        if (e) return n;
    }
    if (!remove(p.c_str())) return n + 1;
    if (errno != ENOENT) e = errno;
    return n;
}
}
uintmax_t __remove_all(const path &p, error_code *ec) {
    call c("remove_all", ec, &p);
    int e = 0;
    uintmax_t n = remove_tree(p, e);
    return e ? c.failed(e, (uintmax_t)-1) : n;
}

/* ---- copying ---- */
void __copy_symlink(const path &from, const path &to, error_code *ec) {
    call c("copy_symlink", ec, &from, &to);
    path target = __read_symlink(from, ec);
    if (!(ec && *ec)) __create_symlink(target, to, ec);
}
namespace {
struct descriptor {
    int fd;
    explicit descriptor(int f) : fd(f) {}
    ~descriptor() { if (fd >= 0) close(fd); }
};
int copy_contents(const path &from, const path &to, mode_t mode) {
    descriptor in(open(from.c_str(), O_RDONLY | O_CLOEXEC));
    if (in.fd < 0) return errno;
    descriptor out(open(to.c_str(), O_WRONLY | O_CREAT | O_TRUNC | O_CLOEXEC, (int)mode));
    if (out.fd < 0) return errno;
    if (fchmod(out.fd, mode)) return errno;
    char buffer[65536];
    for (;;) {
        ssize_t n = read(in.fd, buffer, sizeof buffer);
        if (n < 0 && errno == EINTR) continue;
        if (n <= 0) return n ? errno : 0;
        for (ssize_t done = 0; done < n;) {
            ssize_t w = write(out.fd, buffer + done, (size_t)(n - done));
            if (w < 0 && errno != EINTR) return errno;
            if (w > 0) done += w;
        }
    }
}
}
bool __copy_file(const path &from, const path &to, copy_options options, error_code *ec) {
    call c("copy_file", ec, &from, &to);
    struct stat f, t;
    if (!must_exist(c, from, f)) return false;
    if (!S_ISREG(f.st_mode)) return c.failed(ENOTSUP, false);
    int e;
    file_status there = look(to, true, t, e);
    if (there.type() == file_type::none) return c.failed(e, false);
    if (exists(there)) {
        if (!S_ISREG(t.st_mode)) return c.failed(ENOTSUP, false);
        if (f.st_dev == t.st_dev && f.st_ino == t.st_ino) return c.failed(EEXIST, false);
        if (has(options, copy_options::skip_existing)) return false;
        if (has(options, copy_options::update_existing)) {
            if (time_of(f.st_mtimespec).time_since_epoch().count() <= time_of(t.st_mtimespec).time_since_epoch().count()) return false;
        } else if (!has(options, copy_options::overwrite_existing)) {
            return c.failed(EEXIST, false);
        }
    }
    e = copy_contents(from, to, f.st_mode & 07777);
    return e ? c.failed(e, false) : true;
}
void __copy(const path &from, const path &to, copy_options options, error_code *ec) {
    call c("copy", ec, &from, &to);
    const bool links = has(options, copy_options::create_symlinks), skip = has(options, copy_options::skip_symlinks);
    const bool keep = has(options, copy_options::copy_symlinks);
    struct stat fs, ts;
    int fe, te;
    file_status f = look(from, !(links || skip || keep), fs, fe), t = look(to, !(links || skip), ts, te);
    if (!exists(f)) return c.fail(fe);
    if (t.type() == file_type::none) return c.fail(te);
    const bool there = exists(t);
    auto other = [](file_type x) { return x != file_type::regular && x != file_type::directory && x != file_type::symlink; };
    if (there && fs.st_dev == ts.st_dev && fs.st_ino == ts.st_ino) return c.fail(EEXIST);
    if (other(f.type()) || (there && other(t.type())) || (f.type() == file_type::directory && t.type() == file_type::regular))
        return c.fail(ENOTSUP);

    if (f.type() == file_type::symlink) {
        if (skip) return;
        if (there) return c.fail(EEXIST);
        if (keep) return __copy_symlink(from, to, ec);
        return c.fail(ENOTSUP);
    }
    if (f.type() == file_type::regular) {
        if (has(options, copy_options::directories_only)) return;
        if (links) return __create_symlink(from, to, ec);
        if (has(options, copy_options::create_hard_links)) return __create_hard_link(from, to, ec);
        __copy_file(from, t.type() == file_type::directory ? to / from.filename() : to, options, ec);
        return;
    }
    if (links) return c.fail(EISDIR);
    if (!has(options, copy_options::recursive) && options != copy_options::none) return;
    if (!there) {
        __create_directory(to, from, ec);
        if (ec && *ec) return;
    }
    directory_iterator i(from, ec);
    while (!(ec && *ec) && i) {
        const path &p = (*i).path();
        __copy(p, to / p.filename(), copy_options((unsigned)options | (unsigned)copy_options::__in_recursive_copy), ec);
        if (!(ec && *ec)) i.__increment(ec);
    }
}

} // namespace filesystem
} // namespace __fs
} // namespace __1
} // namespace std
