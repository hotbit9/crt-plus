// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "codehighlighter.h"

#include "ColorScheme.h"

#include <QHash>
#include <QQuickTextDocument>
#include <QSet>
#include <QSyntaxHighlighter>
#include <QTextBlock>
#include <QTextCharFormat>
#include <QTextCursor>
#include <QTextDocument>
#include <QTextLayout>

#include <algorithm>
#include <cmath>

namespace {

// What a language's lines hold, for one scan of each line: its words that are
// keywords, how its comments and strings are written, and what else stands
// out in it. Not a parser: a line is read from left to right once, a comment
// or a string carried over to the next line only where the language has them
// span lines.
struct Language
{
    QSet<QString> keywords;
    bool keywordsAnyCase = false;   // PHP's: TRUE, Null, ECHO
    QStringList lineComments;       // "//", "#", ...
    bool hashAfterSpace = false;    // a shell's and YAML's #: a comment only at a word's start
    QString blockOpen, blockClose;  // "/*" "*/"
    QString quotes = QStringLiteral("\"'");
    bool templateStrings = false;   // JavaScript's `...${}...`, over lines
    bool tripleStrings = false;     // Python's """ and '''
    bool dollarVariables = false;   // $name: PHP's and a shell's
    bool atWords = false;           // Objective-C's @interface, a decorator's @name
    bool preprocessor = false;      // C's #include at a line's start
    bool keys = false;              // JSON's "key": and YAML's key:
    bool diff = false;              // a line by its first character
};

QSet<QString> words(const char *list)
{
    QSet<QString> out;
    const QStringList all = QString::fromLatin1(list).split(QLatin1Char(' '), Qt::SkipEmptyParts);
    for (const QString &w : all)
        out.insert(w);
    return out;
}

const char *const CWords = "auto break case char const continue default do double else enum extern float for goto if "
                           "inline int long register restrict return short signed sizeof static struct switch typedef "
                           "union unsigned void volatile while bool true false NULL";
const char *const CppWords = "alignas alignof and asm catch class constexpr consteval constinit co_await co_return "
                             "co_yield decltype delete explicit export final friend mutable namespace new noexcept "
                             "nullptr operator or override private protected public reinterpret_cast static_assert "
                             "static_cast dynamic_cast const_cast template this thread_local throw try typeid "
                             "typename using virtual";
const char *const ObjcWords = "@interface @implementation @end @property @synthesize @dynamic @protocol @selector "
                              "@class @optional @required @autoreleasepool @try @catch @finally @throw self super id "
                              "nil Nil YES NO instancetype nonatomic atomic strong weak copy assign readonly readwrite";
const char *const JavaWords = "abstract assert boolean break byte case catch char class const continue default do "
                              "double else enum extends final finally float for goto if implements import instanceof "
                              "int interface long native new package private protected public return short static "
                              "strictfp super switch synchronized this throw throws transient try void volatile while "
                              "true false null var record yield sealed permits";
const char *const KotlinWords = "as break class continue do else false for fun if in interface is null object package "
                                "return super this throw true try typealias typeof val var when while by catch "
                                "constructor init companion data enum override private protected public internal open "
                                "sealed suspend lateinit inline import";
const char *const SwiftWords = "associatedtype class deinit enum extension fileprivate func import init inout internal "
                               "let open operator private protocol public rethrows static struct subscript typealias "
                               "var break case continue default defer do else fallthrough for guard if in repeat "
                               "return switch where while as Any catch false is nil super self Self throw throws true "
                               "try async await actor some any weak lazy final override mutating";
const char *const GoWords = "break case chan const continue default defer else fallthrough for func go goto if import "
                            "interface map package range return select struct switch type var true false nil iota";
const char *const RustWords = "as async await break const continue crate dyn else enum extern false fn for if impl in "
                              "let loop match mod move mut pub ref return self Self static struct super trait true "
                              "type unsafe use where while";
const char *const CsWords = "abstract as base bool break byte case catch char checked class const continue decimal "
                            "default delegate do double else enum event explicit extern false finally fixed float for "
                            "foreach goto if implicit in int interface internal is lock long namespace new null object "
                            "operator out override params private protected public readonly ref return sbyte sealed "
                            "short sizeof stackalloc static string struct switch this throw true try typeof uint ulong "
                            "unchecked unsafe ushort using virtual void volatile while var async await";
const char *const ShellWords = "if then else elif fi case esac for select while until do done in function time return "
                               "exit export local readonly declare unset shift break continue source alias set eval "
                               "exec trap";
const char *const PythonWords = "False None True and as assert async await break class continue def del elif else "
                                "except finally for from global if import in is lambda nonlocal not or pass raise "
                                "return try while with yield match case self";
const char *const PhpWords = "abstract and array as break callable case catch class clone const continue declare "
                             "default do echo else elseif empty enddeclare endfor endforeach endif endswitch endwhile "
                             "enum extends final finally fn for foreach function global goto if implements include "
                             "include_once instanceof insteadof interface isset list match namespace new or print "
                             "private protected public readonly require require_once return static switch throw trait "
                             "try unset use var while xor yield true false null self parent";
const char *const JsWords = "break case catch class const continue debugger default delete do else export extends "
                            "finally for function if import in instanceof let new return super switch this throw try "
                            "typeof var void while with yield async await of true false null undefined static get set";
const char *const TsWords = "abstract as any boolean declare enum implements interface keyof namespace never number "
                            "private protected public readonly string symbol type unknown is infer satisfies";

Language cLike(const char *list, const char *more = nullptr)
{
    Language l;
    l.keywords = words(list);
    if (more)
        l.keywords.unite(words(more));
    l.lineComments = { QStringLiteral("//") };
    l.blockOpen = QStringLiteral("/*");
    l.blockClose = QStringLiteral("*/");
    return l;
}

// The languages known, by each name a fence may give them, in lower case.
const QHash<QString, Language> &languages()
{
    static const QHash<QString, Language> table = [] {
        QHash<QString, Language> t;
        auto add = [&t](const Language &l, std::initializer_list<const char *> names) {
            for (const char *n : names)
                t.insert(QString::fromLatin1(n), l);
        };
        Language c = cLike(CWords);
        c.preprocessor = true;
        add(c, { "c", "h" });
        Language cpp = cLike(CWords, CppWords);
        cpp.preprocessor = true;
        add(cpp, { "cpp", "c++", "cc", "cxx", "hpp", "hh", "hxx" });
        Language objc = cLike(CWords, ObjcWords);
        objc.preprocessor = true;
        objc.atWords = true;
        add(objc, { "objc", "objective-c", "objectivec", "m", "mm" });
        add(cLike(JavaWords), { "java" });
        add(cLike(KotlinWords), { "kotlin", "kt", "kts" });
        Language swift = cLike(SwiftWords);
        swift.atWords = true;
        add(swift, { "swift" });
        Language go = cLike(GoWords);
        go.quotes = QStringLiteral("\"'`");
        add(go, { "go", "golang" });
        add(cLike(RustWords), { "rust", "rs" });
        add(cLike(CsWords), { "cs", "csharp", "c#" });

        Language sh;
        sh.keywords = words(ShellWords);
        sh.lineComments = { QStringLiteral("#") };
        sh.hashAfterSpace = true;
        sh.dollarVariables = true;
        add(sh, { "sh", "bash", "zsh", "shell", "console", "shellsession", "ksh" });

        Language py;
        py.keywords = words(PythonWords);
        py.lineComments = { QStringLiteral("#") };
        py.tripleStrings = true;
        py.atWords = true;
        add(py, { "python", "py", "python3", "py3" });

        Language php = cLike(PhpWords);
        php.keywordsAnyCase = true;
        php.lineComments << QStringLiteral("#");
        php.dollarVariables = true;
        add(php, { "php" });

        Language js = cLike(JsWords);
        js.templateStrings = true;
        js.atWords = true;
        add(js, { "javascript", "js", "jsx", "mjs", "cjs" });
        Language ts = js;
        ts.keywords.unite(words(TsWords));
        add(ts, { "typescript", "ts", "tsx" });

        Language json;
        json.keywords = words("true false null");
        json.quotes = QStringLiteral("\"");
        json.keys = true;
        add(json, { "json", "json5" });
        Language jsonc = json;
        jsonc.lineComments = { QStringLiteral("//") };
        jsonc.blockOpen = QStringLiteral("/*");
        jsonc.blockClose = QStringLiteral("*/");
        add(jsonc, { "jsonc" });

        Language yaml;
        yaml.keywords = words("true false null yes no on off True False Null Yes No On Off TRUE FALSE NULL");
        yaml.lineComments = { QStringLiteral("#") };
        yaml.hashAfterSpace = true;
        yaml.keys = true;
        add(yaml, { "yaml", "yml" });

        Language diff;
        diff.diff = true;
        add(diff, { "diff", "patch" });
        return t;
    }();
    return table;
}

const Language *languageNamed(const QString &name)
{
    const auto &table = languages();
    auto it = table.constFind(name.trimmed().toLower());
    return it == table.constEnd() ? nullptr : &it.value();
}

QColor mixed(const QColor &a, const QColor &b, qreal t)
{
    return QColor::fromRgbF(a.redF() + (b.redF() - a.redF()) * t, a.greenF() + (b.greenF() - a.greenF()) * t,
                            a.blueF() + (b.blueF() - a.blueF()) * t);
}

// ---- the terminal's colors

qreal grayOf(qreal r, qreal g, qreal b) { return 0.21 * r + 0.72 * g + 0.04 * b; }

// The ANSI colors 0 to 7 and bright black as the pane's terminal draws them
// (`colors`, CodeHighlighter::terminalColors): its color scheme's, as they
// are where its profile keeps them so; else as the CRT's shader colors them
// (terminal_dynamic.frag's convertWithChroma), each the profile's text color
// from its background as far as the color is bright, its hue brought back as
// far as its chroma goes. Empty for none, or a scheme not found.
QList<QColor> drawnAnsi(const QVariantMap &colors)
{
    if (colors.isEmpty())
        return {};
    const Konsole::ColorScheme *scheme =
        Konsole::ColorSchemeManager::instance()->findColorScheme(colors.value(QStringLiteral("scheme")).toString());
    if (!scheme)
        return {};
    Konsole::ColorEntry table[TABLE_COLORS];
    scheme->getColorTable(table);
    QList<QColor> ansi;
    for (int k = 0; k < 8; k++)
        ansi << table[2 + k].color;
    ansi << table[2 + BASE_COLORS].color;
    if (colors.value(QStringLiteral("asIs")).toBool())
        return ansi;
    for (QColor &c : ansi)
        c = CodeHighlighter::throughScreen(c, colors);
    return ansi;
}

// Whether red to cyan in `ansi` are of several hues: of those with some
// color (their channels 0.12 apart), the hues are spread over 90 degrees or
// more (360 less the widest gap between them). Measured over the built-in
// profiles: 213 to 277 degrees for those whose terminals draw ANSI colors in
// their hues, 21 at most for those of one phosphor.
bool severalHues(const QList<QColor> &ansi)
{
    if (ansi.size() < 7)
        return false;
    QList<qreal> hues;
    for (int k = 1; k <= 6; k++) {
        const QColor &c = ansi.at(k);
        const qreal top = qMax(c.redF(), qMax(c.greenF(), c.blueF()));
        const qreal low = qMin(c.redF(), qMin(c.greenF(), c.blueF()));
        if (top - low >= 0.12)
            hues << c.hsvHueF() * 360;
    }
    if (hues.size() < 2)
        return false;
    std::sort(hues.begin(), hues.end());
    qreal widest = hues.first() + 360 - hues.last();
    for (qsizetype i = 1; i < hues.size(); i++)
        widest = qMax(widest, hues.at(i) - hues.at(i - 1));
    return 360 - widest >= 90;
}

// WCAG's relative luminance and contrast ratio.
qreal luminanceOf(const QColor &c)
{
    const auto linear = [](qreal x) { return x <= 0.04045 ? x / 12.92 : std::pow((x + 0.055) / 1.055, 2.4); };
    return 0.2126 * linear(c.redF()) + 0.7152 * linear(c.greenF()) + 0.0722 * linear(c.blueF());
}
qreal contrastOf(const QColor &a, const QColor &b)
{
    const qreal la = luminanceOf(a), lb = luminanceOf(b);
    return (qMax(la, lb) + 0.05) / (qMin(la, lb) + 0.05);
}

QColor keywordToneOf(const QColor &text, const QColor &back)
{
    return mixed(text, back.lightnessF() < 0.5 ? QColor(Qt::white) : QColor(Qt::black), 0.35);
}

// `color` brought toward `text` as little as it takes to read on `back` at
// 3:1, WCAG's least for large text: a terminal's blue, or its bright black,
// can be near its background.
QColor readableOn(const QColor &color, const QColor &text, const QColor &back)
{
    for (int step = 0; step <= 20; step++) {
        const QColor c = mixed(color, text, step / 20.0);
        if (contrastOf(c, back) >= 3.0)
            return c;
    }
    return text;
}

bool isWordChar(QChar c) { return c.isLetterOrNumber() || c == QLatin1Char('_'); }

// A type's name, as most code writes one: a capital first, lower case in it.
bool isTypeName(const QString &word)
{
    return word.size() > 1 && word.at(0).isUpper()
           && std::any_of(word.begin() + 1, word.end(), [](QChar c) { return c.isLower(); });
}

bool startsAt(const QString &text, int i, const QString &mark) { return QStringView(text).mid(i).startsWith(mark); }

class ToneHighlighter : public QSyntaxHighlighter
{
public:
    ToneHighlighter(const Language &language, QTextDocument *document)
        : QSyntaxHighlighter(document), m_lang(language)
    {
    }

