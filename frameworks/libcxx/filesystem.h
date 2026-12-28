/* <filesystem>: the types whose layout programs are compiled for, and the
 * functions they import. What a program's own copy of the header does inline
 * (operator/, exists, iterator comparison) is not here. */
#ifndef BITTEN_LIBCXX_FILESYSTEM_H
#define BITTEN_LIBCXX_FILESYSTEM_H
#include "std.h"

namespace std {
inline namespace __1 {

template <long N, long D> struct ratio {};
namespace chrono {
template <class R, class P> class duration {
    R __rep_;
public:
    duration() = default;
    constexpr explicit duration(R r) : __rep_(r) {}
    constexpr R count() const { return __rep_; }
};
template <class C, class D> class time_point {
    D __d_;
public:
    time_point() = default;
    constexpr explicit time_point(D d) : __d_(d) {}
    constexpr D time_since_epoch() const { return __d_; }
};
}

/* A shared_ptr to an object that lives in its own reference count. */
template <class T> class __shared_block : public __shared_weak_count {
    alignas(T) unsigned char __storage_[sizeof(T)];
    void __on_zero_shared() noexcept override { get()->~T(); }
    void __on_zero_shared_weak() noexcept override {
        this->~__shared_block();
        ::operator delete(this);
    }
public:
    T *get() { return reinterpret_cast<T *>(__storage_); }
};
template <class T> class shared_ptr {
    T *__ptr_;
    __shared_weak_count *__cntrl_;
public:
    shared_ptr() noexcept : __ptr_(), __cntrl_() {}
    shared_ptr(const shared_ptr &o) noexcept : __ptr_(o.__ptr_), __cntrl_(o.__cntrl_) { if (__cntrl_) __cntrl_->__add_shared(); }
    ~shared_ptr() { if (__cntrl_) __cntrl_->__release_shared(); }
    shared_ptr &operator=(shared_ptr o) noexcept {
        swap(__ptr_, o.__ptr_);
        swap(__cntrl_, o.__cntrl_);
        return *this;
    }
    template <class... A> static shared_ptr make(A &&...a) {
        __shared_block<T> *b = new (::operator new(sizeof(__shared_block<T>))) __shared_block<T>;
        shared_ptr p;
        try {
            p.__ptr_ = new (b->get()) T(static_cast<A &&>(a)...);
        } catch (...) {
            ::operator delete(b);
            throw;
        }
        p.__cntrl_ = b;
        return p;
    }
    void reset() noexcept { *this = shared_ptr(); }
    T *get() const noexcept { return __ptr_; }
    T *operator->() const noexcept { return __ptr_; }
    T &operator*() const noexcept { return *__ptr_; }
    explicit operator bool() const noexcept { return __ptr_; }
};

inline namespace __fs {
namespace filesystem {

enum class file_type : signed char {
    none, not_found = -1, regular = 1, directory, symlink, block, character, fifo, socket, unknown
};
enum class perms : unsigned { none = 0, all = 0777, mask = 07777, unknown = 0xffff };
enum class perm_options : unsigned char { replace = 1, add = 2, remove = 4, nofollow = 8 };
enum class copy_options : unsigned short {
    none = 0, skip_existing = 1, overwrite_existing = 2, update_existing = 4, recursive = 8, copy_symlinks = 16,
    skip_symlinks = 32, directories_only = 64, create_symlinks = 128, create_hard_links = 256, __in_recursive_copy = 512
};
enum class directory_options : unsigned char { none, follow_directory_symlink, skip_permission_denied };
template <class E> constexpr bool has(E set, E flag) { return (unsigned)set & (unsigned)flag; }

class file_status {
    file_type __ft_;
    perms __prms_;
public:
    explicit file_status(file_type t = file_type::none, perms p = perms::unknown) noexcept : __ft_(t), __prms_(p) {}
    file_status(const file_status &) noexcept = default;
    file_status &operator=(const file_status &) noexcept = default;
    ~file_status() {}
    file_type type() const noexcept { return __ft_; }
    perms permissions() const noexcept { return __prms_; }
};
struct space_info { uintmax_t capacity, free, available; };

struct _FilesystemClock {
    using duration = chrono::duration<__int128, ratio<1, 1000000000>>;
    using time_point = chrono::time_point<_FilesystemClock, duration>;
    static const bool is_steady;
    static time_point now() noexcept;
};
using file_time_type = _FilesystemClock::time_point;
constexpr file_time_type __no_time() { return file_time_type(_FilesystemClock::duration((__int128)((unsigned __int128)1 << 127))); }

class path {
    string __pn_;
    string_view __root_name() const;
    string_view __root_directory() const;
    string_view __root_path_raw() const;
    string_view __relative_path() const;
    string_view __parent_path() const;
    string_view __filename() const;
    string_view __stem() const;
    string_view __extension() const;
    int __compare(string_view) const;
public:
    class iterator;
    static constexpr char preferred_separator = '/';
    path() noexcept {}
    path(const char *s) : __pn_(s) {}
    path(string s) : __pn_(move(s)) {}
    path(string_view s) : __pn_(s) {}
    const string &native() const noexcept { return __pn_; }
    const char *c_str() const noexcept { return __pn_.c_str(); }
    bool empty() const noexcept { return __pn_.empty(); }
    path filename() const { return __filename(); }
    path stem() const { return __stem(); }
    path extension() const { return __extension(); }
    path parent_path() const { return __parent_path(); }
    path relative_path() const { return __relative_path(); }
    bool is_absolute() const { return !__root_directory().empty(); }
    int compare(string_view s) const { return __compare(s); }
    path &operator/=(const path &);
    friend path operator/(path a, const path &b) { return a /= b; }
    path &replace_extension(const path & = path());
    path lexically_normal() const;
    path lexically_relative(const path &) const;
    iterator begin() const;
    iterator end() const;
};
class path::iterator {
    path __stashed_elem_;
    const path *__path_ptr_;
    string_view __entry_;
    unsigned char __state_; /* a position's kind; programs only copy it */
    friend class path;
    void __show(const char *token, size_t n, unsigned char state);
    iterator &__increment();
    iterator &__decrement();
public:
    iterator() : __path_ptr_(), __state_() {}
    const path &operator*() const { return __stashed_elem_; }
    iterator &operator++() { return __increment(); }
    iterator &operator--() { return __decrement(); }
    bool operator==(const iterator &o) const { return __path_ptr_ == o.__path_ptr_ && __entry_.data() == o.__entry_.data(); }
};
size_t hash_value(const path &) noexcept;

class filesystem_error : public system_error {
    struct _Storage {
        path __p1_, __p2_;
        string __what_;
        _Storage(const path &a, const path &b) : __p1_(a), __p2_(b) {}
    };
    shared_ptr<_Storage> __storage_;
    void __create_what(int paths);
public:
    filesystem_error(const string &what, error_code e) : system_error(e, what), __storage_(shared_ptr<_Storage>::make(path(), path())) { __create_what(0); }
    filesystem_error(const string &what, const path &a, error_code e) : system_error(e, what), __storage_(shared_ptr<_Storage>::make(a, path())) { __create_what(1); }
    filesystem_error(const string &what, const path &a, const path &b, error_code e) : system_error(e, what), __storage_(shared_ptr<_Storage>::make(a, b)) { __create_what(2); }
    filesystem_error(const filesystem_error &) = default;
    ~filesystem_error() override;
    const char *what() const noexcept override { return __storage_->__what_.c_str(); }
    const path &path1() const noexcept { return __storage_->__p1_; }
    const path &path2() const noexcept { return __storage_->__p2_; }
};

class directory_entry {
    friend class __dir_stream;
    enum _CacheType : unsigned char {
        _Empty, _IterSymlink, _IterNonSymlink, _RefreshSymlink, _RefreshSymlinkUnresolved, _RefreshNonSymlink
    };
    struct __cached_data {
        uintmax_t __size_ = -1, __nlink_ = -1;
        file_time_type __write_time_ = __no_time();
        perms __sym_perms_ = perms::unknown, __non_sym_perms_ = perms::unknown;
        file_type __type_ = file_type::none;
        _CacheType __cache_type_ = _Empty;
    };
    path __p_;
    __cached_data __data_;
    error_code __do_refresh() noexcept;
public:
    directory_entry() {}
    explicit directory_entry(const char *p) : __p_(p) { __do_refresh(); }
    const filesystem::path &path() const noexcept { return __p_; }
    uintmax_t cached_size() const { return __data_.__size_; }
    file_type cached_type() const { return __data_.__type_; }
};
static_assert(sizeof(directory_entry) == 80);

class __dir_stream;
class directory_iterator {
    shared_ptr<__dir_stream> __imp_;
    const directory_entry &__dereference() const;
public:
    directory_iterator() {}
    directory_iterator(const path &, error_code *, directory_options = directory_options::none);
    directory_iterator &__increment(error_code * = nullptr);
    explicit operator bool() const { return (bool)__imp_; }
    const directory_entry &operator*() const { return __dereference(); }
};
class recursive_directory_iterator {
    struct __shared_imp;
    shared_ptr<__shared_imp> __imp_;
    bool __rec_;
    const directory_entry &__dereference() const;
    bool __try_recursion(error_code *);
    void __advance(error_code * = nullptr);
public:
    recursive_directory_iterator(const path &, directory_options, error_code *);
    recursive_directory_iterator &__increment(error_code * = nullptr);
    void __pop(error_code * = nullptr);
    directory_options options() const;
    int depth() const;
    void disable_recursion_pending() { __rec_ = false; }
    explicit operator bool() const { return (bool)__imp_; }
    const directory_entry &operator*() const { return __dereference(); }
};

/* Each reports through the error_code when it is given one, and otherwise
 * throws a filesystem_error. */
file_status __status(const path &, error_code * = nullptr);
file_status __symlink_status(const path &, error_code * = nullptr);
path __absolute(const path &, error_code * = nullptr);
path __canonical(const path &, error_code * = nullptr);
path __weakly_canonical(const path &, error_code * = nullptr);
path __current_path(error_code * = nullptr);
void __current_path(const path &, error_code * = nullptr);
path __read_symlink(const path &, error_code * = nullptr);
path __temp_directory_path(error_code * = nullptr);
void __copy(const path &, const path &, copy_options, error_code * = nullptr);
bool __copy_file(const path &, const path &, copy_options, error_code * = nullptr);
void __copy_symlink(const path &, const path &, error_code * = nullptr);
bool __create_directories(const path &, error_code * = nullptr);
bool __create_directory(const path &, error_code * = nullptr);
bool __create_directory(const path &, const path &attributes, error_code * = nullptr);
void __create_directory_symlink(const path &, const path &, error_code * = nullptr);
void __create_hard_link(const path &, const path &, error_code * = nullptr);
void __create_symlink(const path &, const path &, error_code * = nullptr);
bool __equivalent(const path &, const path &, error_code * = nullptr);
uintmax_t __file_size(const path &, error_code * = nullptr);
uintmax_t __hard_link_count(const path &, error_code * = nullptr);
bool __fs_is_empty(const path &, error_code * = nullptr);
file_time_type __last_write_time(const path &, error_code * = nullptr);
void __last_write_time(const path &, file_time_type, error_code * = nullptr);
void __permissions(const path &, perms, perm_options, error_code * = nullptr);
bool __remove(const path &, error_code * = nullptr);
uintmax_t __remove_all(const path &, error_code * = nullptr);
void __rename(const path &, const path &, error_code * = nullptr);
void __resize_file(const path &, uintmax_t, error_code * = nullptr);
space_info __space(const path &, error_code * = nullptr);

} // namespace filesystem
} // namespace __fs
} // namespace __1
} // namespace std

#endif
