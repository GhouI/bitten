/* The names Adobe's fonts give their glyphs: what each stands for, in
 * Unicode, and the encodings that PostScript and PDF know by name. The names
 * are Latin, Greek, Cyrillic, and the signs of the standard fonts; others
 * are read from their `uniXXXX` form. */
#include <pthread.h>
#include <string.h>

#include "ct.h"

/* In the order of strcmp. */
static const struct { const char *name; uint16_t unicode; } named[] = {
    {"A", 0x41}, {"AE", 0xc6}, {"AEacute", 0x1fc}, {"Aacute", 0xc1}, {"Abreve", 0x102}, {"Acircumflex", 0xc2},
    {"Adieresis", 0xc4}, {"Agrave", 0xc0}, {"Alpha", 0x391}, {"Alphatonos", 0x386}, {"Amacron", 0x100},
    {"Aogonek", 0x104}, {"Aring", 0xc5}, {"Aringacute", 0x1fa}, {"Atilde", 0xc3}, {"B", 0x42}, {"Beta", 0x392},
    {"C", 0x43}, {"Cacute", 0x106}, {"Ccaron", 0x10c}, {"Ccedilla", 0xc7}, {"Ccircumflex", 0x108},
    {"Cdotaccent", 0x10a}, {"Chi", 0x3a7}, {"D", 0x44}, {"Dcaron", 0x10e}, {"Dcroat", 0x110}, {"Delta", 0x2206},
    {"Deltagreek", 0x394}, {"E", 0x45}, {"Eacute", 0xc9}, {"Ebreve", 0x114}, {"Ecaron", 0x11a}, {"Ecircumflex", 0xca},
    {"Edieresis", 0xcb}, {"Edotaccent", 0x116}, {"Egrave", 0xc8}, {"Emacron", 0x112}, {"Eng", 0x14a},
    {"Eogonek", 0x118}, {"Epsilon", 0x395}, {"Epsilontonos", 0x388}, {"Eta", 0x397}, {"Etatonos", 0x389},
    {"Eth", 0xd0}, {"Euro", 0x20ac}, {"F", 0x46}, {"G", 0x47}, {"Gamma", 0x393}, {"Gbreve", 0x11e}, {"Gcaron", 0x1e6},
    {"Gcedilla", 0x122}, {"Gcircumflex", 0x11c}, {"Gcommaaccent", 0x122}, {"Gdotaccent", 0x120}, {"H", 0x48},
    {"H18533", 0x25cf}, {"H18543", 0x25aa}, {"H18551", 0x25ab}, {"H22073", 0x25a1}, {"Hbar", 0x126},
    {"Hcircumflex", 0x124}, {"I", 0x49}, {"IJ", 0x132}, {"Iacute", 0xcd}, {"Ibreve", 0x12c}, {"Icircumflex", 0xce},
    {"Idieresis", 0xcf}, {"Idotaccent", 0x130}, {"Ifraktur", 0x2111}, {"Igrave", 0xcc}, {"Imacron", 0x12a},
    {"Iogonek", 0x12e}, {"Iota", 0x399}, {"Iotadieresis", 0x3aa}, {"Iotatonos", 0x38a}, {"Itilde", 0x128},
    {"J", 0x4a}, {"Jcircumflex", 0x134}, {"K", 0x4b}, {"Kappa", 0x39a}, {"Kcedilla", 0x136}, {"Kcommaaccent", 0x136},
    {"L", 0x4c}, {"Lacute", 0x139}, {"Lambda", 0x39b}, {"Lcaron", 0x13d}, {"Lcedilla", 0x13b},
    {"Lcommaaccent", 0x13b}, {"Ldot", 0x13f}, {"Lslash", 0x141}, {"M", 0x4d}, {"Mu", 0x39c}, {"N", 0x4e},
    {"Nacute", 0x143}, {"Ncaron", 0x147}, {"Ncedilla", 0x145}, {"Ncommaaccent", 0x145}, {"Ntilde", 0xd1},
    {"Nu", 0x39d}, {"O", 0x4f}, {"OE", 0x152}, {"Oacute", 0xd3}, {"Obreve", 0x14e}, {"Ocircumflex", 0xd4},
    {"Odieresis", 0xd6}, {"Ograve", 0xd2}, {"Ohorn", 0x1a0}, {"Ohungarumlaut", 0x150}, {"Omacron", 0x14c},
    {"Omega", 0x3a9}, {"Omegagreek", 0x3a9}, {"Omegatonos", 0x38f}, {"Omicron", 0x39f}, {"Omicrontonos", 0x38c},
    {"Oslash", 0xd8}, {"Oslashacute", 0x1fe}, {"Otilde", 0xd5}, {"P", 0x50}, {"Phi", 0x3a6}, {"Pi", 0x3a0},
    {"Psi", 0x3a8}, {"Q", 0x51}, {"R", 0x52}, {"Racute", 0x154}, {"Rcaron", 0x158}, {"Rcedilla", 0x156},
    {"Rcommaaccent", 0x156}, {"Rfraktur", 0x211c}, {"Rho", 0x3a1}, {"S", 0x53}, {"Sacute", 0x15a}, {"Scaron", 0x160},
    {"Scedilla", 0x15e}, {"Scircumflex", 0x15c}, {"Scommaaccent", 0x218}, {"Sigma", 0x3a3}, {"T", 0x54},
    {"Tau", 0x3a4}, {"Tbar", 0x166}, {"Tcaron", 0x164}, {"Tcedilla", 0x162}, {"Tcommaaccent", 0x162},
    {"Theta", 0x398}, {"Theta1", 0x3f4}, {"Thorn", 0xde}, {"U", 0x55}, {"Uacute", 0xda}, {"Ubreve", 0x16c},
    {"Ucircumflex", 0xdb}, {"Udieresis", 0xdc}, {"Ugrave", 0xd9}, {"Uhorn", 0x1af}, {"Uhungarumlaut", 0x170},
    {"Umacron", 0x16a}, {"Uogonek", 0x172}, {"Upsilon", 0x3a5}, {"Upsilon1", 0x3d2}, {"Upsilondieresis", 0x3ab},
    {"Upsilontonos", 0x38e}, {"Uring", 0x16e}, {"Utilde", 0x168}, {"V", 0x56}, {"W", 0x57}, {"Wacute", 0x1e82},
    {"Wcircumflex", 0x174}, {"Wdieresis", 0x1e84}, {"Wgrave", 0x1e80}, {"X", 0x58}, {"Xi", 0x39e}, {"Y", 0x59},
    {"Yacute", 0xdd}, {"Ycircumflex", 0x176}, {"Ydieresis", 0x178}, {"Ygrave", 0x1ef2}, {"Z", 0x5a},
    {"Zacute", 0x179}, {"Zcaron", 0x17d}, {"Zdotaccent", 0x17b}, {"Zeta", 0x396}, {"a", 0x61}, {"aacute", 0xe1},
    {"abreve", 0x103}, {"acircumflex", 0xe2}, {"acute", 0xb4}, {"acutecomb", 0x301}, {"adieresis", 0xe4},
    {"ae", 0xe6}, {"aeacute", 0x1fd}, {"afii10017", 0x410}, {"afii10018", 0x411}, {"afii10019", 0x412},
    {"afii10020", 0x413}, {"afii10021", 0x414}, {"afii10022", 0x415}, {"afii10023", 0x401}, {"afii10024", 0x416},
    {"afii10025", 0x417}, {"afii10026", 0x418}, {"afii10027", 0x419}, {"afii10028", 0x41a}, {"afii10029", 0x41b},
    {"afii10030", 0x41c}, {"afii10031", 0x41d}, {"afii10032", 0x41e}, {"afii10033", 0x41f}, {"afii10034", 0x420},
    {"afii10035", 0x421}, {"afii10036", 0x422}, {"afii10037", 0x423}, {"afii10038", 0x424}, {"afii10039", 0x425},
    {"afii10040", 0x426}, {"afii10041", 0x427}, {"afii10042", 0x428}, {"afii10043", 0x429}, {"afii10044", 0x42a},
    {"afii10045", 0x42b}, {"afii10046", 0x42c}, {"afii10047", 0x42d}, {"afii10048", 0x42e}, {"afii10049", 0x42f},
    {"afii10050", 0x490}, {"afii10051", 0x402}, {"afii10052", 0x403}, {"afii10053", 0x404}, {"afii10054", 0x405},
    {"afii10055", 0x406}, {"afii10056", 0x407}, {"afii10057", 0x408}, {"afii10058", 0x409}, {"afii10059", 0x40a},
    {"afii10060", 0x40b}, {"afii10061", 0x40c}, {"afii10062", 0x40e}, {"afii10065", 0x430}, {"afii10066", 0x431},
    {"afii10067", 0x432}, {"afii10068", 0x433}, {"afii10069", 0x434}, {"afii10070", 0x435}, {"afii10071", 0x451},
    {"afii10072", 0x436}, {"afii10073", 0x437}, {"afii10074", 0x438}, {"afii10075", 0x439}, {"afii10076", 0x43a},
    {"afii10077", 0x43b}, {"afii10078", 0x43c}, {"afii10079", 0x43d}, {"afii10080", 0x43e}, {"afii10081", 0x43f},
    {"afii10082", 0x440}, {"afii10083", 0x441}, {"afii10084", 0x442}, {"afii10085", 0x443}, {"afii10086", 0x444},
    {"afii10087", 0x445}, {"afii10088", 0x446}, {"afii10089", 0x447}, {"afii10090", 0x448}, {"afii10091", 0x449},
    {"afii10092", 0x44a}, {"afii10093", 0x44b}, {"afii10094", 0x44c}, {"afii10095", 0x44d}, {"afii10096", 0x44e},
    {"afii10097", 0x44f}, {"afii10098", 0x491}, {"afii10099", 0x452}, {"afii10100", 0x453}, {"afii10101", 0x454},
    {"afii10102", 0x455}, {"afii10103", 0x456}, {"afii10104", 0x457}, {"afii10105", 0x458}, {"afii10106", 0x459},
    {"afii10107", 0x45a}, {"afii10108", 0x45b}, {"afii10109", 0x45c}, {"afii10110", 0x45e}, {"afii10145", 0x40f},
    {"afii10193", 0x45f}, {"afii61352", 0x2116}, {"agrave", 0xe0}, {"aleph", 0x2135}, {"alpha", 0x3b1},
    {"alphatonos", 0x3ac}, {"amacron", 0x101}, {"ampersand", 0x26}, {"angle", 0x2220}, {"angleleft", 0x2329},
    {"angleright", 0x232a}, {"anoteleia", 0x387}, {"aogonek", 0x105}, {"apple", 0xf8ff}, {"approxequal", 0x2248},
    {"aring", 0xe5}, {"aringacute", 0x1fb}, {"arrowboth", 0x2194}, {"arrowdblboth", 0x21d4}, {"arrowdbldown", 0x21d3},
    {"arrowdblleft", 0x21d0}, {"arrowdblright", 0x21d2}, {"arrowdblup", 0x21d1}, {"arrowdown", 0x2193},
    {"arrowhorizex", 0x23af}, {"arrowleft", 0x2190}, {"arrowright", 0x2192}, {"arrowup", 0x2191},
    {"arrowupdn", 0x2195}, {"arrowupdnbse", 0x21a8}, {"arrowvertex", 0x23d0}, {"asciicircum", 0x5e},
    {"asciitilde", 0x7e}, {"asterisk", 0x2a}, {"asteriskmath", 0x2217}, {"at", 0x40}, {"atilde", 0xe3}, {"b", 0x62},
    {"backslash", 0x5c}, {"bar", 0x7c}, {"beta", 0x3b2}, {"block", 0x2588}, {"braceex", 0x23aa}, {"braceleft", 0x7b},
    {"braceleftbt", 0x23a9}, {"braceleftmid", 0x23a8}, {"bracelefttp", 0x23a7}, {"braceright", 0x7d},
    {"bracerightbt", 0x23ad}, {"bracerightmid", 0x23ac}, {"bracerighttp", 0x23ab}, {"bracketleft", 0x5b},
    {"bracketleftbt", 0x23a3}, {"bracketleftex", 0x23a2}, {"bracketlefttp", 0x23a1}, {"bracketright", 0x5d},
    {"bracketrightbt", 0x23a6}, {"bracketrightex", 0x23a5}, {"bracketrighttp", 0x23a4}, {"breve", 0x2d8},
    {"brokenbar", 0xa6}, {"bullet", 0x2022}, {"c", 0x63}, {"cacute", 0x107}, {"caron", 0x2c7},
    {"carriagereturn", 0x21b5}, {"ccaron", 0x10d}, {"ccedilla", 0xe7}, {"ccircumflex", 0x109}, {"cdotaccent", 0x10b},
    {"cedilla", 0xb8}, {"cent", 0xa2}, {"chi", 0x3c7}, {"circle", 0x25cb}, {"circlemultiply", 0x2297},
    {"circleplus", 0x2295}, {"circumflex", 0x2c6}, {"club", 0x2663}, {"colon", 0x3a}, {"colonmonetary", 0x20a1},
    {"comma", 0x2c}, {"congruent", 0x2245}, {"copyright", 0xa9}, {"copyrightsans", 0xa9}, {"copyrightserif", 0xa9},
    {"currency", 0xa4}, {"d", 0x64}, {"dagger", 0x2020}, {"daggerdbl", 0x2021}, {"dcaron", 0x10f}, {"dcroat", 0x111},
    {"degree", 0xb0}, {"delta", 0x3b4}, {"diamond", 0x2666}, {"dieresis", 0xa8}, {"dieresistonos", 0x385},
    {"divide", 0xf7}, {"dkshade", 0x2593}, {"dnblock", 0x2584}, {"dollar", 0x24}, {"dong", 0x20ab},
    {"dotaccent", 0x2d9}, {"dotbelowcomb", 0x323}, {"dotlessi", 0x131}, {"dotlessj", 0x237}, {"dotmath", 0x22c5},
    {"e", 0x65}, {"eacute", 0xe9}, {"ebreve", 0x115}, {"ecaron", 0x11b}, {"ecircumflex", 0xea}, {"edieresis", 0xeb},
    {"edotaccent", 0x117}, {"egrave", 0xe8}, {"eight", 0x38}, {"eightinferior", 0x2088}, {"eightsuperior", 0x2078},
    {"element", 0x2208}, {"ellipsis", 0x2026}, {"emacron", 0x113}, {"emdash", 0x2014}, {"emptyset", 0x2205},
    {"endash", 0x2013}, {"eng", 0x14b}, {"eogonek", 0x119}, {"epsilon", 0x3b5}, {"epsilontonos", 0x3ad},
    {"equal", 0x3d}, {"equivalence", 0x2261}, {"estimated", 0x212e}, {"eta", 0x3b7}, {"etatonos", 0x3ae},
    {"eth", 0xf0}, {"exclam", 0x21}, {"exclamdbl", 0x203c}, {"exclamdown", 0xa1}, {"existential", 0x2203},
    {"f", 0x66}, {"female", 0x2640}, {"ff", 0xfb00}, {"ffi", 0xfb03}, {"ffl", 0xfb04}, {"fi", 0xfb01},
    {"figuredash", 0x2012}, {"filledbox", 0x25a0}, {"filledrect", 0x25ac}, {"filledsquare", 0x25a0}, {"five", 0x35},
    {"fiveeighths", 0x215d}, {"fiveinferior", 0x2085}, {"fivesuperior", 0x2075}, {"fl", 0xfb02}, {"florin", 0x192},
    {"four", 0x34}, {"fourinferior", 0x2084}, {"foursuperior", 0x2074}, {"fraction", 0x2044}, {"franc", 0x20a3},
    {"g", 0x67}, {"gamma", 0x3b3}, {"gbreve", 0x11f}, {"gcaron", 0x1e7}, {"gcedilla", 0x123}, {"gcircumflex", 0x11d},
    {"gcommaaccent", 0x123}, {"gdotaccent", 0x121}, {"germandbls", 0xdf}, {"gradient", 0x2207}, {"grave", 0x60},
    {"gravecomb", 0x300}, {"greater", 0x3e}, {"greaterequal", 0x2265}, {"guillemotleft", 0xab},
    {"guillemotright", 0xbb}, {"guilsinglleft", 0x2039}, {"guilsinglright", 0x203a}, {"h", 0x68}, {"hbar", 0x127},
    {"hcircumflex", 0x125}, {"heart", 0x2665}, {"hookabovecomb", 0x309}, {"house", 0x2302}, {"hungarumlaut", 0x2dd},
    {"hyphen", 0x2d}, {"i", 0x69}, {"iacute", 0xed}, {"ibreve", 0x12d}, {"icircumflex", 0xee}, {"idieresis", 0xef},
    {"igrave", 0xec}, {"ij", 0x133}, {"imacron", 0x12b}, {"infinity", 0x221e}, {"integral", 0x222b},
    {"integralbt", 0x2321}, {"integralex", 0x23ae}, {"integraltp", 0x2320}, {"intersection", 0x2229},
    {"invbullet", 0x25d8}, {"invcircle", 0x25d9}, {"invsmileface", 0x263b}, {"iogonek", 0x12f}, {"iota", 0x3b9},
    {"iotadieresis", 0x3ca}, {"iotadieresistonos", 0x390}, {"iotatonos", 0x3af}, {"itilde", 0x129}, {"j", 0x6a},
    {"jcircumflex", 0x135}, {"k", 0x6b}, {"kappa", 0x3ba}, {"kcedilla", 0x137}, {"kcommaaccent", 0x137},
    {"kgreenlandic", 0x138}, {"l", 0x6c}, {"lacute", 0x13a}, {"lambda", 0x3bb}, {"lcaron", 0x13e},
    {"lcedilla", 0x13c}, {"lcommaaccent", 0x13c}, {"ldot", 0x140}, {"less", 0x3c}, {"lessequal", 0x2264},
    {"lfblock", 0x258c}, {"lira", 0x20a4}, {"logicaland", 0x2227}, {"logicalnot", 0xac}, {"logicalor", 0x2228},
    {"longs", 0x17f}, {"lozenge", 0x25ca}, {"lslash", 0x142}, {"ltshade", 0x2591}, {"m", 0x6d}, {"macron", 0xaf},
    {"male", 0x2642}, {"middot", 0xb7}, {"minus", 0x2212}, {"minute", 0x2032}, {"mu", 0xb5}, {"mu1", 0xb5},
    {"mugreek", 0x3bc}, {"multiply", 0xd7}, {"musicalnote", 0x266a}, {"musicalnotedbl", 0x266b}, {"n", 0x6e},
    {"nacute", 0x144}, {"napostrophe", 0x149}, {"nbspace", 0xa0}, {"ncaron", 0x148}, {"ncedilla", 0x146},
    {"ncommaaccent", 0x146}, {"nine", 0x39}, {"nineinferior", 0x2089}, {"ninesuperior", 0x2079},
    {"nonbreakingspace", 0xa0}, {"notelement", 0x2209}, {"notequal", 0x2260}, {"notsubset", 0x2284},
    {"nsuperior", 0x207f}, {"ntilde", 0xf1}, {"nu", 0x3bd}, {"numbersign", 0x23}, {"numero", 0x2116}, {"o", 0x6f},
    {"oacute", 0xf3}, {"obreve", 0x14f}, {"ocircumflex", 0xf4}, {"odieresis", 0xf6}, {"oe", 0x153}, {"ogonek", 0x2db},
    {"ograve", 0xf2}, {"ohorn", 0x1a1}, {"ohungarumlaut", 0x151}, {"omacron", 0x14d}, {"omega", 0x3c9},
    {"omega1", 0x3d6}, {"omegatonos", 0x3ce}, {"omicron", 0x3bf}, {"omicrontonos", 0x3cc}, {"one", 0x31},
    {"onedotenleader", 0x2024}, {"oneeighth", 0x215b}, {"onehalf", 0xbd}, {"oneinferior", 0x2081},
    {"onequarter", 0xbc}, {"onesuperior", 0xb9}, {"onethird", 0x2153}, {"openbullet", 0x25e6}, {"ordfeminine", 0xaa},
    {"ordmasculine", 0xba}, {"orthogonal", 0x221f}, {"oslash", 0xf8}, {"oslashacute", 0x1ff}, {"otilde", 0xf5},
    {"overscore", 0xaf}, {"p", 0x70}, {"paragraph", 0xb6}, {"parenleft", 0x28}, {"parenleftbt", 0x239d},
    {"parenleftex", 0x239c}, {"parenlefttp", 0x239b}, {"parenright", 0x29}, {"parenrightbt", 0x23a0},
    {"parenrightex", 0x239f}, {"parenrighttp", 0x239e}, {"partialdiff", 0x2202}, {"percent", 0x25}, {"period", 0x2e},
    {"periodcentered", 0xb7}, {"perpendicular", 0x22a5}, {"perthousand", 0x2030}, {"peseta", 0x20a7}, {"phi", 0x3c6},
    {"phi1", 0x3d5}, {"pi", 0x3c0}, {"plus", 0x2b}, {"plusminus", 0xb1}, {"prescription", 0x211e},
    {"product", 0x220f}, {"propersubset", 0x2282}, {"propersuperset", 0x2283}, {"proportional", 0x221d},
    {"psi", 0x3c8}, {"q", 0x71}, {"question", 0x3f}, {"questiondown", 0xbf}, {"quotedbl", 0x22},
    {"quotedblbase", 0x201e}, {"quotedblleft", 0x201c}, {"quotedblright", 0x201d}, {"quoteleft", 0x2018},
    {"quotereversed", 0x201b}, {"quoteright", 0x2019}, {"quotesinglbase", 0x201a}, {"quotesingle", 0x27}, {"r", 0x72},
    {"racute", 0x155}, {"radical", 0x221a}, {"radicalex", 0x203e}, {"rcaron", 0x159}, {"rcedilla", 0x157},
    {"rcommaaccent", 0x157}, {"reflexsubset", 0x2286}, {"reflexsuperset", 0x2287}, {"registered", 0xae},
    {"registersans", 0xae}, {"registerserif", 0xae}, {"revlogicalnot", 0x2310}, {"rho", 0x3c1}, {"ring", 0x2da},
    {"rtblock", 0x2590}, {"rupiah", 0x20a8}, {"s", 0x73}, {"sacute", 0x15b}, {"scaron", 0x161}, {"scedilla", 0x15f},
    {"scircumflex", 0x15d}, {"scommaaccent", 0x219}, {"second", 0x2033}, {"section", 0xa7}, {"semicolon", 0x3b},
    {"seven", 0x37}, {"seveneighths", 0x215e}, {"seveninferior", 0x2087}, {"sevensuperior", 0x2077},
    {"sfthyphen", 0xad}, {"shade", 0x2592}, {"sigma", 0x3c3}, {"sigma1", 0x3c2}, {"similar", 0x223c}, {"six", 0x36},
    {"sixinferior", 0x2086}, {"sixsuperior", 0x2076}, {"slash", 0x2f}, {"smileface", 0x263a}, {"softhyphen", 0xad},
    {"space", 0x20}, {"spade", 0x2660}, {"sterling", 0xa3}, {"suchthat", 0x220b}, {"summation", 0x2211},
    {"sun", 0x263c}, {"t", 0x74}, {"tau", 0x3c4}, {"tbar", 0x167}, {"tcaron", 0x165}, {"tcedilla", 0x163},
    {"tcommaaccent", 0x163}, {"therefore", 0x2234}, {"theta", 0x3b8}, {"theta1", 0x3d1}, {"thorn", 0xfe},
    {"three", 0x33}, {"threeeighths", 0x215c}, {"threeinferior", 0x2083}, {"threequarters", 0xbe},
    {"threesuperior", 0xb3}, {"tilde", 0x2dc}, {"tildecomb", 0x303}, {"tonos", 0x384}, {"trademark", 0x2122},
    {"trademarksans", 0x2122}, {"trademarkserif", 0x2122}, {"triagdn", 0x25bc}, {"triaglf", 0x25c4},
    {"triagrt", 0x25ba}, {"triagup", 0x25b2}, {"two", 0x32}, {"twodotenleader", 0x2025}, {"twoinferior", 0x2082},
    {"twosuperior", 0xb2}, {"twothirds", 0x2154}, {"u", 0x75}, {"uacute", 0xfa}, {"ubreve", 0x16d},
    {"ucircumflex", 0xfb}, {"udieresis", 0xfc}, {"ugrave", 0xf9}, {"uhorn", 0x1b0}, {"uhungarumlaut", 0x171},
    {"umacron", 0x16b}, {"underscore", 0x5f}, {"underscoredbl", 0x2017}, {"union", 0x222a}, {"universal", 0x2200},
    {"uogonek", 0x173}, {"upblock", 0x2580}, {"upsilon", 0x3c5}, {"upsilondieresis", 0x3cb},
    {"upsilondieresistonos", 0x3b0}, {"upsilontonos", 0x3cd}, {"uring", 0x16f}, {"utilde", 0x169}, {"v", 0x76},
    {"w", 0x77}, {"wacute", 0x1e83}, {"wcircumflex", 0x175}, {"wdieresis", 0x1e85}, {"weierstrass", 0x2118},
    {"wgrave", 0x1e81}, {"x", 0x78}, {"xi", 0x3be}, {"y", 0x79}, {"yacute", 0xfd}, {"ycircumflex", 0x177},
    {"ydieresis", 0xff}, {"yen", 0xa5}, {"ygrave", 0x1ef3}, {"z", 0x7a}, {"zacute", 0x17a}, {"zcaron", 0x17e},
    {"zdotaccent", 0x17c}, {"zero", 0x30}, {"zeroinferior", 0x2080}, {"zerosuperior", 0x2070}, {"zeta", 0x3b6},
};