    // The tones of `text` on `back`: none of them another hue. Keywords and
    // what else stands out (numbers, variables, keys, lines added) further
    // from the back than the text, keywords bold too; strings nearer it;
    // comments and lines taken away nearer still, comments italic; a type's
    // name as the text. With `ansi` (drawnAnsi(), of several hues) those of
    // the terminal instead, each read on `back` at 3:1 at least: keywords in
    // its blue, or its magenta where that reads better, numbers in its
    // yellow, types, variables and keys in its cyan, strings in its green,
    // comments in its bright black; a diff's lines added green, taken away
    // red, its hunks cyan. Bold and italic only in a font that has them
    // (`styled`). Each named by its role (QTextFormat::UserProperty), for
    // recolor() to find it in a block's.
    void setTones(const QColor &text, const QColor &back, bool styled, const QList<QColor> &ansi)
    {
        if (ansi.size() >= 9) {
            const auto read = [&](const QColor &c) { return readableOn(c, text, back); };
            const QColor &blue = ansi.at(4), &magenta = ansi.at(5);
            m_keyword = tone(Keyword, read(contrastOf(blue, back) >= contrastOf(magenta, back) ? blue : magenta));
            m_accent = tone(Accent, read(ansi.at(6)));
            m_number = tone(Number, read(ansi.at(3)));
            m_type = tone(Type, read(ansi.at(6)));
            m_string = tone(String, read(ansi.at(2)));
            m_comment = tone(Comment, read(ansi.at(8)));
            m_added = tone(Added, read(ansi.at(2)));
            m_removed = tone(Removed, read(ansi.at(1)));
            m_hunk = tone(Hunk, read(ansi.at(6)));
        } else {
            const QColor keyword = keywordToneOf(text, back);
            m_keyword = tone(Keyword, keyword);
            m_accent = tone(Accent, keyword);
            m_number = tone(Number, keyword);
            // The text's own color: no foreground of its own.
            m_type = QTextCharFormat();
            m_type.setProperty(QTextFormat::UserProperty, int(Type));
            m_string = tone(String, mixed(text, back, 0.25));
            m_comment = tone(Comment, mixed(text, back, 0.45));
            m_added = tone(Added, keyword);
            m_removed = tone(Removed, mixed(text, back, 0.45));
            m_hunk = tone(Hunk, mixed(text, back, 0.25));
        }
        if (styled) {
            // Bold, not DemiBold: a font with no bold face of its own, as
            // each one bundled is, is made bold only from Bold up, as wide as
            // its regular (measured); Menlo shows its Bold face for either.
            m_keyword.setFontWeight(QFont::Bold);
            m_comment.setFontItalic(true);
        }
        m_header = m_keyword;
    }

