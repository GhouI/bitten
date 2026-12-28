/* std::basic_filebuf and the file streams.
 *
 * __extbuf_ holds bytes as they are in the file, __intbuf_ characters. When
 * the locale's encoding changes nothing (always_noconv, which is every
 * narrow stream), the external buffer serves as both. */
#ifndef BITTEN_LIBCXX_FSTREAM_H
#define BITTEN_LIBCXX_FSTREAM_H
#include "ios.h"

namespace std {
inline namespace __1 {

template <class C, class T = char_traits<C>> class basic_filebuf : public basic_streambuf<C, T> {
public:
    typedef typename T::int_type int_type;
    typedef codecvt<C, char, mbstate_t> converter;
    basic_filebuf();
    basic_filebuf(basic_filebuf &&);
    ~basic_filebuf() override;
    void swap(basic_filebuf &);
    bool is_open() const { return __file_; }
    basic_filebuf *open(const char *, ios_base::openmode);
    basic_filebuf *open(const string &s, ios_base::openmode m) { return open(s.c_str(), m); }
    basic_filebuf *close();
protected:
    int_type underflow() override;
    int_type pbackfail(int_type = T::eof()) override;
    int_type overflow(int_type = T::eof()) override;
    basic_streambuf<C, T> *setbuf(C *, streamsize) override;
    streampos seekoff(streamoff, ios_base::seekdir, ios_base::openmode = ios_base::in | ios_base::out) override;
    streampos seekpos(streampos, ios_base::openmode = ios_base::in | ios_base::out) override;
    int sync() override;
    void imbue(const locale &) override;
private:
    char *__extbuf_;
    const char *__extbufnext_, *__extbufend_;
    char __extbuf_min_[8];
    size_t __ebs_;
    C *__intbuf_;
    size_t __ibs_;
    FILE *__file_;
    const converter *__cv_;
    mbstate_t __st_, __st_last_;
    ios_base::openmode __om_, __cm_;
    bool __owns_eb_, __owns_ib_, __always_noconv_;
    bool __read_mode();
    void __write_mode();
};
static_assert(sizeof(basic_filebuf<char>) == 408, "basic_filebuf layout");

#define FILE_STREAM(name, base, implied)                                                                  \
    template <class C, class T = char_traits<C>> class name : public base<C, T> {                          \
        basic_filebuf<C, T> __sb_;                                                                         \
    public:                                                                                                \
        name() : base<C, T>(&__sb_) {}                                                                     \
        ~name() override {}                                                                                \
        void open(const char *path, ios_base::openmode m = implied) {                                      \
            if (__sb_.open(path, m | implied)) this->clear();                                              \
            else this->setstate(ios_base::failbit);                                                        \
        }                                                                                                  \
        void open(const string &path, ios_base::openmode m = implied) { open(path.c_str(), m); }           \
        void close() { if (!__sb_.close()) this->setstate(ios_base::failbit); }                            \
    }
FILE_STREAM(basic_ifstream, basic_istream, ios_base::in);
FILE_STREAM(basic_ofstream, basic_ostream, ios_base::out);
#undef FILE_STREAM

/* The standard streams, as storage that constructors fill. */
extern char cin[], cout[], cerr[], clog[], wcin[], wcout[], wcerr[], wclog[];

} // namespace __1
} // namespace std
#endif