/* From code 32 on; a dot where there is none. */
static const char *const encoding_text[] = {
    [CT_STANDARD_ENCODING] =
    "space exclam quotedbl numbersign dollar percent ampersand quoteright parenleft parenright asterisk plus comma "
    "hyphen period slash zero one two three four five six seven eight nine colon semicolon less equal greater "
    "question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z bracketleft backslash bracketright asciicircum "
    "underscore quoteleft a b c d e f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright asciitilde . "
    ". . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . . exclamdown cent sterling fraction yen florin "
    "section currency quotesingle quotedblleft guillemotleft guilsinglleft guilsinglright fi fl . endash dagger "
    "daggerdbl periodcentered . paragraph bullet quotesinglbase quotedblbase quotedblright guillemotright ellipsis "
    "perthousand . questiondown . grave acute circumflex tilde macron breve dotaccent dieresis . ring cedilla . "
    "hungarumlaut ogonek caron emdash . . . . . . . . . . . . . . . . AE . ordfeminine . . . . Lslash Oslash OE "
    "ordmasculine . . . . . ae . . . dotlessi . . lslash oslash oe germandbls . . . . ",
    [CT_WINDOWS_ENCODING] =
    "space exclam quotedbl numbersign dollar percent ampersand quotesingle parenleft parenright asterisk plus comma "
    "hyphen period slash zero one two three four five six seven eight nine colon semicolon less equal greater "
    "question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z bracketleft backslash bracketright asciicircum "
    "underscore grave a b c d e f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright asciitilde "
    "bullet Euro bullet quotesinglbase florin quotedblbase ellipsis dagger daggerdbl circumflex perthousand Scaron "
    "guilsinglleft OE bullet Zcaron bullet bullet quoteleft quoteright quotedblleft quotedblright bullet endash "
    "emdash tilde trademark scaron guilsinglright oe bullet zcaron Ydieresis space exclamdown cent sterling "
    "currency yen brokenbar section dieresis copyright ordfeminine guillemotleft logicalnot hyphen registered "
    "macron degree plusminus twosuperior threesuperior acute mu paragraph periodcentered cedilla onesuperior "
    "ordmasculine guillemotright onequarter onehalf threequarters questiondown Agrave Aacute Acircumflex Atilde "
    "Adieresis Aring AE Ccedilla Egrave Eacute Ecircumflex Edieresis Igrave Iacute Icircumflex Idieresis Eth Ntilde "
    "Ograve Oacute Ocircumflex Otilde Odieresis multiply Oslash Ugrave Uacute Ucircumflex Udieresis Yacute Thorn "
    "germandbls agrave aacute acircumflex atilde adieresis aring ae ccedilla egrave eacute ecircumflex edieresis "
    "igrave iacute icircumflex idieresis eth ntilde ograve oacute ocircumflex otilde odieresis divide oslash ugrave "
    "uacute ucircumflex udieresis yacute thorn ydieresis ",
    [CT_MAC_ENCODING] =
    "space exclam quotedbl numbersign dollar percent ampersand quotesingle parenleft parenright asterisk plus comma "
    "hyphen period slash zero one two three four five six seven eight nine colon semicolon less equal greater "
    "question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z bracketleft backslash bracketright asciicircum "
    "underscore grave a b c d e f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright asciitilde . "
    "Adieresis Aring Ccedilla Eacute Ntilde Odieresis Udieresis aacute agrave acircumflex adieresis atilde aring "
    "ccedilla eacute egrave ecircumflex edieresis iacute igrave icircumflex idieresis ntilde oacute ograve "
    "ocircumflex odieresis otilde uacute ugrave ucircumflex udieresis dagger degree cent sterling section bullet "
    "paragraph germandbls registered copyright trademark acute dieresis notequal AE Oslash infinity plusminus "
    "lessequal greaterequal yen mu partialdiff summation product pi integral ordfeminine ordmasculine Omega ae "
    "oslash questiondown exclamdown logicalnot radical florin approxequal Delta guillemotleft guillemotright "
    "ellipsis space Agrave Atilde Otilde OE oe endash emdash quotedblleft quotedblright quoteleft quoteright divide "
    "lozenge ydieresis Ydieresis fraction currency guilsinglleft guilsinglright fi fl daggerdbl periodcentered "
    "quotesinglbase quotedblbase perthousand Acircumflex Ecircumflex Aacute Edieresis Egrave Iacute Icircumflex "
    "Idieresis Igrave Oacute Ocircumflex apple Ograve Uacute Ucircumflex Ugrave dotlessi circumflex tilde macron "
    "breve dotaccent ring cedilla hungarumlaut ogonek caron ",
    [CT_SYMBOL_ENCODING] =
    "space exclam universal numbersign existential percent ampersand suchthat parenleft parenright asteriskmath "
    "plus comma minus period slash zero one two three four five six seven eight nine colon semicolon less equal "
    "greater question congruent Alpha Beta Chi Delta Epsilon Phi Gamma Eta Iota theta1 Kappa Lambda Mu Nu Omicron "
    "Pi Theta Rho Sigma Tau Upsilon sigma1 Omega Xi Psi Zeta bracketleft therefore bracketright perpendicular "
    "underscore radicalex alpha beta chi delta epsilon phi gamma eta iota phi1 kappa lambda mu nu omicron pi theta "
    "rho sigma tau upsilon omega1 omega xi psi zeta braceleft bar braceright similar . . . . . . . . . . . . . . . "
    ". . . . . . . . . . . . . . . . . . Euro Upsilon1 minute lessequal fraction infinity florin club diamond heart "
    "spade arrowboth arrowleft arrowup arrowright arrowdown degree plusminus second greaterequal multiply "
    "proportional partialdiff bullet divide notequal equivalence approxequal ellipsis arrowvertex arrowhorizex "
    "carriagereturn aleph Ifraktur Rfraktur weierstrass circlemultiply circleplus emptyset intersection union "
    "propersuperset reflexsuperset notsubset propersubset reflexsubset element notelement angle gradient "
    "registerserif copyrightserif trademarkserif product radical dotmath logicalnot logicaland logicalor "
    "arrowdblboth arrowdblleft arrowdblup arrowdblright arrowdbldown lozenge angleleft registersans copyrightsans "
    "trademarksans summation parenlefttp parenleftex parenleftbt bracketlefttp bracketleftex bracketleftbt "
    "bracelefttp braceleftmid braceleftbt braceex . angleright integral integraltp integralex integralbt "
    "parenrighttp parenrightex parenrightbt bracketrighttp bracketrightex bracketrightbt bracerighttp bracerightmid "
    "bracerightbt . ",
};
/* The strings every CFF font shares, in the order of their numbers. */
static const char cff_text[] =
    ".notdef space exclam quotedbl numbersign dollar percent ampersand quoteright parenleft parenright asterisk "
    "plus comma hyphen period slash zero one two three four five six seven eight nine colon semicolon less equal "
    "greater question at A B C D E F G H I J K L M N O P Q R S T U V W X Y Z bracketleft backslash bracketright "
    "asciicircum underscore quoteleft a b c d e f g h i j k l m n o p q r s t u v w x y z braceleft bar braceright "
    "asciitilde exclamdown cent sterling fraction yen florin section currency quotesingle quotedblleft "
    "guillemotleft guilsinglleft guilsinglright fi fl endash dagger daggerdbl periodcentered paragraph bullet "
    "quotesinglbase quotedblbase quotedblright guillemotright ellipsis perthousand questiondown grave acute "
    "circumflex tilde macron breve dotaccent dieresis ring cedilla hungarumlaut ogonek caron emdash AE ordfeminine "
    "Lslash Oslash OE ordmasculine ae dotlessi lslash oslash oe germandbls onesuperior logicalnot mu trademark Eth "
    "onehalf plusminus Thorn onequarter divide brokenbar degree thorn threequarters twosuperior registered minus "
    "eth multiply threesuperior copyright Aacute Acircumflex Adieresis Agrave Aring Atilde Ccedilla Eacute "
    "Ecircumflex Edieresis Egrave Iacute Icircumflex Idieresis Igrave Ntilde Oacute Ocircumflex Odieresis Ograve "
    "Otilde Scaron Uacute Ucircumflex Udieresis Ugrave Yacute Ydieresis Zcaron aacute acircumflex adieresis agrave "
    "aring atilde ccedilla eacute ecircumflex edieresis egrave iacute icircumflex idieresis igrave ntilde oacute "
    "ocircumflex odieresis ograve otilde scaron uacute ucircumflex udieresis ugrave yacute ydieresis zcaron "
    "exclamsmall Hungarumlautsmall dollaroldstyle dollarsuperior ampersandsmall Acutesmall parenleftsuperior "
    "parenrightsuperior twodotenleader onedotenleader zerooldstyle oneoldstyle twooldstyle threeoldstyle "
    "fouroldstyle fiveoldstyle sixoldstyle sevenoldstyle eightoldstyle nineoldstyle commasuperior "
    "threequartersemdash periodsuperior questionsmall asuperior bsuperior centsuperior dsuperior esuperior "
    "isuperior lsuperior msuperior nsuperior osuperior rsuperior ssuperior tsuperior ff ffi ffl parenleftinferior "
    "parenrightinferior Circumflexsmall hyphensuperior Gravesmall Asmall Bsmall Csmall Dsmall Esmall Fsmall Gsmall "
    "Hsmall Ismall Jsmall Ksmall Lsmall Msmall Nsmall Osmall Psmall Qsmall Rsmall Ssmall Tsmall Usmall Vsmall "
    "Wsmall Xsmall Ysmall Zsmall colonmonetary onefitted rupiah Tildesmall exclamdownsmall centoldstyle Lslashsmall "
    "Scaronsmall Zcaronsmall Dieresissmall Brevesmall Caronsmall Dotaccentsmall Macronsmall figuredash "
    "hypheninferior Ogoneksmall Ringsmall Cedillasmall questiondownsmall oneeighth threeeighths fiveeighths "
    "seveneighths onethird twothirds zerosuperior foursuperior fivesuperior sixsuperior sevensuperior eightsuperior "
    "ninesuperior zeroinferior oneinferior twoinferior threeinferior fourinferior fiveinferior sixinferior "
    "seveninferior eightinferior nineinferior centinferior dollarinferior periodinferior commainferior Agravesmall "
    "Aacutesmall Acircumflexsmall Atildesmall Adieresissmall Aringsmall AEsmall Ccedillasmall Egravesmall "
    "Eacutesmall Ecircumflexsmall Edieresissmall Igravesmall Iacutesmall Icircumflexsmall Idieresissmall Ethsmall "
    "Ntildesmall Ogravesmall Oacutesmall Ocircumflexsmall Otildesmall Odieresissmall OEsmall Oslashsmall "
    "Ugravesmall Uacutesmall Ucircumflexsmall Udieresissmall Yacutesmall Thornsmall Ydieresissmall 001.000 001.001 "
    "001.002 001.003 Black Bold Book Light Medium Regular Roman Semibold ";