    // Every block's tones made those of the last setTones(), its text left
    // as it is. Not rehighlight(): that marks each block dirty on its own,
    // and the document, outside a change of its contents, lays itself out
    // again from that block for each, measured as many updates of the
    // layout as lines and 607 ms for 2,000 of them. QTextLayout::setFormats()
    // only adds its block to the edit block's change, which is laid out once
    // at its end; the highlighter's own pass, which that change sets off,
    // finds each block's formats as they now are.
    void recolor()
    {
        QTextDocument *doc = document();
        if (!doc)
            return;
        QTextCursor cursor(doc);
        cursor.beginEditBlock();
        for (QTextBlock block = doc->begin(); block.isValid(); block = block.next()) {
            QList<QTextLayout::FormatRange> ranges = block.layout()->formats();
            bool toned = false;
            for (QTextLayout::FormatRange &range : ranges) {
                const QTextCharFormat *now = toneOf(range.format.intProperty(QTextFormat::UserProperty));
                if (now) {
                    range.format = *now;
                    toned = true;
                }
            }
            if (toned)
                block.layout()->setFormats(ranges);
        }
        cursor.endEditBlock();
    }

protected:
    // A line's state carried to the next: in a block comment, in a string of
    // three quotes (Python's), in a template string (JavaScript's).
    enum State { Plain = -1, InComment = 1, InTripleDouble, InTripleSingle, InTemplate };

    void highlightBlock(const QString &text) override
    {
        if (m_lang.diff) {
            diffLine(text);
            return;
        }
        int state = previousBlockState() < 0 ? Plain : previousBlockState();
        const int n = text.size();
        int i = 0;
        bool lineStart = true;  // nothing but spaces before i
        while (i < n) {
            if (state == InComment) {
                const int end = text.indexOf(m_lang.blockClose, i);
                const int to = end < 0 ? n : end + m_lang.blockClose.size();
                setFormat(i, to - i, m_comment);
                i = to;
                if (end >= 0)
                    state = Plain;
                continue;
            }
            if (state == InTripleDouble || state == InTripleSingle) {
                const QString close = state == InTripleDouble ? QStringLiteral("\"\"\"") : QStringLiteral("'''");
                const int end = text.indexOf(close, i);
                const int to = end < 0 ? n : end + 3;
                setFormat(i, to - i, m_string);
                i = to;
                if (end >= 0)
                    state = Plain;
                continue;
            }
            if (state == InTemplate) {
                const int to = stringEnd(text, i, QLatin1Char('`'));
                setFormat(i, (to < 0 ? n : to) - i, m_string);
                i = to < 0 ? n : to;
                if (to >= 0)
                    state = Plain;
                continue;
            }
            const QChar c = text.at(i);
            if (c.isSpace()) {
                i++;
                continue;
            }
            if (lineComment(text, i)) {
                setFormat(i, n - i, m_comment);
                break;
            }
            if (!m_lang.blockOpen.isEmpty() && startsAt(text, i, m_lang.blockOpen)) {
                setFormat(i, m_lang.blockOpen.size(), m_comment);
                i += m_lang.blockOpen.size();
                state = InComment;
                continue;
            }
            if (m_lang.tripleStrings && (startsAt(text, i, QStringLiteral("\"\"\"")) || startsAt(text, i, QStringLiteral("'''")))) {
                state = c == QLatin1Char('"') ? InTripleDouble : InTripleSingle;
                setFormat(i, 3, m_string);
                i += 3;
                continue;
            }
            if (m_lang.templateStrings && c == QLatin1Char('`')) {
                setFormat(i, 1, m_string);
                i++;
                state = InTemplate;
                continue;
            }
            if (m_lang.quotes.contains(c)) {
                const int end = stringEnd(text, i + 1, c);
                const int to = end < 0 ? n : end;
                setFormat(i, to - i, m_lang.keys && isKey(text, to) ? m_accent : m_string);
                i = to;
                lineStart = false;
                continue;
            }
            if (m_lang.preprocessor && lineStart && c == QLatin1Char('#')) {
                int j = i + 1;
                while (j < n && text.at(j).isSpace())
                    j++;
                while (j < n && isWordChar(text.at(j)))
                    j++;
                setFormat(i, j - i, m_keyword);
                i = j;
                lineStart = false;
                continue;
            }
            if (m_lang.dollarVariables && c == QLatin1Char('$') && i + 1 < n) {
                int j = i + 1;
                if (text.at(j) == QLatin1Char('{')) {
                    const int close = text.indexOf(QLatin1Char('}'), j);
                    j = close < 0 ? n : close + 1;
                } else {
                    while (j < n && isWordChar(text.at(j)))
                        j++;
                }
                if (j > i + 1)
                    setFormat(i, j - i, m_accent);
                i = qMax(j, i + 1);
                lineStart = false;
                continue;
            }
            if (c.isDigit() && (i == 0 || !isWordChar(text.at(i - 1)))) {
                int j = i + 1;
                while (j < n && (isWordChar(text.at(j)) || (text.at(j) == QLatin1Char('.') && j + 1 < n && text.at(j + 1).isDigit())))
                    j++;
                setFormat(i, j - i, m_number);
                i = j;
                lineStart = false;
                continue;
            }
            if (isWordChar(c) || (m_lang.atWords && c == QLatin1Char('@') && i + 1 < n && text.at(i + 1).isLetter())) {
                int j = i + 1;
                while (j < n && (isWordChar(text.at(j)) || (m_lang.keys && text.at(j) == QLatin1Char('-'))))
                    j++;
                const QString word = text.mid(i, j - i);
                if (m_lang.keys && lineStart && isKey(text, j))
                    setFormat(i, j - i, m_accent);
                else if (isKeyword(word))
                    setFormat(i, j - i, m_keyword);
                else if (c == QLatin1Char('@'))
                    setFormat(i, j - i, m_accent);
                else if (isTypeName(word))
                    setFormat(i, j - i, m_type);
                i = j;
                lineStart = false;
                continue;
            }
            // A YAML list's dash keeps its key at the line's start.
            if (!(m_lang.keys && c == QLatin1Char('-')))
                lineStart = false;
            i++;
        }
        setCurrentBlockState(state);
    }

private:
    bool lineComment(const QString &text, int i) const
    {
        for (const QString &mark : m_lang.lineComments) {
            if (!startsAt(text, i, mark))
                continue;
            if (mark == QLatin1String("#") && m_lang.hashAfterSpace && i > 0 && !text.at(i - 1).isSpace())
                continue;
            return true;
        }
        return false;
    }
    // Past the quote that closes a string from `from`, a backslash escaping
    // the next character; -1 for none on this line.
    static int stringEnd(const QString &text, int from, QChar quote)
    {
        for (int i = from; i < text.size(); i++) {
            if (text.at(i) == QLatin1Char('\\'))
                i++;
            else if (text.at(i) == quote)
                return i + 1;
        }
        return -1;
    }
    // A key: a colon next, past spaces.
    static bool isKey(const QString &text, int from)
    {
        int i = from;
        while (i < text.size() && text.at(i) == QLatin1Char(' '))
            i++;
        return i < text.size() && text.at(i) == QLatin1Char(':');
    }
    bool isKeyword(const QString &word) const
    {
        return m_lang.keywords.contains(word) || (m_lang.keywordsAnyCase && m_lang.keywords.contains(word.toLower()));
    }
    void diffLine(const QString &text)
    {
        if (text.startsWith(QStringLiteral("+++")) || text.startsWith(QStringLiteral("---"))
            || text.startsWith(QStringLiteral("diff ")) || text.startsWith(QStringLiteral("index ")))
            setFormat(0, text.size(), m_header);
        else if (text.startsWith(QStringLiteral("@@")))
            setFormat(0, text.size(), m_hunk);
        else if (text.startsWith(QLatin1Char('+')))
            setFormat(0, text.size(), m_added);
        else if (text.startsWith(QLatin1Char('-')))
            setFormat(0, text.size(), m_removed);
    }