static const char *encodings[4][256];
const char *cff_standard_strings[391];
static pthread_once_t once = PTHREAD_ONCE_INIT;
static void split(const char *text, const char **out, int from, int to) {
    char *copy = strdup(text), *rest = copy;
    for (int i = from; i < to && copy; i++) {
        char *word = strsep(&rest, " ");
        out[i] = word && strcmp(word, ".") ? word : NULL;
    }
}
static void fill(void) {
    for (int i = 0; i < 4; i++) split(encoding_text[i], encodings[i], 32, 256);
    split(cff_text, cff_standard_strings, 0, 391);
}
__attribute__((constructor)) static void names_init(void) { pthread_once(&once, fill); }

const char *ct_encoding_name(enum ct_encoding e, int code) {
    pthread_once(&once, fill);
    return code >= 0 && code < 256 ? encodings[e][code] : NULL;
}
const char *ct_standard_name(int code) { return ct_encoding_name(CT_STANDARD_ENCODING, code); }

/* 0 for a name that tells nothing. A variant (`a.sc`) is its letter. */
uint32_t ct_name_unicode(const char *name) {
    char base[64];
    size_t n = strcspn(name, ".");
    if (!n || n >= sizeof base) return 0;
    memcpy(base, name, n);
    base[n] = 0;
    size_t lo = 0, hi = sizeof named / sizeof *named;
    while (lo < hi) {
        size_t mid = (lo + hi) / 2;
        int c = strcmp(base, named[mid].name);
        if (!c) return named[mid].unicode;
        if (c < 0) hi = mid;
        else lo = mid + 1;
    }
    /* uni20AC, perhaps with more characters after the first, or u1F600 */
    size_t skip = !strncmp(base, "uni", 3) ? 3 : base[0] == 'u' ? 1 : 0, digits = strspn(base + skip, "0123456789ABCDEF");
    if (!skip || digits < 4 || (skip == 1 && (digits > 6 || base[1 + digits]))) return 0;
    if (skip == 3) base[7] = 0;
    return (uint32_t)strtoul(base + skip, NULL, 16);
}
/* One name for the character, or NULL. */
const char *ct_unicode_name(uint32_t c) {
    for (int e = 0; e < 4; e++)
        for (int i = 32; i < 256; i++) {
            const char *name = ct_encoding_name((enum ct_encoding)e, i);
            if (name && ct_name_unicode(name) == c) return name;
        }
    for (size_t i = 0; i < sizeof named / sizeof *named; i++) if (named[i].unicode == c) return named[i].name;
    return NULL;
}