    enum Role { Keyword = 1, Accent, String, Comment, Removed, Number, Type, Added, Hunk };

    static QTextCharFormat tone(Role role, const QColor &color)
    {
        QTextCharFormat format;
        format.setForeground(color);
        format.setProperty(QTextFormat::UserProperty, int(role));
        return format;
    }
    const QTextCharFormat *toneOf(int role) const
    {
        switch (role) {
        case Keyword: return &m_keyword;
        case Accent: return &m_accent;
        case String: return &m_string;
        case Comment: return &m_comment;
        case Removed: return &m_removed;
        case Number: return &m_number;
        case Type: return &m_type;
        case Added: return &m_added;
        case Hunk: return &m_hunk;
        default: return nullptr;
        }
    }

    const Language m_lang;
    QTextCharFormat m_keyword, m_accent, m_string, m_comment, m_removed, m_header, m_number, m_type, m_added, m_hunk;
};

} // namespace

CodeHighlighter::CodeHighlighter(QObject *parent)
    : QObject(parent)
{
}

CodeHighlighter::~CodeHighlighter()
{
    // Not the document's: setDocument() does not take it. Deleting it takes
    // its colors off the document, which may outlive this.
    delete m_highlighter.data();
}

void CodeHighlighter::setDocument(QQuickTextDocument *document)
{
    if (m_document == document)
        return;
    m_document = document;
    rebuild();
    emit documentChanged();
}

void CodeHighlighter::setLanguage(const QString &language)
{
    if (m_language == language)
        return;
    m_language = language;
    rebuild();
    emit languageChanged();
}

void CodeHighlighter::setTextColor(const QColor &color)
{
    if (m_textColor == color)
        return;
    m_textColor = color;
    recolor();
    emit textColorChanged();
}

void CodeHighlighter::setBackColor(const QColor &color)
{
    if (m_backColor == color)
        return;
    m_backColor = color;
    recolor();
    emit backColorChanged();
}

void CodeHighlighter::setStyled(bool styled)
{
    if (m_styled == styled)
        return;
    m_styled = styled;
    recolor();
    emit styledChanged();
}

void CodeHighlighter::setTerminalColors(const QVariantMap &colors)
{
    if (m_terminalColors == colors)
        return;
    m_terminalColors = colors;
    const QList<QColor> ansi = terminalPalette(colors);
    const bool changed = ansi != m_palette;
    m_palette = ansi;
    if (changed)
        recolor();
    emit terminalColorsChanged();
    if (changed)
        emit paletteChanged();
}

QColor CodeHighlighter::throughScreen(const QColor &color, const QVariantMap &profile)
{
    const QColor font = profile.value(QStringLiteral("font")).value<QColor>();
    const QColor back = profile.value(QStringLiteral("back")).value<QColor>();
    const qreal chroma = profile.value(QStringLiteral("chroma")).toReal();
    const qreal fr = font.redF(), fg = font.greenF(), fb = font.blueF();
    const qreal r = color.redF(), g = color.greenF(), b = color.blueF(), gray = grayOf(r, g, b);
    // The shader's own sums, in its order, unclamped until the end.
    qreal outR = fr, outG = fg, outB = fb;
    if (chroma > 0) {
        const qreal d = qMax(gray, 0.0001);
        outR = fr + (r * fr / d - fr) * chroma;
        outG = fg + (g * fg / d - fg) * chroma;
        outB = fb + (b * fb / d - fb) * chroma;
    }
    return QColor::fromRgbF(qBound(0.0, back.redF() + (outR - back.redF()) * gray, 1.0),
                            qBound(0.0, back.greenF() + (outG - back.greenF()) * gray, 1.0),
                            qBound(0.0, back.blueF() + (outB - back.blueF()) * gray, 1.0));
}

QList<QColor> CodeHighlighter::terminalPalette(const QVariantMap &terminalColors)
{
    const QList<QColor> ansi = drawnAnsi(terminalColors);
    return severalHues(ansi) ? ansi : QList<QColor>();
}

QColor CodeHighlighter::readable(const QColor &color, const QColor &text, const QColor &back)
{
    return readableOn(color, text, back);
}

qreal CodeHighlighter::contrast(const QColor &a, const QColor &b)
{
    return contrastOf(a, b);
}

QColor CodeHighlighter::mix(const QColor &a, const QColor &b, qreal t)
{
    return mixed(a, b, t);
}

QColor CodeHighlighter::keywordTone(const QColor &text, const QColor &back)
{
    return keywordToneOf(text, back);
}

QVariantList CodeHighlighter::palette() const
{
    QVariantList out;
    for (const QColor &c : m_palette)
        out << c;
    return out;
}

void CodeHighlighter::rebuild()
{
    const bool was = active();
    // Deleting it takes its colors off the document (QSyntaxHighlighter's
    // setDocument(nullptr) in its destructor).
    delete m_highlighter.data();
    const Language *language = languageNamed(m_language);
    QTextDocument *document = m_document ? m_document->textDocument() : nullptr;
    if (language && document) {
        auto *h = new ToneHighlighter(*language, nullptr);
        h->setTones(m_textColor, m_backColor, m_styled, m_palette);
        // On a document with its text already, Qt colors it later through
        // rehighlight(), a layout for each block (ToneHighlighter::recolor());
        // CodePart sets both before its TextEdit has its text, which is then
        // colored as it is laid out.
        h->setDocument(document);
        m_highlighter = h;
    }
    if (was != active())
        emit activeChanged();
}

void CodeHighlighter::recolor()
{
    auto *h = static_cast<ToneHighlighter *>(m_highlighter.data());
    if (!h)
        return;
    // The tones at once, for any block laid out from now on; the blocks
    // already colored once the event loop is back. A look sets the text's
    // color and the back's one after the other, the back's twice on its way,
    // measured as three passes over every block for one change.
    h->setTones(m_textColor, m_backColor, m_styled, m_palette);
    if (m_recolorPending)
        return;
    m_recolorPending = true;
    QMetaObject::invokeMethod(this, &CodeHighlighter::recolorBlocks, Qt::QueuedConnection);
}

void CodeHighlighter::recolorBlocks()
{
    m_recolorPending = false;
    auto *h = static_cast<ToneHighlighter *>(m_highlighter.data());
    if (!h)
        return;
    h->recolor();
    emit recolored();
}
