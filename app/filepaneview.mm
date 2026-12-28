// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#include "filepaneview.h"
#include "codehighlighter.h"
#include "file_save.h"
#include "fileexplorer.h"
#include "nativewebview.h"
#include "optiongrip.h"

#include <QDeadlineTimer>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QGuiApplication>
#include <QHash>
#include <QJsonDocument>
#include <QJsonParseError>
#include <QLocale>
#include <QPainter>
#include <QPainterPath>
#include <QPointer>
#include <QQuickWindow>
#include <QRegularExpression>
#include <QResource>
#include <QSGOpacityNode>
#include <QSGSimpleTextureNode>
#include <QSGTexture>
#include <QSet>
#include <QScopedValueRollback>
#include <QSettings>
#include <QStringList>
#include <QStyleHints>
#include <QVariantMap>
#include <QTimer>

#include <CommonCrypto/CommonDigest.h>
#include <algorithm>
#include <climits>
#include <cmath>
#include <cstdlib>
#include <fcntl.h>
#include <optional>
#include <sys/stat.h>
#include <unistd.h>
#include <vector>

#import <AppKit/AppKit.h>
#import <CoreText/CoreText.h>
#import <ImageIO/ImageIO.h>
#import <PDFKit/PDFKit.h>
#import <Quartz/Quartz.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <WebKit/WebKit.h>

// ---- as NativeWebView's (nativewebview.mm) --------------------------------------

// How far left of the window a hidden native view sits (syncNativeFrame): AppKit
// still hands a hidden view the drags over it, which belong to the terminals
// it covered.
static const CGFloat OffWindowGap = 100000;

// `r`, in the scene's coordinates (from the top left), in `host`'s.
static NSRect hostRect(NSView *host, const QRectF &r)
{
    return host.isFlipped ? NSMakeRect(r.x(), r.y(), r.width(), r.height())
                          : NSMakeRect(r.x(), NSHeight(host.bounds) - r.y() - r.height(), r.width(), r.height());
}

// `r` from a whole device pixel at its top left, `px` of them a point, whole
// points in size, and covering it; `r` itself when that leaves no size.
static QRectF onDevicePixels(const QRectF &r, double px)
{
    const double left = std::floor(r.x() * px) / px;
    const double top = std::floor(r.y() * px) / px;
    const double width = std::ceil(r.x() + r.width() - left - 1e-6);
    const double height = std::ceil(r.y() + r.height() - top - 1e-6);
    return width > 0 && height > 0 ? QRectF(left, top, width, height) : r;
}

static QImage imageFromCG(CGImageRef cg)
{
    const size_t w = CGImageGetWidth(cg), h = CGImageGetHeight(cg);
    if (!w || !h)
        return QImage();
    QImage img(int(w), int(h), QImage::Format_ARGB32_Premultiplied);
    img.fill(Qt::transparent);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef ctx = CGBitmapContextCreate(img.bits(), w, h, 8, size_t(img.bytesPerLine()), space,
                                             kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (!ctx)
        return QImage();
    CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), cg);
    CGContextRelease(ctx);
    return img;
}

// Clears what lies outside a rounded rectangle the size of the image, of
// radius pixels.
static void cutCorners(QImage &img, qreal radius)
{
    if (img.isNull() || radius <= 0)
        return;
    QPainterPath outside;
    outside.addRect(img.rect());
    QPainterPath inside;
    inside.addRoundedRect(QRectF(img.rect()), radius, radius);
    QPainter p(&img);
    p.setRenderHint(QPainter::Antialiasing);
    p.setCompositionMode(QPainter::CompositionMode_Clear);
    p.fillPath(outside.subtracted(inside), Qt::transparent);
}

// ---- small helpers ----------------------------------------------------------------

// Whether the person asked for less motion (System Settings > Accessibility >
// Display > Reduce Motion): then what slides, fades or eases elsewhere
// changes at once.
static BOOL reducesMotion()
{
    return NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
}

// Whether `view`'s window is on screen and not covered: a display link
// gives no frame to one that is not (measured: none with the display
// asleep), so what would ease there is done at once instead.
static BOOL inSight(NSView *view)
{
    return view.window && (view.window.occlusionState & NSWindowOcclusionStateVisible);
}

// `view` faded to `opacity` in about a seventh of a second, easing in and
// out, from where it is now (a fade turned round goes back from there), then
// `done`, if it was not turned round meanwhile; at once with Reduce Motion
// or out of sight. Core Animation's own, set on the view's layer: measured,
// the view's animator gave a view just shown no fade in.
static void fadeView(NSView *view, CGFloat opacity, void (^done)(void))
{
    CALayer *layer = view.layer;
    const float from = layer.presentationLayer ? layer.presentationLayer.opacity : float(view.alphaValue);
    view.alphaValue = opacity;
    if (!layer || !inSight(view) || reducesMotion() || std::abs(from - float(opacity)) < 1e-3) {
        [layer removeAnimationForKey:@"fade"];
        if (done)
            done();
        return;
    }
    CABasicAnimation *fade = [CABasicAnimation animationWithKeyPath:@"opacity"];
    fade.fromValue = @(from);
    fade.toValue = @(float(opacity));
    fade.duration = 0.15 * std::abs(float(opacity) - from);
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [CATransaction begin];
    [CATransaction setCompletionBlock:done];
    [layer addAnimation:fade forKey:@"fade"];
    [CATransaction commit];
}

// What `view` shows next cross-faded from what it shows now, in about a
// seventh of a second: called just before it changes. Not while it is out of
// sight, nor with Reduce Motion.
static void crossFade(NSView *view)
{
    if (!view.layer || !inSight(view) || view.hiddenOrHasHiddenAncestor || reducesMotion())
        return;
    CATransition *fade = [CATransition animation];
    fade.type = kCATransitionFade;
    fade.duration = 0.15;
    fade.timingFunction = [CAMediaTimingFunction functionWithName:kCAMediaTimingFunctionEaseInEaseOut];
    [view.layer addAnimation:fade forKey:@"crossFade"];
}

// Core Animation's ease-in-ease-out curve, the control points (0.42, 0) and
// (0.58, 1), at `x` from 0 to 1: the curve's parameter for `x` found by
// halving, its height there.
static double easeInOut(double x)
{
    const auto bezier = [](double u, double p1, double p2) {
        return 3 * (1 - u) * (1 - u) * u * p1 + 3 * (1 - u) * u * u * p2 + u * u * u;
    };
    double lo = 0, hi = 1;
    for (int i = 0; i < 24; ++i) {
        const double u = (lo + hi) / 2;
        (bezier(u, 0.42, 0.58) < x ? lo : hi) = u;
    }
    return bezier((lo + hi) / 2, 0, 1);
}

// A change eased in and out over `time` seconds, a frame at a time, in step
// with the display `view` is on: `step` given how far along it is, 0 to 1,
// on the curve above, ending with 1, then `done`. Out of sight when it
// starts (a frozen pane's view is hidden), it starts at its first frame,
// once in sight. It keeps itself (its display link retains it) until it is
// done or stopped; whoever started it keeps it to stop it.
@interface CRTEase : NSObject
{
    CADisplayLink *link;   // retained
    CFTimeInterval start, time;
    void (^step)(double);  // copied
    void (^done)(void);    // copied, or nil
}
+ (CRTEase *)easeIn:(NSView *)view time:(CFTimeInterval)time step:(void (^)(double))step done:(void (^)(void))done;
- (void)stop;
@end

@implementation CRTEase
+ (CRTEase *)easeIn:(NSView *)view time:(CFTimeInterval)time step:(void (^)(double))step done:(void (^)(void))done
{
    CRTEase *ease = [[[CRTEase alloc] init] autorelease];
    ease->start = view.hiddenOrHasHiddenAncestor ? 0 : CACurrentMediaTime();
    ease->time = std::max<CFTimeInterval>(time, 0.001);
    ease->step = [step copy];
    ease->done = [done copy];
    ease->link = [[view displayLinkWithTarget:ease selector:@selector(frame:)] retain];
    [ease->link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    return ease;
}

- (void)frame:(CADisplayLink *)sender
{
    (void)sender;
    if (start <= 0)
        start = CACurrentMediaTime();
    if (!step)
        return;
    const double x = (CACurrentMediaTime() - start) / time;
    // `step` or `done` may stop it, letting go of the blocks and the link
    // of it: all three kept until they are through.
    [self retain];
    void (^stepping)(double) = [[step retain] autorelease];
    if (x < 1) {
        stepping(easeInOut(x));
    } else {
        void (^finished)(void) = [[done retain] autorelease];
        stepping(1);
        [self stop];
        if (finished)
            finished();
    }
    [self release];
}

- (void)stop
{
    [link invalidate];
    [link release];
    link = nil;
    [step release];
    step = nil;
    [done release];
    done = nil;
}

- (void)dealloc
{
    [self stop];
    [super dealloc];
}
@end

static NSColor *nsColor(const QColor &c)
{
    const QColor s = c.toRgb();
    return [NSColor colorWithSRGBRed:s.redF() green:s.greenF() blue:s.blueF() alpha:s.alphaF()];
}

static QString expandedPath(const QString &path)
{
    QString p = path.trimmed();
    if (p.startsWith(QLatin1String("file://")))
        p = QUrl(p).toLocalFile();
    if (p == QLatin1String("~") || p.startsWith(QLatin1String("~/")))
        p = QDir::homePath() + p.mid(1);
    return p.isEmpty() ? p : QFileInfo(p).absoluteFilePath();
}

static FilePaneView::DiskVersion versionOf(const struct stat &st)
{
    return {quint64(st.st_ino), qint64(st.st_size),
            qint64(st.st_mtimespec.tv_sec) * 1000000000LL + qint64(st.st_mtimespec.tv_nsec)};
}

// The file at `path` as it is on disk now; none when it is not there.
static std::optional<FilePaneView::DiskVersion> diskVersion(const QString &path)
{
    struct stat st;
    if (::stat(QFile::encodeName(path).constData(), &st) != 0)
        return std::nullopt;
    return versionOf(st);
}

// The file at `real` (realPath) opened to be read, `*st` what it was then; nil,
// `*error` saying why, when it cannot be, or is no regular file. The system
// itself refuses a symbolic link anywhere on the way: one put there since the
// path was looked at leads to nothing read here.
static NSFileHandle *openedFile(const QString &real, struct stat *st, NSError **error)
{
    // A pipe put there would hold the app until its other end is opened.
    const int fd = ::open(QFile::encodeName(real).constData(), O_RDONLY | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW_ANY);
    const int problem = fd < 0 || ::fstat(fd, st) != 0 ? errno : S_ISREG(st->st_mode) ? 0 : EFTYPE;
    if (problem) {
        if (fd >= 0)
            ::close(fd);
        if (error)
            *error = [NSError errorWithDomain:NSPOSIXErrorDomain code:problem userInfo:nil];
        return nil;
    }
    ::fcntl(fd, F_SETFL, 0);   // a slow disk is waited for
    return [[[NSFileHandle alloc] initWithFileDescriptor:fd closeOnDealloc:YES] autorelease];
}

// What tells a file's bytes from others (measured: 3 ms for 10 MB).
static QByteArray digestOf(NSData *data)
{
    QByteArray digest(CC_SHA256_DIGEST_LENGTH, Qt::Uninitialized);
    CC_SHA256(data.bytes, CC_LONG(data.length), reinterpret_cast<unsigned char *>(digest.data()));
    return digest;
}

// A link clicked in a file: a web page or a mail address opens in the default
// app for it, any other address nowhere. macOS would take them all: a file's
// starts the program it names, and other schemes reach apps that act on them
// without asking.
static void openLink(NSURL *url)
{
    if ([@[@"http", @"https", @"mailto"] containsObject:url.scheme.lowercaseString ?: @""])
        [[NSWorkspace sharedWorkspace] openURL:url];
}

// What `open` gives, run on another thread so that the app waits for it no
// longer than OpenPatience. Nil when it gives nothing, or not in time, which
// `*late` then says: what it gives after that goes away.
static id openedInTime(id (^open)(const QDeadlineTimer &patience), bool *late)
{
    NSMutableArray *opened = [NSMutableArray array];
    const QDeadlineTimer patience(FilePaneView::OpenPatience);
    dispatch_semaphore_t done = dispatch_semaphore_create(0);
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INTERACTIVE, 0), ^{
        @autoreleasepool {
            if (id thing = open(patience))
                [opened addObject:thing];
        }
        dispatch_semaphore_signal(done);
    });
    const bool ended =
        dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, FilePaneView::OpenPatience * NSEC_PER_MSEC)) == 0;
    dispatch_release(done);
    id thing = ended ? opened.firstObject : nil;
    *late = !ended || (!thing && patience.hasExpired());
    return thing;
}

static QString takesTooLong(const QString &title)
{
    return FilePaneView::tr("“%1” takes too long to open: it may be damaged, have very many pages, or be on a "
                            "slow disk.").arg(title);
}

// ---- where the lines start -----------------------------------------------------------

namespace {
std::vector<double> lineShares(NSString *text, NSFont *font);
double fullestView(const std::vector<double> &shares);

// The index of each line's first character, kept as the text is edited
// (textStorage:didProcessEditing:), for the line numbers, Go to Line and the
// line count without a scan of the whole text at each key. With it, what each
// line takes up, so that an edit has only its own lines looked at (linesFit:).
class LineIndex
{
public:
    // Characters `range` are new, in place of range.length - delta old ones:
    // the starts before it stay, those it held are found again in it, and
    // those after it move by delta.
    void edited(NSString *text, NSRange range, NSInteger delta)
    {
        const NSUInteger from = range.location;
        const NSUInteger oldEnd = from + NSUInteger(NSInteger(range.length) - delta);
        std::vector<NSUInteger> middle;
        scan(text, from, range.length, middle);
        auto first = std::upper_bound(m_starts.begin(), m_starts.end(), from);
        auto last = std::upper_bound(first, m_starts.end(), oldEnd);
        for (auto it = last; it != m_starts.end(); ++it)
            *it = NSUInteger(NSInteger(*it) + delta);
        if (!m_shares.empty()) {
            const auto next = m_shares.begin() + (first - m_starts.begin());
            *(next - 1) = NotKnown;
            m_shares.insert(m_shares.erase(next, next + (last - first)), middle.size(), NotKnown);
        }
        const auto at = m_starts.erase(first, last);
        m_starts.insert(at, middle.begin(), middle.end());
    }
    NSUInteger count() const { return NSUInteger(m_starts.size()); }
    // The line (from 0) character `index` is on.
    NSUInteger lineOf(NSUInteger index) const
    {
        return NSUInteger(std::upper_bound(m_starts.begin(), m_starts.end(), index) - m_starts.begin()) - 1;
    }
    NSUInteger startOf(NSUInteger line) const { return m_starts[std::min<size_t>(line, m_starts.size() - 1)]; }
    // Where `line` ends in a text of `length` characters, its newline left out.
    NSUInteger endOf(NSUInteger line, NSUInteger length) const
    {
        return line + 1 < count() ? startOf(line + 1) - 1 : length;
    }
    // What each of lines [from, to) of `text` takes up in `font`, looked at
    // once and kept until the line is edited, or all are forgotten. One that
    // has \r in it is several to macOS (lineShares): what the fullest view of
    // those takes up.
    std::vector<double> shares(NSString *text, NSFont *font, NSUInteger from, NSUInteger to)
    {
        m_shares.resize(m_starts.size(), NotKnown);
        for (NSUInteger line = from; line < to; ++line) {
            const NSUInteger start = startOf(line);
            if (m_shares[line] == NotKnown)
                m_shares[line] = fullestView(
                    lineShares([text substringWithRange:NSMakeRange(start, endOf(line, text.length) - start)], font));
        }
        return {m_shares.begin() + from, m_shares.begin() + to};
    }
    void forgetShares() { m_shares.clear(); }

private:
    static void scan(NSString *text, NSUInteger from, NSUInteger length, std::vector<NSUInteger> &out)
    {
        unichar buf[4096];
        for (NSUInteger done = 0; done < length;) {
            const NSUInteger n = std::min<NSUInteger>(4096, length - done);
            [text getCharacters:buf range:NSMakeRange(from + done, n)];
            for (NSUInteger i = 0; i < n; ++i) {
                if (buf[i] == '\n')
                    out.push_back(from + done + i + 1);
            }
            done += n;
        }
    }
    static constexpr double NotKnown = -1;
    std::vector<NSUInteger> m_starts{0};
    std::vector<double> m_shares;   // none until they are asked for
};

// The column (from 0) character `at` is at in the line starting at
// `lineStart`, a tab reaching the next multiple of `tabWidth`. Past
// ColumnScanLimit characters into a line (a minified file's one line),
// characters are counted, tabs as one.
constexpr NSUInteger ColumnScanLimit = 100000;
NSUInteger displayColumn(NSString *text, NSUInteger lineStart, NSUInteger at, int tabWidth)
{
    if (at <= lineStart)
        return 0;
    if (at - lineStart > ColumnScanLimit)
        return at - lineStart;
    const NSUInteger width = NSUInteger(std::max(1, tabWidth));
    std::vector<unichar> buf(at - lineStart);
    [text getCharacters:buf.data() range:NSMakeRange(lineStart, at - lineStart)];
    NSUInteger column = 0;
    for (unichar c : buf) {
        if (c == '\t')
            column = (column / width + 1) * width;
        else if (c < 0xDC00 || c > 0xDFFF)   // not a surrogate pair's second half
            ++column;
    }
    return column;
}

// Between the parts a line too long to show whole is cut in (longLineCuts): to
// macOS a paragraph's end, so that each is laid out by itself, but no line of
// its own to the line numbers (LineIndex).
NSString *const PartSeparator = @"\u2029";

// What the status bar counts: characters (Unicode scalars, line breaks
// too) and words (runs of what is not white space, as wc counts them), the
// cuts of a text shown in parts left out.
struct TextCounts
{
    qint64 characters = 0;
    qint64 words = 0;
};

inline bool isWhiteSpace(unichar c)
{
    return c == ' ' || (c >= 0x09 && c <= 0x0D) || c == 0x85 || c == 0xA0 || c == 0x1680
        || (c >= 0x2000 && c <= 0x200A) || c == 0x2028 || c == 0x2029 || c == 0x202F || c == 0x205F
        || c == 0x3000;
}

TextCounts countText(NSString *text, NSRange range, bool inParts)
{
    TextCounts counts;
    unichar buf[16384];
    bool inWord = false;
    for (NSUInteger done = 0; done < range.length;) {
        const NSUInteger n = std::min<NSUInteger>(16384, range.length - done);
        [text getCharacters:buf range:NSMakeRange(range.location + done, n)];
        for (NSUInteger i = 0; i < n; ++i) {
            const unichar c = buf[i];
            if (inParts && c == [PartSeparator characterAtIndex:0])
                continue;
            if (c < 0xDC00 || c > 0xDFFF)
                ++counts.characters;
            const bool space = isWhiteSpace(c);
            if (!space && !inWord)
                ++counts.words;
            inWord = !space;
        }
        done += n;
    }
    return counts;
}

// How a text is indented, from its first lines: with tabs, or with spaces
// and how many a level (the most frequent step between one line's indent
// and the next's); `found` false when no line is.
struct Indentation
{
    bool spaces = false;
    int width = 4;
    bool found = false;
};

Indentation detectIndentation(NSString *text)
{
    Indentation out;
    const NSUInteger length = std::min<NSUInteger>(text.length, 256 * 1024);
    std::vector<unichar> buf(length);
    [text getCharacters:buf.data() range:NSMakeRange(0, length)];
    int tabLines = 0, spaceLines = 0, lines = 0;
    int steps[9] = {};
    int previous = 0;
    for (NSUInteger i = 0; i < length && lines < 2000; ++lines) {
        NSUInteger k = i;
        while (k < length && buf[k] == ' ')
            ++k;
        const int spaces = int(k - i);
        NSUInteger end = k;
        while (end < length && buf[end] != '\n')
            ++end;
        const bool blank = k == end || (k < length && (buf[k] == '\r'));
        if (k < length && buf[k] == '\t' && spaces == 0) {
            ++tabLines;
        } else if (!blank && !(k < length && buf[k] == '*')) {   // not a /* */ comment's " * " line
            if (spaces > 0)
                ++spaceLines;
            const int step = std::abs(spaces - previous);
            if (step >= 2 && step <= 8)
                ++steps[step];
            previous = spaces;
        }
        i = end + 1;
    }
    if (tabLines == 0 && spaceLines == 0)
        return out;
    out.found = true;
    if (tabLines > spaceLines)
        return out;
    out.spaces = true;
    int best = 0;
    for (int width : {4, 2, 8, 3}) {   // a tie goes to the first
        if (steps[width] > steps[best])
            best = width;
    }
    out.width = best ? best : 4;
    return out;
}

// How much of a text that can be shown as it is a line takes up, 1 being all
// of it, given its characters in turn (add). macOS lays a line out whole,
// wrapped or not, on the main thread, and several times as a file opens. The
// time grows with the line's length for characters the font has, but with the
// square of their number for the others, for tabs, and for what reads from
// right to left, which is the whole of a line that starts so. It does too for
// marks and joiners, drawn with the characters about them, but only those
// that follow one another: two plain characters end such a run.
struct LineShare
{
    static constexpr double PlainMost = 12000000;
    static constexpr double SlowMost = 25000;

    double plain = 0;
    double slow = 0;
    double joined = 0;      // the run of marks and joiners, by weight
    double ended = 0;       // the runs before it, each squared
    bool directed = false;  // it had a letter: the first gives it its direction
    bool leftward = false;
    bool plainLast = false;

    void add(char32_t c, bool inFont)
    {
        const QChar::Direction d = QChar::direction(c);
        const bool fromRight = d == QChar::DirR || d == QChar::DirAL;
        leftward = leftward || (fromRight && !directed) || d == QChar::DirRLE || d == QChar::DirRLO || d == QChar::DirRLI;
        directed = directed || fromRight || d == QChar::DirL;
        const bool mark = QChar::isMark(c);
        if (c == 0x034F || c == 0x200D || (mark && c >= 0x0900)) {
            joined += 8;
            plainLast = false;
            return;
        }
        plain += mark ? 40 : 1;
        const bool isSlow = leftward || fromRight || !inFont || c == '\t';
        slow += isSlow;
        const bool isPlain = !isSlow && c != ' ';
        if (isPlain && plainLast) {
            ended += joined * joined;
            joined = 0;
        }
        plainLast = isPlain;
    }
    double share() const
    {
        return plain / PlainMost + (slow * slow + joined * joined + ended) / (SlowMost * SlowMost);
    }
};

// The most lines a view holds, about: so many that follow one another may take
// up 1 together, and each line of a text that has more is cut in parts of 1
// over this.
constexpr size_t ViewLines = 100;

// `each` is given the characters of `text` in turn: where one is, what it is,
// and whether `font` has it.
template <class Each>
void eachCharacter(NSString *text, NSFont *font, Each each)
{
    const auto inFont = (CFCharacterSetRef)font.coveredCharacterSet;
    const NSUInteger length = text.length;
    CFStringInlineBuffer buffer;
    CFStringInitInlineBuffer((CFStringRef)text, &buffer, CFRangeMake(0, CFIndex(length)));
    for (NSUInteger i = 0; i < length; ++i) {
        const NSUInteger at = i;
        char32_t c = CFStringGetCharacterFromInlineBuffer(&buffer, CFIndex(i));
        if (QChar::isHighSurrogate(c) && i + 1 < length) {
            const unichar low = CFStringGetCharacterFromInlineBuffer(&buffer, CFIndex(i + 1));
            if (QChar::isLowSurrogate(low)) {
                c = QChar::surrogateToUcs4(char16_t(c), low);
                ++i;
            }
        }
        each(at, c, c < 0x80 || CFCharacterSetIsLongCharacterMember(inFont, c));
    }
}

// What each line of `text` takes up in `font`. One ends at \r too, as macOS
// lays it out: a paste may bring some (writeText).
std::vector<double> lineShares(NSString *text, NSFont *font)
{
    std::vector<double> shares;
    LineShare line;
    eachCharacter(text, font, [&](NSUInteger, char32_t c, bool inFont) {
        if (c == '\n' || c == '\r') {
            shares.push_back(line.share());
            line = LineShare();
        } else {
            line.add(c, inFont);
        }
    });
    shares.push_back(line.share());
    return shares;
}

// The most that ViewLines lines in a row, of those taking up `shares`, take up
// together: over 1, they are too long to show whole.
double fullestView(const std::vector<double> &shares)
{
    double most = 0, inView = 0;
    for (size_t i = 0; i < shares.size(); ++i) {
        inView += shares[i] - (i < ViewLines ? 0 : shares[i - ViewLines]);
        most = std::max(most, inView);
    }
    return most;
}

// Where the long lines of `text` are cut to show it in `font`; none when it
// can be shown as it is.
std::vector<NSUInteger> longLineCuts(NSString *text, NSFont *font)
{
    std::vector<NSUInteger> cuts;
    if (fullestView(lineShares(text, font)) <= 1)
        return cuts;
    LineShare part;
    eachCharacter(text, font, [&](NSUInteger at, char32_t c, bool inFont) {
        if (c == '\n') {
            part = LineShare();
            return;
        }
        if (part.share() > 1.0 / ViewLines) {
            cuts.push_back(at);
            part = LineShare();
        }
        part.add(c, inFont);
    });
    return cuts;
}

// ---- syntax colors ------------------------------------------------------------------
//
// Only the lines in view are colored, again as they scroll into view or are
// edited, as temporary attributes of the layout manager, which neither change
// the text nor its undo. A comment or string that began above them is told by
// looking back at most LookBack characters for where it opened.
//
// A language is a table, a Syntax filled in syntaxFor, which one scanner
// (scanCode) reads: adding a language is adding its table and its file names
// in languageOf. XML and HTML have a scanner of their own (scanXml), which
// hands a page's scripts, styles and PHP to scanCode, as has Markdown.

enum HighlightStyle { Plain, Comment, String, Number, Keyword, Key, Tag, Attr, Literal, Heading, Variable, Type, Directive,
                      StyleCount };

struct Span
{
    NSUInteger at;
    NSUInteger length;
    HighlightStyle style;
};

// A comment from `open` to `close`, over lines.
struct BlockComment
{
    QString open, close;
    bool nested = false;    // an `open` in it opens one more (Haskell, Rust, Swift)
    bool lineStart = false; // both only at a line's start, the closing line all comment (Ruby's =begin, Perl's POD)
};

struct Syntax
{
    // Comments
    QStringList lineComments;      // to the line's end
    QStringList commentWords;      // words that open one to the line's end: rem (BASIC, batch files)
    bool hashAfterSpace = false;   // '#' opens one only at a line's start or after a space
    bool hashBeforeSpace = false;  // ... and only with a space or the line's end after it (assembly: #$10 is a value)
    std::vector<BlockComment> blocks;
    QString firstColumn;           // a line with one of these first is a comment (Fortran's fixed form)
    int lastColumn = 0;            // what is past this column is not code (Fortran's fixed form)
    bool cobolColumns = false;     // columns 1-6 a sequence number, * or / in 7 a comment line, past 72 not code
    // Strings
    QString quotes;                // open a string that ends on its line
    QString multiline;             // of those, the ones whose strings go over lines
    QString rawQuotes;             // of those, the ones whose strings have no escapes (Go's `)
    bool tripleQuotes = false;     // """ and ''' strings, over lines
    QChar charQuote;               // a character, only where it closes one on: 'a', not Rust's 'a lifetime
    QChar escape = QLatin1Char('\\'); // none where a doubled quote is one (SQL, Pascal, BASIC)
    bool verbatimStrings = false;  // @"..." over lines, "" in them a quote (C#)
    bool longBrackets = false;     // [[...]], [==[...]==], and comments --[[...]] (Lua)
    bool tickIsTranspose = false;  // ' after a name, ) or ] is an operator, not a string (MATLAB)
    bool dollarChars = false;      // $a is a character (Erlang, Smalltalk)
    QStringList lineStrings;       // open a string to the line's end (Zig's \\)
    // Numbers
    bool dollarHex = false;        // $FF (Pascal, assembly)
    bool ampersandHex = false;     // &HFF, &O17, &B101 (BASIC)
    bool percentBinary = false;    // %1010 (assembly)
    bool ticksInNumbers = false;   // 8'hFF (Verilog), 1'000 (C++)
    bool hashColors = false;       // #fff after a property's ':' (CSS), not a #fade selector
    // Names
    bool caseInsensitive = false;  // keywords in any case; the tables hold them in lower case
    QString nameChars;             // what names hold besides letters, digits and _ (Lisp: -?!*)
    bool dollarIdent = false;      // '$' in names (JavaScript)
    QString sigils;                // a name after one is a variable: $ (PHP), @ and $ (Ruby)
    bool shellVars = false;        // $NAME, ${NAME}, $1
    bool makeVars = false;         // $(NAME), ${NAME}, $@, $$NAME (qmake)
    bool percentVars = false;      // %NAME%, %%i, %1, %~dp0 (batch files)
    QString decorators;            // a name after one is an attribute: @ (Java, Python), ` and $ (Verilog); #[...] too
    bool colonSymbols = false;     // :name (Ruby, Elixir, Lisp)
    QString directives;            // a line that starts with one is a directive (# in C)
    QString directiveWords;        // a word after one at a line's start is one (-module in Erlang)
    bool labels = false;           // a line's first word before ':' (assembly, Makefile targets)
    bool batchLabels = false;      // :label at a line's start (batch files)
    bool firstWordKeyword = false; // a line's first word, after a label, is an instruction (assembly)
    bool capitalTypes = false;     // a name with a capital first and a small letter in it is a type
    bool capitalVariables = false; // a name with a capital or _ first is a variable (Erlang, Prolog)
    bool jsxTags = false;          // <Tag attr="..." {...}> where an expression may start (JSX)
    // Keys
    bool keyBeforeColon = false;   // a string or word before ':' is a key (JSON, CSS)
    bool keyBeforeEquals = false;  // a line's first word before '=' is a key (TOML, INI, .env)
    bool sections = false;         // [section] lines
    bool yamlKeys = false;         // a line's "key:" and its "- "
    QSet<QString> keywords;
    QSet<QString> types;
    QSet<QString> literals;
    QSet<QString> registers;       // names colored as variables (assembly's registers)
};

constexpr NSUInteger LookBack = 65536;
// At most this many characters past the visible ones, either side, when the
// lines in view are longer (a minified file on one line).
constexpr NSUInteger LineCap = 20000;
// Of a longer line only this many characters either side of the middle of the
// view, which holds far fewer, get their colors: a color is far slower to
// set than to find (measured: 0.5 s to set those of a minified file's 3
// million characters, 0.05 s to find them).
constexpr NSUInteger ColorCap = 3000;

QSet<QString> words(const char *list)
{
    QSet<QString> set;
    for (const QString &w : QString::fromLatin1(list).split(QLatin1Char(' '), Qt::SkipEmptyParts))
        set.insert(w);
    return set;
}

BlockComment block(const char *open, const char *close, bool nested = false, bool lineStart = false)
{
    BlockComment b;
    b.open = QString::fromLatin1(open);
    b.close = QString::fromLatin1(close);
    b.nested = nested;
    b.lineStart = lineStart;
    return b;
}

// The registers of the processors assembly is most often written for: x86,
// ARM, RISC-V, 68000, 6502, 6809 and Z80.
QSet<QString> asmRegisters()
{
    QSet<QString> set = words(
        "al ah ax eax rax bl bh bx ebx rbx cl ch cx ecx rcx dl dh dx edx rdx si sil esi rsi di dil edi rdi bp bpl "
        "ebp rbp sp spl esp rsp ip eip rip cs ds es fs gs ss cr0 cr2 cr3 cr4 st "
        "lr pc fp xzr wzr cpsr apsr zero ra gp tp "
        "a x y b d u s cc dp sr ccr usp af bc de hl ix iy");
    for (int n = 0; n < 32; ++n) {
        const QString k = QString::number(n);
        for (const char *p : {"r", "x", "w", "v", "q", "xmm", "ymm", "zmm"})
            set.insert(QLatin1String(p) + k);
        if (n < 16)
            set << QLatin1String("d") + k << QLatin1String("s") + k;
        if (n < 8)
            set << QLatin1String("a") + k << QLatin1String("k") + k << QLatin1String("t") + k;
        if (n >= 8 && n < 16)
            set << QLatin1String("r") + k + QLatin1String("b") << QLatin1String("r") + k + QLatin1String("w")
                << QLatin1String("r") + k + QLatin1String("d");
    }
    return set;
}

const Syntax *syntaxFor(const QString &language)
{
    static const QHash<QString, Syntax> table = [] {
        QHash<QString, Syntax> t;

        // The C family: // and /* */ comments, "" and '' strings.
        Syntax cBase;
        cBase.lineComments = {QStringLiteral("//")};
        cBase.blocks = {block("/*", "*/")};
        cBase.quotes = QStringLiteral("\"'");

        Syntax c = cBase;
        c.directives = QStringLiteral("#");
        c.ticksInNumbers = true;
        c.keywords = words(
            "auto break case const continue default do else enum extern for goto if inline register restrict return "
            "sizeof static struct switch typedef union volatile while _Alignas _Alignof _Atomic _Generic _Noreturn "
            "_Static_assert _Thread_local alignas alignof static_assert thread_local typeof constexpr");
        c.types = words(
            "char double float int long short signed unsigned void bool _Bool _Complex size_t ssize_t ptrdiff_t "
            "intptr_t uintptr_t int8_t int16_t int32_t int64_t uint8_t uint16_t uint32_t uint64_t wchar_t FILE "
            "va_list off_t pid_t");
        c.literals = words("true false NULL");
        t.insert(QStringLiteral("c"), c);

        Syntax cpp = c;
        cpp.keywords += words(
            "and and_eq asm bitand bitor catch class co_await co_return co_yield compl concept const_cast consteval "
            "constinit decltype delete dynamic_cast explicit export final friend mutable namespace new noexcept not "
            "not_eq operator or or_eq override private protected public reinterpret_cast requires static_cast "
            "template this throw try typeid typename using virtual xor xor_eq");
        cpp.types += words("char8_t char16_t char32_t string string_view vector map set unique_ptr shared_ptr");
        cpp.literals += words("nullptr");
        t.insert(QStringLiteral("cpp"), cpp);

        // Objective-C: C, its @ words as attributes, its classes by their capital.
        const QSet<QString> objcWords = words(
            "self super id instancetype nonatomic atomic strong weak assign copy readonly readwrite retain nullable "
            "nonnull __block __weak __strong __unsafe_unretained __bridge __kindof IBOutlet IBAction in out inout "
            "oneway bycopy byref");
        Syntax objc = c;
        objc.decorators = QStringLiteral("@");
        objc.capitalTypes = true;
        objc.keywords += objcWords;
        objc.types += words("BOOL Class SEL IMP NSInteger NSUInteger CGFloat");
        objc.literals += words("YES NO nil Nil");
        t.insert(QStringLiteral("objc"), objc);
        Syntax objcpp = cpp;
        objcpp.decorators = objc.decorators;
        objcpp.capitalTypes = true;
        objcpp.keywords += objcWords;
        objcpp.types += objc.types;
        objcpp.literals += objc.literals;
        t.insert(QStringLiteral("objcpp"), objcpp);

        Syntax glsl = c;
        glsl.keywords += words(
            "attribute uniform varying buffer shared coherent readonly writeonly layout centroid flat smooth "
            "noperspective patch sample subroutine in out inout invariant precise discard precision highp mediump "
            "lowp cbuffer register");
        glsl.types += words(
            "uint vec2 vec3 vec4 dvec2 dvec3 dvec4 bvec2 bvec3 bvec4 ivec2 ivec3 ivec4 uvec2 uvec3 uvec4 mat2 mat3 "
            "mat4 mat2x2 mat2x3 mat2x4 mat3x2 mat3x3 mat3x4 mat4x2 mat4x3 mat4x4 sampler1D sampler2D sampler3D "
            "samplerCube sampler2DShadow sampler2DArray image2D texture2D float2 float3 float4 float2x2 float3x3 "
            "float4x4 half half2 half3 half4 int2 int3 int4 Texture2D SamplerState");
        glsl.registers = words(
            "gl_Position gl_FragColor gl_FragCoord gl_FragData gl_PointSize gl_VertexID gl_InstanceID gl_FragDepth "
            "gl_PointCoord gl_FrontFacing");
        t.insert(QStringLiteral("glsl"), glsl);

        Syntax swift = cBase;
        swift.blocks = {block("/*", "*/", true)};
        swift.quotes = QStringLiteral("\"");
        swift.tripleQuotes = true;
        swift.decorators = QStringLiteral("@#");
        swift.capitalTypes = true;
        swift.keywords = words(
            "associatedtype class deinit enum extension fileprivate func import init inout internal let open "
            "operator private precedencegroup protocol public rethrows static struct subscript typealias var break "
            "case catch continue default defer do else fallthrough for guard if in repeat return throw switch where "
            "while as await async is self Self super throws try some any actor nonisolated mutating "
            "nonmutating lazy weak unowned override final required convenience dynamic get set willSet didSet "
            "consuming borrowing macro package");
        swift.types = words("Any AnyObject Int Double Float Bool String Character Void Never UInt");
        swift.literals = words("true false nil");
        t.insert(QStringLiteral("swift"), swift);

        Syntax java = cBase;
        java.tripleQuotes = true;
        java.decorators = QStringLiteral("@");
        java.capitalTypes = true;
        java.keywords = words(
            "abstract assert break case catch class const continue default do else enum extends final finally for "
            "goto if implements import instanceof interface native new package private protected public return "
            "static strictfp super switch synchronized this throw throws transient try volatile while var record "
            "sealed permits yield module requires exports opens uses provides with to transitive");
        java.types = words("boolean byte char double float int long short void");
        java.literals = words("true false null");
        t.insert(QStringLiteral("java"), java);

        Syntax groovy = java;
        groovy.keywords += words("def in as trait");
        t.insert(QStringLiteral("groovy"), groovy);

        Syntax kotlin = java;
        kotlin.blocks = {block("/*", "*/", true)};
        kotlin.keywords = words(
            "as break class continue do else for fun if in interface is object package return super this throw try "
            "typealias typeof val var when while by catch constructor delegate dynamic field file finally get import "
            "init param property receiver set setparam value where actual abstract annotation companion const "
            "crossinline data enum expect external final infix inline inner internal lateinit noinline open "
            "operator out override private protected public reified sealed suspend tailrec vararg");
        kotlin.types.clear();
        t.insert(QStringLiteral("kotlin"), kotlin);

        Syntax scala = java;
        scala.blocks = {block("/*", "*/", true)};
        scala.keywords = words(
            "abstract case catch class def do else enum export extends final finally for forSome given if implicit "
            "import lazy match new object override package private protected return sealed super then this throw "
            "trait try type using val var while with yield derives end extension inline opaque open transparent "
            "infix");
        scala.types.clear();
        scala.literals = words("true false null None Some Nil");
        t.insert(QStringLiteral("scala"), scala);

        Syntax dart = java;
        dart.blocks = {block("/*", "*/", true)};
        dart.keywords = words(
            "abstract as assert async await base break case catch class const continue covariant default deferred "
            "do dynamic else enum export extends extension external factory final finally for get hide if "
            "implements import in interface is late library mixin new on operator part required rethrow return "
            "sealed set show static super switch sync this throw try typedef var when while with yield");
        dart.types = words("int double num bool void");
        t.insert(QStringLiteral("dart"), dart);

        Syntax csharp = cBase;
        csharp.directives = QStringLiteral("#");
        csharp.verbatimStrings = true;
        csharp.tripleQuotes = true;
        csharp.capitalTypes = true;
        csharp.keywords = words(
            "abstract as base break case catch checked class const continue default delegate do else enum event "
            "explicit extern finally fixed for foreach goto if implicit in interface internal is lock namespace new "
            "operator out override params private protected public readonly ref return sealed sizeof stackalloc "
            "static struct switch this throw try typeof unchecked unsafe using virtual volatile while add alias "
            "ascending async await by descending dynamic equals from get global group init into join let nameof "
            "notnull on orderby partial record remove required select set unmanaged value var when where with "
            "yield file scoped");
        csharp.types = words(
            "bool byte char decimal double float int long object sbyte short string uint ulong ushort void nint nuint");
        csharp.literals = words("true false null");
        t.insert(QStringLiteral("csharp"), csharp);

        Syntax go = cBase;
        go.quotes = QStringLiteral("\"'`");
        go.multiline = QStringLiteral("`");
        go.rawQuotes = QStringLiteral("`");
        go.keywords = words(
            "break case chan const continue default defer else fallthrough for func go goto if import interface "
            "map package range return select struct switch type var");
        go.types = words(
            "bool byte complex64 complex128 error float32 float64 int int8 int16 int32 int64 rune string uint uint8 "
            "uint16 uint32 uint64 uintptr any comparable");
        go.literals = words("true false nil iota");
        t.insert(QStringLiteral("go"), go);

        Syntax rust = cBase;
        rust.blocks = {block("/*", "*/", true)};
        rust.quotes = QStringLiteral("\"");
        rust.multiline = QStringLiteral("\"");
        rust.charQuote = QLatin1Char('\'');
        rust.decorators = QStringLiteral("#");
        rust.capitalTypes = true;
        rust.keywords = words(
            "as async await break const continue crate dyn else enum extern fn for if impl in let loop match mod "
            "move mut pub ref return self Self static struct super trait type unsafe use where while abstract "
            "become box do final macro override priv typeof unsized virtual yield try union");
        rust.types = words(
            "i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f32 f64 bool char str");
        rust.literals = words("true false None Some Ok Err");
        t.insert(QStringLiteral("rust"), rust);

        Syntax zig = cBase;
        zig.blocks.clear();
        zig.quotes = QStringLiteral("\"");
        zig.charQuote = QLatin1Char('\'');
        zig.lineStrings = {QStringLiteral("\\\\")};
        zig.decorators = QStringLiteral("@");
        zig.keywords = words(
            "addrspace align allowzero and anyframe anytype asm async await break callconv catch comptime const "
            "continue defer else enum errdefer error export extern fn for if inline linksection noalias noinline "
            "nosuspend opaque or orelse packed pub resume return struct suspend switch test threadlocal try union "
            "unreachable usingnamespace var volatile while");
        zig.types = words(
            "i8 i16 i32 i64 i128 isize u8 u16 u32 u64 u128 usize f16 f32 f64 f80 f128 bool void noreturn type "
            "anyerror anyopaque comptime_int comptime_float c_int c_char c_long");
        zig.literals = words("true false null undefined");
        t.insert(QStringLiteral("zig"), zig);

        Syntax js = cBase;
        js.quotes = QStringLiteral("\"'`");
        js.multiline = QStringLiteral("`");
        js.dollarIdent = true;
        js.decorators = QStringLiteral("@");
        js.capitalTypes = true;
        js.keywords = words(
            "break case catch class const continue debugger default delete do else export extends finally for "
            "function if import in instanceof let new return super switch this throw try typeof var void while with "
            "yield async await of static get set interface type enum implements private public protected readonly "
            "declare namespace module abstract as from keyof satisfies infer is asserts override");
        js.types = words("string number boolean any unknown never object bigint symbol");
        js.literals = words("true false null undefined NaN Infinity");
        t.insert(QStringLiteral("js"), js);

        Syntax jsx = js;
        jsx.jsxTags = true;
        t.insert(QStringLiteral("jsx"), jsx);
        // Named apart for the status bar; colored as JavaScript, whose
        // types are TypeScript's.
        t.insert(QStringLiteral("typescript"), js);
        t.insert(QStringLiteral("tsx"), jsx);

        Syntax qml = js;
        qml.keywords += words("property signal alias required component pragma readonly default");
        t.insert(QStringLiteral("qml"), qml);

        Syntax php = cBase;
        php.lineComments = {QStringLiteral("//"), QStringLiteral("#")};
        php.quotes = QStringLiteral("\"'`");
        php.multiline = QStringLiteral("\"'");
        php.sigils = QStringLiteral("$");
        php.decorators = QStringLiteral("#");
        php.caseInsensitive = true;
        php.capitalTypes = true;
        php.keywords = words(
            "abstract and array as break callable case catch class clone const continue declare default do echo "
            "else elseif empty enddeclare endfor endforeach endif endswitch endwhile enum eval exit extends final "
            "finally fn for foreach function global goto if implements include include_once instanceof insteadof "
            "interface isset list match namespace new or print private protected public readonly require "
            "require_once return static switch throw trait try unset use var while xor yield from self parent");
        php.types = words("int float bool string object mixed void never iterable");
        php.literals = words("true false null");
        t.insert(QStringLiteral("php"), php);

        Syntax css;
        css.blocks = {block("/*", "*/")};
        css.quotes = QStringLiteral("\"'");
        css.keyBeforeColon = true;
        css.decorators = QStringLiteral("@");
        css.hashColors = true;
        css.keywords = words("important inherit initial unset none auto");
        t.insert(QStringLiteral("css"), css);

        // Sass, SCSS and Less: CSS with // comments and variables.
        Syntax scss = css;
        scss.lineComments = {QStringLiteral("//")};
        scss.sigils = QStringLiteral("$");
        scss.keywords += words("if else each for while from through to in and or not default global");
        scss.literals = words("true false null");
        t.insert(QStringLiteral("scss"), scss);

        Syntax python;
        python.lineComments = {QStringLiteral("#")};
        python.quotes = QStringLiteral("\"'");
        python.tripleQuotes = true;
        python.decorators = QStringLiteral("@");
        python.capitalTypes = true;
        python.keywords = words(
            "and as assert async await break class continue def del elif else except finally for from global if "
            "import in is lambda nonlocal not or pass raise return try while with yield match case self type");
        python.types = words("int str float bool list dict set tuple bytes bytearray object complex frozenset");
        python.literals = words("True False None NotImplemented Ellipsis");
        t.insert(QStringLiteral("python"), python);

        Syntax ruby;
        ruby.lineComments = {QStringLiteral("#")};
        ruby.blocks = {block("=begin", "=end", false, true)};
        ruby.quotes = QStringLiteral("\"'`");
        ruby.multiline = QStringLiteral("\"'`");
        ruby.sigils = QStringLiteral("@$");
        ruby.colonSymbols = true;
        ruby.capitalTypes = true;
        ruby.nameChars = QStringLiteral("?!");
        ruby.keywords = words(
            "BEGIN END alias and begin break case class def defined? do else elsif end ensure for if in module next "
            "not or redo rescue retry return self super then undef unless until when while yield require "
            "require_relative include extend prepend attr_accessor attr_reader attr_writer private protected "
            "public raise lambda proc loop");
        ruby.literals = words("true false nil __FILE__ __LINE__ __method__");
        t.insert(QStringLiteral("ruby"), ruby);

        Syntax perl;
        perl.lineComments = {QStringLiteral("#")};
        perl.blocks = {block("=", "=cut", false, true)};
        perl.quotes = QStringLiteral("\"'`");
        perl.multiline = QStringLiteral("\"'`");
        perl.shellVars = true;
        perl.sigils = QStringLiteral("@%");
        perl.keywords = words(
            "my our local sub package use no require if elsif else unless while until for foreach do last next redo "
            "return and or not xor eq ne lt gt le ge cmp print printf say die warn eval defined undef ref bless "
            "shift push pop unshift splice keys values each exists delete wantarray qw qq q qr m s tr y "
            "__PACKAGE__ __FILE__ __LINE__ __END__ __DATA__ BEGIN END local");
        t.insert(QStringLiteral("perl"), perl);

        Syntax lua;
        lua.lineComments = {QStringLiteral("--")};
        lua.blocks = {block("--[[", "]]")};
        lua.longBrackets = true;
        lua.quotes = QStringLiteral("\"'");
        lua.keywords = words(
            "and break do else elseif end for function goto if in local not or repeat return then until while");
        lua.literals = words("true false nil");
        t.insert(QStringLiteral("lua"), lua);

        Syntax shell;
        shell.lineComments = {QStringLiteral("#")};
        shell.hashAfterSpace = true;
        shell.quotes = QStringLiteral("\"'");
        shell.shellVars = true;
        shell.keywords = words(
            "if then else elif fi for while until do done case esac function in return export local readonly "
            "declare unset shift break continue exit source alias select time set trap eval exec");
        shell.literals = words("true false");
        t.insert(QStringLiteral("shell"), shell);

        Syntax powershell;
        powershell.lineComments = {QStringLiteral("#")};
        powershell.blocks = {block("<#", "#>")};
        powershell.quotes = QStringLiteral("\"'");
        powershell.multiline = QStringLiteral("\"'");
        powershell.escape = QLatin1Char('`');
        powershell.shellVars = true;
        powershell.caseInsensitive = true;
        powershell.nameChars = QStringLiteral("-");
        powershell.keywords = words(
            "begin break catch class continue data define do dynamicparam else elseif end enum exit filter finally "
            "for foreach from function hidden if in param process return static switch throw trap try until using "
            "var while workflow parallel sequence inlinescript configuration eq ne gt ge lt le like notlike match "
            "notmatch contains notcontains notin replace and or not xor band bor bxor is isnot split join");
        powershell.types = words(
            "string int long bool double decimal char byte array hashtable object psobject pscustomobject datetime "
            "scriptblock void");
        t.insert(QStringLiteral("powershell"), powershell);

        Syntax batch;
        batch.lineComments = {QStringLiteral("::")};
        batch.commentWords = {QStringLiteral("rem")};
        batch.quotes = QStringLiteral("\"");
        batch.escape = QChar();
        batch.percentVars = true;
        batch.batchLabels = true;
        batch.caseInsensitive = true;
        batch.keywords = words(
            "assoc break call cd chdir cls color copy date del dir do echo else endlocal equ erase errorlevel exist "
            "exit for ftype geq goto gtr if in leq lss md mkdir mklink move neq not nul off on path pause popd "
            "prompt pushd rd ren rename rmdir set setlocal shift start time title type ver verify vol "
            "enabledelayedexpansion enableextensions defined cmdextversion");
        t.insert(QStringLiteral("batch"), batch);

        Syntax tcl;
        tcl.lineComments = {QStringLiteral("#")};
        tcl.hashAfterSpace = true;
        tcl.quotes = QStringLiteral("\"");
        tcl.multiline = QStringLiteral("\"");
        tcl.shellVars = true;
        tcl.keywords = words(
            "after append array break catch cd close concat continue dict else elseif encoding eof error eval exec "
            "exit expr fconfigure file flush for foreach format gets glob global if incr info join lappend lassign "
            "lindex linsert list llength lmap load lrange lrepeat lreplace lreverse lsearch lset lsort namespace "
            "open package proc puts pwd read regexp regsub rename return scan seek set socket source split string "
            "subst switch tell then time trace unset update uplevel upvar variable vwait while");
        tcl.literals = words("true false yes no");
        t.insert(QStringLiteral("tcl"), tcl);

        Syntax awk;
        awk.lineComments = {QStringLiteral("#")};
        awk.quotes = QStringLiteral("\"");
        awk.shellVars = true;
        awk.keywords = words(
            "BEGIN END BEGINFILE ENDFILE function func if else while for do in break continue next nextfile exit "
            "return delete getline print printf");
        awk.registers = words("NR NF FS OFS RS ORS FILENAME FNR SUBSEP ENVIRON ARGC ARGV RSTART RLENGTH CONVFMT OFMT");
        t.insert(QStringLiteral("awk"), awk);

        Syntax r;
        r.lineComments = {QStringLiteral("#")};
        r.quotes = QStringLiteral("\"'`");
        r.multiline = QStringLiteral("\"'");
        r.nameChars = QStringLiteral(".");
        r.keywords = words("if else repeat while function for in next break return switch library require");
        r.literals = words("TRUE FALSE NULL NA NA_integer_ NA_real_ NA_character_ Inf NaN T F");
        t.insert(QStringLiteral("r"), r);

        Syntax julia;
        julia.lineComments = {QStringLiteral("#")};
        julia.blocks = {block("#=", "=#", true)};
        julia.quotes = QStringLiteral("\"");
        julia.multiline = QStringLiteral("\"");
        julia.tripleQuotes = true;
        julia.charQuote = QLatin1Char('\'');
        julia.decorators = QStringLiteral("@");
        julia.colonSymbols = true;
        julia.capitalTypes = true;
        julia.keywords = words(
            "baremodule begin break catch const continue do else elseif end export finally for function global if "
            "import let local macro module quote return struct try using while mutable abstract type primitive "
            "where in isa outer");
        julia.literals = words("true false nothing missing NaN Inf");
        t.insert(QStringLiteral("julia"), julia);

        Syntax nim;
        nim.lineComments = {QStringLiteral("#")};
        nim.blocks = {block("#[", "]#", true)};
        nim.quotes = QStringLiteral("\"");
        nim.tripleQuotes = true;
        nim.charQuote = QLatin1Char('\'');
        nim.capitalTypes = true;
        nim.keywords = words(
            "addr and as asm bind block break case cast concept const continue converter defer discard distinct div "
            "do elif else end enum except export finally for from func if import in include interface is isnot "
            "iterator let macro method mixin mod not notin object of or out proc ptr raise ref return shl shr "
            "static template try tuple type using var when while xor yield");
        nim.types = words(
            "int int8 int16 int32 int64 uint uint8 uint16 uint32 uint64 float float32 float64 bool char string "
            "cstring seq array set openArray void auto");
        nim.literals = words("true false nil");
        t.insert(QStringLiteral("nim"), nim);

        Syntax haskell;
        haskell.lineComments = {QStringLiteral("--")};
        haskell.blocks = {block("{-", "-}", true)};
        haskell.quotes = QStringLiteral("\"");
        haskell.charQuote = QLatin1Char('\'');
        haskell.capitalTypes = true;
        haskell.keywords = words(
            "case class data default deriving do else foreign if import in infix infixl infixr instance let module "
            "newtype of then type where forall mdo qualified as hiding family");
        haskell.literals = words("True False Nothing Just Left Right otherwise");
        t.insert(QStringLiteral("haskell"), haskell);

        // F#, and OCaml with it.
        Syntax fsharp;
        fsharp.lineComments = {QStringLiteral("//")};
        fsharp.blocks = {block("(*", "*)", true)};
        fsharp.quotes = QStringLiteral("\"");
        fsharp.multiline = QStringLiteral("\"");
        fsharp.tripleQuotes = true;
        fsharp.charQuote = QLatin1Char('\'');
        fsharp.directives = QStringLiteral("#");
        fsharp.capitalTypes = true;
        fsharp.keywords = words(
            "abstract and as assert base begin class default delegate do done downcast downto elif else end "
            "exception extern finally fixed for fun function global if in inherit inline interface internal lazy "
            "let match member module mutable namespace new not of open or override private public rec return "
            "select sig static struct then to try type upcast use val void when while with yield async task "
            "method functor include constraint");
        fsharp.types = words("int int64 float string bool unit char byte decimal list option seq array obj");
        fsharp.literals = words("true false null None Some");
        t.insert(QStringLiteral("fsharp"), fsharp);

        Syntax erlang;
        erlang.lineComments = {QStringLiteral("%")};
        erlang.quotes = QStringLiteral("\"'");
        erlang.dollarChars = true;
        erlang.capitalVariables = true;
        erlang.directiveWords = QStringLiteral("-");
        erlang.keywords = words(
            "after and andalso band begin bnot bor bsl bsr bxor case catch cond div end fun if let not of or orelse "
            "receive rem try when xor maybe else");
        erlang.literals = words("true false undefined ok error");
        t.insert(QStringLiteral("erlang"), erlang);

        Syntax elixir;
        elixir.lineComments = {QStringLiteral("#")};
        elixir.quotes = QStringLiteral("\"'");
        elixir.multiline = QStringLiteral("\"'");
        elixir.tripleQuotes = true;
        elixir.colonSymbols = true;
        elixir.decorators = QStringLiteral("@");
        elixir.capitalTypes = true;
        elixir.nameChars = QStringLiteral("?!");
        elixir.keywords = words(
            "after alias and case catch cond def defdelegate defexception defguard defimpl defmacro defmacrop "
            "defmodule defoverridable defp defprotocol defstruct do else end fn for if import in not or quote raise "
            "receive require rescue try unless unquote unquote_splicing use when with");
        elixir.literals = words("true false nil");
        t.insert(QStringLiteral("elixir"), elixir);

        // Common Lisp, Scheme, Racket, Clojure and Emacs Lisp.
        Syntax lisp;
        lisp.lineComments = {QStringLiteral(";")};
        lisp.blocks = {block("#|", "|#", true)};
        lisp.quotes = QStringLiteral("\"");
        lisp.multiline = QStringLiteral("\"");
        lisp.nameChars = QStringLiteral("-?!*+/<>=&%:.");
        lisp.colonSymbols = true;
        lisp.keywords = words(
            "defun defmacro defvar defparameter defconstant defclass defmethod defgeneric defstruct defpackage "
            "in-package lambda let let* flet labels if when unless cond case progn prog1 setq setf loop do dolist "
            "dotimes return return-from block tagbody go quote function and or not declare the values "
            "multiple-value-bind handler-case unwind-protect define define-syntax define-record-type set! begin "
            "let-values syntax-rules else ns defn defn- def fn recur letfn doseq for if-let when-let try catch "
            "finally throw require import use defprotocol defrecord deftype reify proxy interactive defcustom "
            "defface defgroup provide save-excursion with-current-buffer");
        lisp.literals = words("t nil true false #t #f");
        t.insert(QStringLiteral("lisp"), lisp);

        Syntax sql;
        sql.lineComments = {QStringLiteral("--")};
        sql.blocks = {block("/*", "*/")};
        sql.quotes = QStringLiteral("'\"`");
        sql.multiline = QStringLiteral("'");
        sql.escape = QChar();
        sql.caseInsensitive = true;
        sql.keywords = words(
            "add all alter and any as asc begin between by case cast check column commit constraint create cross "
            "database default delete desc distinct drop else end except exists foreign from full grant group "
            "having if in index inner insert intersect into is join key left like limit not null offset on or "
            "order outer primary procedure references replace returning revoke right rollback select set table "
            "then to top transaction trigger truncate union unique update using values view when where with "
            "recursive over partition window row rows range unbounded preceding following current function "
            "returns language declare return exec execute go use schema sequence temporary temp");
        sql.types = words(
            "int integer smallint bigint tinyint decimal numeric float real double precision char varchar nvarchar "
            "text date time timestamp datetime boolean bool blob clob serial uuid json jsonb bytea interval money "
            "bit");
        sql.literals = words("true false null");
        t.insert(QStringLiteral("sql"), sql);

        // Visual Basic, VBScript, VBA and the BASICs before them (QBasic,
        // GW-BASIC): ' and REM comments, names that end in $ or %.
        Syntax vb;
        vb.lineComments = {QStringLiteral("'")};
        vb.commentWords = {QStringLiteral("rem")};
        vb.quotes = QStringLiteral("\"");
        vb.escape = QChar();
        vb.directives = QStringLiteral("#");
        vb.ampersandHex = true;
        vb.caseInsensitive = true;
        vb.nameChars = QStringLiteral("$%");
        vb.keywords = words(
            "addhandler addressof alias and andalso as byref byval call case catch cbool cbyte cchar cdate cdbl "
            "cdec cint class clng cobj const continue csbyte cshort csng cstr ctype cuint culng cushort declare "
            "default delegate dim directcast do each else elseif end endif enum erase error event exit finally for "
            "friend function get gettype global gosub goto handles if implements imports in inherits interface is "
            "isnot let lib like loop me mod module mustinherit mustoverride mybase myclass namespace narrowing new "
            "next not notinheritable notoverridable of on operator option optional or orelse overloads overridable "
            "overrides paramarray partial private property protected public raiseevent readonly redim "
            "removehandler resume return select set shadows shared static step stop structure sub synclock then "
            "throw to try trycast typeof using wend when while widening with withevents writeonly xor async await "
            "iterator yield print input data read restore cls locate color screen beep sound play open close put "
            "field randomize swap def fn base explicit line circle pset wait");
        vb.types = words(
            "boolean byte char date decimal double integer long object sbyte short single string uinteger ulong "
            "ushort variant currency");
        vb.literals = words("true false nothing null empty");
        t.insert(QStringLiteral("vb"), vb);

        // A Visual Studio solution.
        Syntax sln;
        sln.lineComments = {QStringLiteral("#")};
        sln.quotes = QStringLiteral("\"");
        sln.keyBeforeEquals = true;
        sln.keywords = words(
            "Project EndProject Global EndGlobal GlobalSection EndGlobalSection ProjectSection EndProjectSection");
        sln.literals = words("preSolution postSolution preProject postProject");
        t.insert(QStringLiteral("sln"), sln);

        // Assembly for any processor: ; // and # comments, labels, the line's
        // first word its instruction, directives and registers.
        Syntax assembly;
        assembly.lineComments = {QStringLiteral(";"), QStringLiteral("//"), QStringLiteral("#")};
        assembly.hashBeforeSpace = true;
        assembly.blocks = {block("/*", "*/")};
        assembly.quotes = QStringLiteral("\"'");
        assembly.directives = QStringLiteral("#%");
        assembly.decorators = QStringLiteral(".");
        assembly.labels = true;
        assembly.firstWordKeyword = true;
        assembly.caseInsensitive = true;
        assembly.dollarHex = true;
        assembly.percentBinary = true;
        assembly.keywords = words(
            "db dw dd dq dt resb resw resd resq equ org section segment global globl extern align times incbin "
            "include macro endm endmacro proc endp ends struc endstruc assume byte word dword qword ptr offset fcb "
            "fcc fdb rmb setdp end ds dc dcb even rep repe repne lock");
        assembly.registers = asmRegisters();
        t.insert(QStringLiteral("asm"), assembly);

        // COBOL, fixed form (sequence numbers, the indicator column) or free.
        Syntax cobol;
        cobol.lineComments = {QStringLiteral("*>")};
        cobol.cobolColumns = true;
        cobol.quotes = QStringLiteral("\"'");
        cobol.escape = QChar();
        cobol.caseInsensitive = true;
        cobol.nameChars = QStringLiteral("-");
        cobol.keywords = words(
            "accept access add advancing after all alphabetic alphanumeric also alter alternate and any are area "
            "areas ascending assign at author before binary blank block bottom by call cancel character "
            "characters class close code-set collating column comma common comp comp-1 comp-2 comp-3 comp-4 "
            "computational compute configuration contains content continue control controls converting copy corr "
            "corresponding count currency data date date-compiled date-written day day-of-week debugging "
            "decimal-point declaratives delete delimited delimiter depending descending detail display divide "
            "division down duplicates dynamic else end end-add end-call end-compute end-delete end-divide "
            "end-evaluate end-if end-multiply end-of-page end-perform end-read end-return end-rewrite end-search "
            "end-start end-string end-subtract end-unstring end-write environment equal error evaluate every "
            "exception exit extend external fd file file-control filler first footing for from function generate "
            "giving global go goback greater group heading i-o i-o-control identification if in index indexed "
            "initial initialize initiate input input-output inspect installation into invalid is just justified "
            "key label last leading left length less limit limits linage line lines linkage local-storage lock "
            "memory merge mode move multiple multiply native negative next no not number numeric object-computer "
            "occurs of off omitted on open optional or order organization other output overflow packed-decimal "
            "padding page perform pic picture pointer position positive procedure program program-id read record "
            "records redefines reference relative release remainder renames replace replacing report reserve reset "
            "return returning rewind rewrite right rounded run same sd search section security select sentence "
            "separate sequence sequential set sign size sort source source-computer special-names standard start "
            "status stop string subtract sum suppress symbolic sync synchronized table tallying terminate test "
            "than then through thru time times to top trailing type unit unstring until up upon usage use using "
            "value values varying when with working-storage write");
        cobol.literals = words(
            "zero zeros zeroes space spaces high-value high-values low-value low-values quote quotes null nulls "
            "true false");
        t.insert(QStringLiteral("cobol"), cobol);

        // Fortran, free form (.f90 on); its fixed form (.f, .for, .f77) has
        // comment lines by their first column and no code past column 72.
        Syntax fortran;
        fortran.lineComments = {QStringLiteral("!")};
        fortran.quotes = QStringLiteral("\"'");
        fortran.escape = QChar();
        fortran.directives = QStringLiteral("#");
        fortran.caseInsensitive = true;
        fortran.keywords = words(
            "program end subroutine function module submodule use implicit none parameter dimension allocatable "
            "allocate deallocate intent in out inout call return if then else elseif endif do enddo while continue "
            "stop go goto to select case default contains interface type class public private procedure result "
            "recursive pure elemental format print write read open close inquire rewind backspace common data "
            "equivalence external intrinsic save entry include where forall block associate exit cycle optional "
            "pointer target sequence namelist only operator assignment abstract extends import kind len stat and "
            "or not eq ne lt le gt ge eqv neqv");
        fortran.types = words("integer real complex logical character double precision byte");
        fortran.literals = words("true false");
        t.insert(QStringLiteral("fortran"), fortran);
        Syntax fortranFixed = fortran;
        fortranFixed.firstColumn = QStringLiteral("Cc*!");
        fortranFixed.lastColumn = 72;
        t.insert(QStringLiteral("fortran-fixed"), fortranFixed);

        // Pascal, Delphi, Free Pascal.
        Syntax pascalSyntax;   // pascal is a macro in Apple's headers
        pascalSyntax.lineComments = {QStringLiteral("//")};
        pascalSyntax.blocks = {block("{", "}"), block("(*", "*)")};
        pascalSyntax.quotes = QStringLiteral("'");
        pascalSyntax.escape = QChar();
        pascalSyntax.dollarHex = true;
        pascalSyntax.caseInsensitive = true;
        pascalSyntax.keywords = words(
            "and array as asm begin case class const constructor destructor dispinterface div do downto else end "
            "except exports file finalization finally for function goto if implementation in inherited "
            "initialization inline interface is label library mod not object of on operator or out packed "
            "procedure program property raise record repeat resourcestring set shl shr then threadvar to try type "
            "unit until uses var while with xor absolute abstract assembler cdecl default dynamic external forward "
            "message overload override private protected public published read register reintroduce safecall "
            "stdcall virtual write strict sealed helper reference");
        pascalSyntax.types = words(
            "integer cardinal shortint smallint longint int64 byte word longword uint64 boolean char ansichar "
            "widechar real single double extended currency string ansistring widestring unicodestring pointer "
            "pchar variant text");
        pascalSyntax.literals = words("true false nil");
        t.insert(QStringLiteral("pascal"), pascalSyntax);

        Syntax ada;
        ada.lineComments = {QStringLiteral("--")};
        ada.quotes = QStringLiteral("\"");
        ada.escape = QChar();
        ada.charQuote = QLatin1Char('\'');
        ada.caseInsensitive = true;
        ada.keywords = words(
            "abort abs abstract accept access aliased all and array at begin body case constant declare delay delta "
            "digits do else elsif end entry exception exit for function generic goto if in interface is limited "
            "loop mod new not null of or others out overriding package pragma private procedure protected raise "
            "range record rem renames requeue return reverse select separate some subtype synchronized tagged task "
            "terminate then type until use when while with xor");
        ada.types = words(
            "integer natural positive float boolean character string duration long_integer long_float "
            "wide_character wide_string");
        ada.literals = words("true false");
        t.insert(QStringLiteral("ada"), ada);

        Syntax smalltalk;
        smalltalk.blocks = {block("\"", "\"")};
        smalltalk.quotes = QStringLiteral("'");
        smalltalk.multiline = QStringLiteral("'");
        smalltalk.escape = QChar();
        smalltalk.dollarChars = true;
        smalltalk.decorators = QStringLiteral("#");
        smalltalk.keyBeforeColon = true;
        smalltalk.capitalTypes = true;
        smalltalk.keywords = words("self super thisContext");
        smalltalk.literals = words("true false nil");
        t.insert(QStringLiteral("smalltalk"), smalltalk);

        Syntax prolog;
        prolog.lineComments = {QStringLiteral("%")};
        prolog.blocks = {block("/*", "*/")};
        prolog.quotes = QStringLiteral("\"'");
        prolog.capitalVariables = true;
        prolog.keywords = words(
            "is mod rem div xor call findall bagof setof assert asserta assertz retract fail halt not catch throw");
        prolog.literals = words("true false fail");
        t.insert(QStringLiteral("prolog"), prolog);

        Syntax matlab;
        matlab.lineComments = {QStringLiteral("%")};
        matlab.blocks = {block("%{", "%}", false, true)};
        matlab.quotes = QStringLiteral("\"'");
        matlab.escape = QChar();
        matlab.tickIsTranspose = true;
        matlab.keywords = words(
            "break case catch classdef continue else elseif end enumeration events for function global if methods "
            "otherwise parfor persistent properties return spmd switch try while");
        matlab.literals = words("true false pi eps Inf NaN");
        t.insert(QStringLiteral("matlab"), matlab);

        // Verilog and SystemVerilog.
        Syntax verilog = cBase;
        verilog.quotes = QStringLiteral("\"");
        verilog.decorators = QStringLiteral("`$");
        verilog.ticksInNumbers = true;
        verilog.keywords = words(
            "always and assign automatic begin buf bufif0 bufif1 case casex casez cell cmos config deassign default "
            "defparam design disable edge else end endcase endconfig endfunction endgenerate endmodule endprimitive "
            "endspecify endtable endtask event for force forever fork function generate genvar highz0 highz1 if "
            "ifnone incdir include initial inout input instance join large liblist library localparam macromodule "
            "medium module nand negedge nmos nor not notif0 notif1 or output parameter pmos posedge primitive "
            "pull0 pull1 pulldown pullup rcmos release repeat rnmos rpmos rtran rtranif0 rtranif1 scalared signed "
            "small specify specparam strong0 strong1 supply0 supply1 table task tran tranif0 tranif1 tri tri0 tri1 "
            "triand trior trireg unsigned use vectored wait wand weak0 weak1 while wor xnor xor always_comb "
            "always_ff always_latch assert class constraint covergroup endclass endinterface endpackage enum "
            "extends final foreach import interface modport package program property rand randc return struct "
            "typedef union unique priority virtual");
        verilog.types = words(
            "wire reg logic bit byte int integer shortint longint real realtime time void string");
        t.insert(QStringLiteral("verilog"), verilog);

        Syntax vhdl;
        vhdl.lineComments = {QStringLiteral("--")};
        vhdl.blocks = {block("/*", "*/")};
        vhdl.quotes = QStringLiteral("\"");
        vhdl.escape = QChar();
        vhdl.charQuote = QLatin1Char('\'');
        vhdl.caseInsensitive = true;
        vhdl.keywords = words(
            "abs access after alias all and architecture array assert attribute begin block body buffer bus case "
            "component configuration constant disconnect downto else elsif end entity exit file for function "
            "generate generic group guarded if impure in inertial inout is label library linkage literal loop map "
            "mod nand new next nor not null of on open or others out package port postponed procedure process "
            "pure range record register reject rem report return rol ror select severity signal shared sla sll "
            "sra srl subtype then to transport type unaffected units until use variable wait when while with xnor "
            "xor context force release parameter protected");
        vhdl.types = words(
            "bit bit_vector boolean character integer natural positive real string time std_logic "
            "std_logic_vector std_ulogic std_ulogic_vector signed unsigned");
        vhdl.literals = words("true false");
        t.insert(QStringLiteral("vhdl"), vhdl);

        Syntax proto = cBase;
        proto.capitalTypes = true;
        proto.keywords = words(
            "syntax edition package import public weak option message enum service rpc returns stream oneof map "
            "reserved extensions extend to max optional repeated required group");
        proto.types = words(
            "double float int32 int64 uint32 uint64 sint32 sint64 fixed32 fixed64 sfixed32 sfixed64 bool string bytes");
        proto.literals = words("true false");
        t.insert(QStringLiteral("proto"), proto);

        // Makefiles, and qmake's .pro files with them.
        Syntax make;
        make.lineComments = {QStringLiteral("#")};
        make.quotes = QStringLiteral("\"'");
        make.makeVars = true;
        make.labels = true;
        make.keyBeforeEquals = true;
        make.nameChars = QStringLiteral("-./%");
        make.keywords = words(
            "ifeq ifneq ifdef ifndef else endif include -include sinclude define endef export unexport override "
            "private vpath");
        t.insert(QStringLiteral("make"), make);

        Syntax cmake;
        cmake.lineComments = {QStringLiteral("#")};
        cmake.blocks = {block("#[[", "]]")};
        cmake.quotes = QStringLiteral("\"");
        cmake.multiline = QStringLiteral("\"");
        cmake.shellVars = true;
        cmake.caseInsensitive = true;
        cmake.keywords = words(
            "add_compile_definitions add_compile_options add_custom_command add_custom_target add_definitions "
            "add_dependencies add_executable add_library add_subdirectory add_test break cmake_minimum_required "
            "cmake_policy configure_file continue else elseif enable_testing endforeach endfunction endif endmacro "
            "endwhile execute_process file find_library find_package find_path find_program foreach function "
            "get_filename_component get_property if include include_directories install link_directories list "
            "macro message option project return set set_property set_target_properties string "
            "target_compile_definitions target_compile_features target_compile_options target_include_directories "
            "target_link_libraries target_link_options target_sources unset while");
        cmake.types = words(
            "public private interface required static shared module object imported components optional_components "
            "quiet version languages sources destination target targets files directory property cache force "
            "status warning fatal_error send_error deprecation");
        cmake.literals = words("on off true false yes no");
        t.insert(QStringLiteral("cmake"), cmake);

        Syntax dockerfile;
        dockerfile.lineComments = {QStringLiteral("#")};
        dockerfile.hashAfterSpace = true;
        dockerfile.quotes = QStringLiteral("\"'");
        dockerfile.shellVars = true;
        dockerfile.keywords = words(
            "FROM RUN CMD LABEL MAINTAINER EXPOSE ENV ADD COPY ENTRYPOINT VOLUME USER WORKDIR ARG ONBUILD "
            "STOPSIGNAL HEALTHCHECK SHELL AS");
        t.insert(QStringLiteral("dockerfile"), dockerfile);

        Syntax env;
        env.lineComments = {QStringLiteral("#")};
        env.hashAfterSpace = true;
        env.quotes = QStringLiteral("\"'");
        env.keyBeforeEquals = true;
        env.shellVars = true;
        env.keywords = words("export");
        env.literals = words("true false");
        t.insert(QStringLiteral("env"), env);

        Syntax json;
        json.lineComments = {QStringLiteral("//")};
        json.blocks = {block("/*", "*/")};
        json.quotes = QStringLiteral("\"");
        json.keyBeforeColon = true;
        json.literals = words("true false null");
        t.insert(QStringLiteral("json"), json);

        Syntax yaml;
        yaml.lineComments = {QStringLiteral("#")};
        yaml.hashAfterSpace = true;
        yaml.quotes = QStringLiteral("\"'");
        yaml.keyBeforeColon = true;
        yaml.yamlKeys = true;
        yaml.literals = words("true false null yes no on off True False TRUE FALSE Null NULL Yes No ~");
        t.insert(QStringLiteral("yaml"), yaml);

        Syntax toml;
        toml.lineComments = {QStringLiteral("#")};
        toml.quotes = QStringLiteral("\"'");
        toml.tripleQuotes = true;
        toml.keyBeforeEquals = true;
        toml.sections = true;
        toml.literals = words("true false inf nan");
        t.insert(QStringLiteral("toml"), toml);

        Syntax ini;
        ini.lineComments = {QStringLiteral(";"), QStringLiteral("#")};
        ini.hashAfterSpace = true;
        ini.quotes = QStringLiteral("\"");
        ini.keyBeforeEquals = true;
        ini.sections = true;
        ini.literals = words("true false yes no on off");
        t.insert(QStringLiteral("ini"), ini);
        return t;
    }();
    const auto it = table.constFind(language);
    return it == table.constEnd() ? nullptr : &it.value();
}

bool isIdentStart(unichar c)
{
    return (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || c == '_' || c > 0x7f;
}

bool isIdentChar(unichar c)
{
    return isIdentStart(c) || (c >= '0' && c <= '9');
}

bool isDigit(unichar c)
{
    return c >= '0' && c <= '9';
}

bool isHexDigit(unichar c)
{
    return isDigit(c) || (c >= 'a' && c <= 'f') || (c >= 'A' && c <= 'F');
}

bool isBlank(unichar c)
{
    return c == ' ' || c == '\t' || c == '\r';
}

bool isNameChar(const Syntax &sx, unichar c)
{
    return isIdentChar(c) || (!sx.nameChars.isEmpty() && sx.nameChars.contains(QChar(c)));
}

bool matchAt(const unichar *b, NSUInteger i, NSUInteger end, const QString &s)
{
    if (s.isEmpty() || i + NSUInteger(s.size()) > end)
        return false;
    for (qsizetype k = 0; k < s.size(); ++k) {
        if (b[i + NSUInteger(k)] != s.at(k).unicode())
            return false;
    }
    return true;
}

// matchAt in any case, `s` in lower case.
bool matchAtNoCase(const unichar *b, NSUInteger i, NSUInteger end, const QString &s)
{
    if (s.isEmpty() || i + NSUInteger(s.size()) > end)
        return false;
    for (qsizetype k = 0; k < s.size(); ++k) {
        unichar c = b[i + NSUInteger(k)];
        if (c >= 'A' && c <= 'Z')
            c += 'a' - 'A';
        if (c != s.at(k).unicode())
            return false;
    }
    return true;
}

// Where `s` next is from `i`, or `end`.
NSUInteger findFrom(const unichar *b, NSUInteger i, NSUInteger end, const QString &s, bool anyCase = false)
{
    for (; i < end; ++i) {
        if (anyCase ? matchAtNoCase(b, i, end, s) : matchAt(b, i, end, s))
            return i;
    }
    return end;
}

NSUInteger lineEndFrom(const unichar *b, NSUInteger i, NSUInteger end)
{
    while (i < end && b[i] != '\n')
        ++i;
    return i;
}

NSUInteger skipBlanks(const unichar *b, NSUInteger i, NSUInteger end)
{
    while (i < end && isBlank(b[i]))
        ++i;
    return i;
}

// A YAML line's key, from `i` to the ':' that ends it, or NSNotFound.
NSUInteger yamlKeyEnd(const unichar *b, NSUInteger i, NSUInteger lineEnd)
{
    if (i >= lineEnd || b[i] == '"' || b[i] == '\'' || b[i] == '{' || b[i] == '[' || b[i] == '#')
        return NSNotFound;
    for (NSUInteger j = i; j < lineEnd; ++j) {
        if (b[j] == '#' && j > i && isBlank(b[j - 1]))
            return NSNotFound;
        if (b[j] == ':' && (j + 1 == lineEnd || isBlank(b[j + 1])))
            return j;
    }
    return NSNotFound;
}

// Where Lua's long bracket at `i`, [[ or [==[, closes; NSNotFound when there
// is none at `i`.
NSUInteger longBracketEnd(const unichar *b, NSUInteger i, NSUInteger end)
{
    if (i >= end || b[i] != '[')
        return NSNotFound;
    NSUInteger k = i + 1;
    while (k < end && b[k] == '=')
        ++k;
    if (k >= end || b[k] != '[')
        return NSNotFound;
    const QString close = QStringLiteral("]") + QString(qsizetype(k - i - 1), QLatin1Char('=')) + QStringLiteral("]");
    const NSUInteger at = findFrom(b, k + 1, end, close);
    return at < end ? at + NSUInteger(close.size()) : end;
}

// Whether a line comment opens at `i`.
bool opensLineComment(const Syntax &sx, const unichar *b, NSUInteger i, NSUInteger end, NSUInteger lineBegin)
{
    for (const QString &s : sx.lineComments) {
        if (!matchAt(b, i, end, s))
            continue;
        if (b[i] == '#') {
            const unichar next = i + 1 < end ? b[i + 1] : '\n';
            if (sx.hashAfterSpace && i > lineBegin && !isBlank(b[i - 1]))
                continue;
            if (sx.hashBeforeSpace && !isBlank(next) && next != '\n')
                continue;
            if (next == '[' && sx.decorators.contains(QLatin1Char('#')))
                continue;   // #[attribute] (PHP)
        }
        return true;
    }
    return false;
}

// Whether the '<' at `i` opens a JSX tag: a name or '>' after it, where an
// expression may start (after ( , = : ? & | ! { } [ ; > or return, or at
// the start); a closing tag anywhere.
bool opensJsxTag(const unichar *b, NSUInteger i, NSUInteger end)
{
    if (i + 1 >= end)
        return false;
    const unichar next = b[i + 1];
    if (next == '/')
        return i + 2 < end && (isIdentStart(b[i + 2]) || b[i + 2] == '>');
    if (!isIdentStart(next) && next != '>')
        return false;
    NSUInteger p = i;
    while (p > 0 && (isBlank(b[p - 1]) || b[p - 1] == '\n'))
        --p;
    if (p == 0 || QStringLiteral("(,=:?&|!{}[;>").contains(QChar(b[p - 1])))
        return true;
    return p >= 6 && matchAt(b, p - 6, end, QStringLiteral("return")) && (p == 6 || !isIdentChar(b[p - 7]));
}

// The JSX tag from the '<' at `i`: its name, its attributes and their
// strings, a {...} in it left plain. Where it ends.
NSUInteger scanJsxTag(const unichar *b, NSUInteger i, NSUInteger end, std::vector<Span> &out)
{
    const auto add = [&out](NSUInteger from, NSUInteger to, HighlightStyle s) {
        if (to > from)
            out.push_back({from, to - from, s});
    };
    const NSUInteger limit = std::min(end, i + 4000);
    NSUInteger j = i + 1;
    if (j < limit && b[j] == '/')
        ++j;
    while (j < limit && (isIdentChar(b[j]) || b[j] == '.' || b[j] == '-' || b[j] == ':'))
        ++j;
    add(i, j, Tag);
    while (j < limit) {
        const unichar c = b[j];
        if (c == '>') {
            add(j, j + 1, Tag);
            return j + 1;
        }
        if (c == '/' && j + 1 < limit && b[j + 1] == '>') {
            add(j, j + 2, Tag);
            return j + 2;
        }
        if (c == '"' || c == '\'') {
            NSUInteger to = j + 1;
            while (to < limit && b[to] != c)
                ++to;
            to = std::min(to + 1, limit);
            add(j, to, String);
            j = to;
        } else if (c == '{') {
            int depth = 0;
            for (; j < limit; ++j) {
                if (b[j] == '{') {
                    ++depth;
                } else if (b[j] == '}' && --depth == 0) {
                    ++j;
                    break;
                }
            }
        } else if (isIdentStart(c)) {
            NSUInteger to = j + 1;
            while (to < limit && (isIdentChar(b[to]) || b[to] == '-' || b[to] == ':'))
                ++to;
            add(j, to, Attr);
            j = to;
        } else if (c == '<') {
            return j;
        } else {
            ++j;
        }
    }
    return j;
}

bool hasSmallLetter(const unichar *b, NSUInteger from, NSUInteger to)
{
    for (; from < to; ++from) {
        if (b[from] >= 'a' && b[from] <= 'z')
            return true;
    }
    return false;
}

// Colors `b` up to `end` by `sx`. `inBlock`: 1 + the index of the block
// comment the text begins in, or 0.
void scanCode(const Syntax &sx, const unichar *b, NSUInteger end, int inBlock, std::vector<Span> &out)
{
    const auto add = [&out](NSUInteger from, NSUInteger to, HighlightStyle s) {
        if (to > from && s != Plain)
            out.push_back({from, to - from, s});
    };
    // Where block comment `bl` closes, from `from`, `depth` deep in it; for
    // one that opens and closes at a line's start, `from` is a line's start.
    const auto blockEnd = [&](const BlockComment &bl, NSUInteger from, int depth) -> NSUInteger {
        if (bl.lineStart) {
            for (NSUInteger j = from; j < end; j = lineEndFrom(b, j, end) + 1) {
                if (matchAt(b, j, end, bl.close))
                    return lineEndFrom(b, j, end);
            }
            return end;
        }
        NSUInteger j = from;
        while (j < end) {
            if (matchAt(b, j, end, bl.close)) {
                j += NSUInteger(bl.close.size());
                if (--depth == 0)
                    return j;
            } else if (bl.nested && matchAt(b, j, end, bl.open)) {
                j += NSUInteger(bl.open.size());
                ++depth;
            } else {
                ++j;
            }
        }
        return end;
    };
    NSUInteger i = 0;
    NSUInteger lineBegin = 0;
    NSUInteger codeEnd = end;   // past it, to codeLineEnd, the line is not code (fixed columns)
    NSUInteger codeLineEnd = end;
    bool firstOnLine = true;    // nothing but blanks before `i` on its line
    bool instruction = false;   // the next name is the line's instruction (assembly)
    NSUInteger marked = 0;      // past the last : { ; or } before `markedTo` (hashColors)
    NSUInteger markedTo = 0;
    // A line's start, and its columns in the languages that give some a
    // meaning. Where its code starts.
    const auto beginLine = [&](NSUInteger at) -> NSUInteger {
        lineBegin = at;
        firstOnLine = true;
        instruction = sx.firstWordKeyword;
        const NSUInteger lineEnd = lineEndFrom(b, at, end);
        codeEnd = end;   // a string over lines carries on past it, into lines this did not begin
        codeLineEnd = lineEnd;
        if (at == lineEnd)
            return at;
        if (!sx.firstColumn.isEmpty() && sx.firstColumn.contains(QChar(b[at]))) {
            add(at, lineEnd, Comment);
            return lineEnd;
        }
        if (sx.lastColumn > 0 && lineEnd - at > NSUInteger(sx.lastColumn))
            codeEnd = at + NSUInteger(sx.lastColumn);
        if (sx.cobolColumns) {
            // The fixed form: the first six columns blank or a sequence number.
            NSUInteger k = at;
            while (k < lineEnd && k < at + 6 && (isDigit(b[k]) || b[k] == ' '))
                ++k;
            if (k == at + 6 && k < lineEnd) {
                add(at, k, Comment);
                if (b[k] == '*' || b[k] == '/') {
                    add(k, lineEnd, Comment);
                    return lineEnd;
                }
                if (lineEnd - at > 72)
                    codeEnd = at + 72;
                return k + 1;
            }
        }
        return at;
    };
    const auto take = [&](NSUInteger to, HighlightStyle s) {
        add(i, to, s);
        i = to;
        firstOnLine = false;
    };
    if (inBlock > 0 && size_t(inBlock) <= sx.blocks.size()) {
        i = blockEnd(sx.blocks[size_t(inBlock) - 1], 0, 1);
        add(0, i, Comment);
        firstOnLine = false;
    } else {
        i = beginLine(0);
    }
    while (i < end) {
        const unichar c = b[i];
        if (c == '\n') {
            i = beginLine(i + 1);
            continue;
        }
        if (i >= codeEnd && i < codeLineEnd) {
            take(codeLineEnd, Comment);
            continue;
        }
        if (isBlank(c)) {
            ++i;
            continue;
        }
        bool taken = false;
        for (const BlockComment &bl : sx.blocks) {
            if ((bl.lineStart && i != lineBegin) || !matchAt(b, i, end, bl.open))
                continue;
            take(bl.lineStart ? blockEnd(bl, lineEndFrom(b, i, end) + 1, 1)
                              : blockEnd(bl, i + NSUInteger(bl.open.size()), 1), Comment);
            taken = true;
            break;
        }
        if (taken)
            continue;
        if (opensLineComment(sx, b, i, end, lineBegin)) {
            NSUInteger to = lineEndFrom(b, i, end);
            if (sx.longBrackets && matchAt(b, i, end, QStringLiteral("--"))) {
                const NSUInteger close = longBracketEnd(b, i + 2, end);   // --[==[ ... ]==]
                if (close != NSNotFound)
                    to = close;
            }
            take(to, Comment);
            continue;
        }
        for (const QString &s : sx.lineStrings) {
            if (matchAt(b, i, end, s)) {
                take(lineEndFrom(b, i, end), String);
                taken = true;
                break;
            }
        }
        if (taken)
            continue;
        if (firstOnLine && sx.directives.contains(QChar(c))) {
            take(lineEndFrom(b, i, end), Directive);
            continue;
        }
        if (firstOnLine && sx.directiveWords.contains(QChar(c)) && i + 1 < end && isIdentStart(b[i + 1])) {
            NSUInteger to = i + 1;
            while (to < end && isIdentChar(b[to]))
                ++to;
            take(to, Directive);
            continue;
        }
        if (sx.sections && firstOnLine && c == '[') {
            const NSUInteger lineEnd = lineEndFrom(b, i, end);
            NSUInteger to = i;
            while (to < lineEnd && b[to] != ']')
                ++to;
            take(std::min(to + 1, lineEnd), Tag);
            continue;
        }
        if (sx.yamlKeys && firstOnLine) {
            if (c == '-' && (i + 1 >= end || isBlank(b[i + 1]) || b[i + 1] == '\n')) {
                add(i, i + 1, Keyword);
                ++i;
                continue;   // a key may follow on the same line
            }
            const NSUInteger colon = yamlKeyEnd(b, i, lineEndFrom(b, i, end));
            if (colon != NSNotFound) {
                add(i, colon, Key);
                i = colon + 1;
                firstOnLine = false;
                continue;
            }
        }
        if (sx.labels && firstOnLine) {
            NSUInteger to = i;
            while (to < end && (isNameChar(sx, b[to]) || b[to] == '.' || b[to] == '@' || b[to] == '$'))
                ++to;
            if (to > i && to < end && b[to] == ':' && !(to + 1 < end && b[to + 1] == '=')) {
                add(i, to, Key);
                i = to + 1;
                firstOnLine = false;
                continue;   // the line's instruction may follow
            }
        }
        if (sx.batchLabels && firstOnLine && c == ':' && i + 1 < end && isIdentStart(b[i + 1])) {
            NSUInteger to = i + 1;
            while (to < end && (isNameChar(sx, b[to]) || b[to] == '-' || b[to] == '.'))
                ++to;
            take(to, Key);
            continue;
        }
        if (sx.verbatimStrings && c == '@' && i + 1 < end && b[i + 1] == '"') {
            NSUInteger to = i + 2;
            while (to < end) {
                if (b[to] == '"') {
                    if (to + 1 < end && b[to + 1] == '"') {
                        to += 2;
                        continue;
                    }
                    ++to;
                    break;
                }
                ++to;
            }
            take(to, String);
            continue;
        }
        if (sx.longBrackets && c == '[') {
            const NSUInteger close = longBracketEnd(b, i, end);
            if (close != NSNotFound) {
                take(close, String);
                continue;
            }
        }
        if (!sx.charQuote.isNull() && c == sx.charQuote.unicode()) {
            // x' (Haskell, Julia) is a name, not the start of a character.
            const bool afterName = i > lineBegin && (isIdentChar(b[i - 1]) || b[i - 1] == c);
            NSUInteger to = NSNotFound;
            if (!afterName && i + 2 < end && b[i + 1] != '\n' && b[i + 1] != c) {
                NSUInteger j = i + 1;
                if (!sx.escape.isNull() && b[j] == sx.escape.unicode()) {
                    j += 2;
                    while (j < end && j < i + 12 && b[j] != c && b[j] != '\n')
                        ++j;
                } else {
                    ++j;
                    if (j < end && QChar::isLowSurrogate(b[j]))
                        ++j;
                }
                if (j < end && b[j] == c)
                    to = j + 1;
            }
            if (to != NSNotFound) {
                take(to, String);
            } else {
                ++i;   // Rust's 'a, Ada's X'First: not a string
                firstOnLine = false;
            }
            continue;
        }
        const bool transpose = sx.tickIsTranspose && c == '\'' && i > lineBegin
            && (isIdentChar(b[i - 1]) || b[i - 1] == ')' || b[i - 1] == ']' || b[i - 1] == '\'' || b[i - 1] == '.');
        if (!transpose && sx.quotes.contains(QChar(c))) {
            NSUInteger to;
            if (sx.tripleQuotes && i + 2 < end && b[i + 1] == c && b[i + 2] == c) {
                const QString triple(3, QChar(c));
                const NSUInteger close = findFrom(b, i + 3, end, triple);
                to = close < end ? close + 3 : end;
            } else {
                const bool overLines = sx.multiline.contains(QChar(c));
                const unichar escape = sx.rawQuotes.contains(QChar(c)) ? 0 : sx.escape.unicode();
                to = i + 1;
                while (to < end && b[to] != c && (overLines || b[to] != '\n')) {
                    if (escape && b[to] == escape && to + 1 < end)
                        ++to;
                    ++to;
                }
                if (to < end && b[to] == c)
                    ++to;
            }
            HighlightStyle s = String;
            if (sx.keyBeforeColon) {
                const NSUInteger k = skipBlanks(b, to, end);
                if (k < end && b[k] == ':' && !(k + 1 < end && b[k + 1] == '='))
                    s = Key;
            }
            take(to, s);
            continue;
        }
        if (sx.dollarChars && c == '$' && i + 1 < end && b[i + 1] != '\n') {
            take(std::min(end, i + (b[i + 1] == '\\' ? 3 : 2)), String);
            continue;
        }
        if (sx.shellVars && c == '$' && i + 1 < end) {
            NSUInteger to = i + 1;
            if (b[to] == '{') {
                while (to < end && b[to] != '}' && b[to] != '\n')
                    ++to;
                if (to < end && b[to] == '}')
                    ++to;
            } else if (isIdentChar(b[to])) {
                while (to < end && isIdentChar(b[to]))
                    ++to;
            } else if (QStringLiteral("@*#?$!-0123456789").contains(QChar(b[to]))) {
                ++to;
            }
            if (to > i + 1) {
                take(to, Variable);
                continue;
            }
        }
        if (sx.makeVars && c == '$' && i + 1 < end) {
            NSUInteger to = i + 1;
            if (b[to] == '$' && to + 1 < end && (isIdentStart(b[to + 1]) || b[to + 1] == '(' || b[to + 1] == '{' || b[to + 1] == '['))
                ++to;   // qmake's $$NAME, $${NAME}, $$[NAME]
            const unichar open = b[to];
            if (open == '(' || open == '{' || open == '[') {
                const unichar close = open == '(' ? ')' : open == '{' ? '}' : ']';
                int depth = 0;
                for (; to < end && b[to] != '\n'; ++to) {
                    if (b[to] == open) {
                        ++depth;
                    } else if (b[to] == close && --depth == 0) {
                        ++to;
                        break;
                    }
                }
            } else if (b[i + 1] == '$' && to == i + 2) {
                while (to < end && isIdentChar(b[to]))
                    ++to;
            } else if (isIdentChar(open) || QStringLiteral("@<^*?%$+|").contains(QChar(open))) {
                ++to;   // $@, $<, $X
            }
            if (to > i + 1) {
                take(to, Variable);
                continue;
            }
        }
        if (sx.percentVars && c == '%' && i + 1 < end) {
            NSUInteger to = i + 1;
            if (b[to] == '%') {
                ++to;   // %%i, %%~nxi
                while (to < end && (isIdentChar(b[to]) || b[to] == '~'))
                    ++to;
            } else if (isDigit(b[to]) || b[to] == '*') {
                ++to;   // %1, %*
            } else if (b[to] == '~') {
                while (to < end && (isIdentChar(b[to]) || b[to] == '~' || b[to] == '$' || b[to] == ':'))
                    ++to;   // %~dp0
            } else {
                NSUInteger close = to;
                while (close < end && close < i + 64 && b[close] != '%' && b[close] != '\n' && b[close] != '"')
                    ++close;
                if (close < end && b[close] == '%' && close > to)
                    to = close + 1;   // %NAME%, %NAME:~0,5%
            }
            if (to > i + 1) {
                take(to, Variable);
                continue;
            }
        }
        if (!sx.sigils.isEmpty() && sx.sigils.contains(QChar(c)) && i + 1 < end) {
            NSUInteger to = i + 1;
            if (b[to] == c)
                ++to;   // @@name (Ruby)
            if (to < end && isIdentStart(b[to])) {
                while (to < end && isIdentChar(b[to]))
                    ++to;
                take(to, Variable);
                continue;
            }
        }
        if (!sx.decorators.isEmpty() && sx.decorators.contains(QChar(c)) && i + 1 < end
            && !(i > lineBegin && isIdentChar(b[i - 1]))) {
            if (c == '#' && (b[i + 1] == '[' || (b[i + 1] == '!' && i + 2 < end && b[i + 2] == '['))) {
                // #[derive(Debug)] (Rust), #[Attribute] (PHP)
                NSUInteger to = i + 1;
                int depth = 0;
                for (; to < end && b[to] != '\n'; ++to) {
                    if (b[to] == '[') {
                        ++depth;
                    } else if (b[to] == ']' && --depth == 0) {
                        ++to;
                        break;
                    }
                }
                take(to, Attr);
                continue;
            }
            if (isIdentStart(b[i + 1])) {
                NSUInteger to = i + 1;
                while (to < end && (isIdentChar(b[to]) || b[to] == '-'))
                    ++to;
                take(to, Attr);
                instruction = false;
                continue;
            }
        }
        if (sx.colonSymbols && c == ':' && i + 1 < end && isIdentStart(b[i + 1])
            && !(i > lineBegin && (isNameChar(sx, b[i - 1]) || b[i - 1] == ':'))) {
            NSUInteger to = i + 1;
            while (to < end && (isNameChar(sx, b[to]) || b[to] == '?' || b[to] == '!'))
                ++to;
            take(to, Literal);
            continue;
        }
        if (sx.jsxTags && c == '<' && opensJsxTag(b, i, end)) {
            i = scanJsxTag(b, i, end, out);
            firstOnLine = false;
            continue;
        }
        const bool afterWord = i > 0 && (isIdentChar(b[i - 1]) || b[i - 1] == '.');
        if (!afterWord) {
            NSUInteger to = 0;
            if (sx.dollarHex && c == '$' && i + 1 < end && isHexDigit(b[i + 1]))
                to = i + 1;   // $FF
            else if (sx.ampersandHex && c == '&' && i + 2 < end && QStringLiteral("hHoObB").contains(QChar(b[i + 1]))
                     && isHexDigit(b[i + 2]))
                to = i + 2;   // &HFF
            else if (sx.percentBinary && c == '%' && i + 1 < end && (b[i + 1] == '0' || b[i + 1] == '1'))
                to = i + 1;   // %1010
            else if (sx.hashColors && c == '#') {
                NSUInteger digits = i + 1;
                while (digits < end && isHexDigit(b[digits]))
                    ++digits;
                const NSUInteger count = digits - i - 1;
                // A ':' before it on the line, not after a { ; or }. Looked for
                // only back to the '#' before: a line can be full of them.
                NSUInteger k = i;
                while (k > markedTo && !QStringLiteral(":{;}").contains(QChar(b[k - 1])))
                    --k;
                if (k > markedTo)
                    marked = k;
                markedTo = i;
                if ((count == 3 || count == 4 || count == 6 || count == 8)
                    && !(digits < end && isNameChar(sx, b[digits])) && marked > lineBegin && b[marked - 1] == ':')
                    to = digits;
            }
            if (to) {
                while (to < end && isIdentChar(b[to]))
                    ++to;
                take(to, Number);
                continue;
            }
        }
        const bool signedNumber = c == '-' && i + 1 < end && isDigit(b[i + 1])
            && !(i > 0 && (isIdentChar(b[i - 1]) || b[i - 1] == ')' || b[i - 1] == ']'));
        if (!afterWord && (isDigit(c) || signedNumber || (c == '.' && i + 1 < end && isDigit(b[i + 1])))) {
            NSUInteger to = i + 1;
            const bool hex = c == '0' && i + 1 < end && (b[i + 1] == 'x' || b[i + 1] == 'X');
            while (to < end) {
                const unichar d = b[to];
                if (isIdentChar(d) || (d == '.' && to + 1 < end && isDigit(b[to + 1])))
                    ++to;   // not a '.' that ends a sentence (Smalltalk, COBOL) or opens a range
                else if ((d == '+' || d == '-') && !hex && (b[to - 1] == 'e' || b[to - 1] == 'E'))
                    ++to;
                else if (d == '\'' && sx.ticksInNumbers && to + 1 < end && isIdentChar(b[to + 1]))
                    to += 2;   // 8'hFF, 1'000
                else
                    break;
            }
            take(to, Number);
            continue;
        }
        if (isIdentStart(c) || (sx.dollarIdent && c == '$')) {
            NSUInteger to = i + 1;
            while (to < end && (isNameChar(sx, b[to]) || (sx.dollarIdent && b[to] == '$')
                                || ((sx.keyBeforeEquals || sx.keyBeforeColon) && (b[to] == '-' || b[to] == '.'))))
                ++to;
            QString word(reinterpret_cast<const QChar *>(b + i), qsizetype(to - i));
            if (sx.caseInsensitive)
                word = word.toLower();
            if (!sx.commentWords.isEmpty() && sx.commentWords.contains(word)) {
                take(lineEndFrom(b, i, end), Comment);   // REM
                continue;
            }
            HighlightStyle s = Plain;
            bool label = false;
            const NSUInteger k = skipBlanks(b, to, end);
            const bool assigns = k < end
                && (b[k] == '=' || (k + 1 < end && b[k + 1] == '=' && (b[k] == ':' || b[k] == '?' || b[k] == '+')));
            if (sx.keyBeforeEquals && firstOnLine && assigns)
                s = Key;
            else if (sx.keyBeforeColon && k < end && b[k] == ':' && !(k + 1 < end && (b[k + 1] == ':' || b[k + 1] == '=')))
                s = Key;
            else if (sx.keywords.contains(word))
                s = Keyword;
            else if (sx.types.contains(word))
                s = Type;
            else if (sx.literals.contains(word))
                s = Literal;
            else if (sx.registers.contains(word))
                s = Variable;
            else if (instruction && sx.labels && i == lineBegin)
                s = Key, label = true;   // a label without ':', in the first column (6502, MASM)
            else if (instruction)
                s = Keyword;
            else if (sx.capitalVariables && (c == '_' || (c >= 'A' && c <= 'Z')))
                s = Variable;
            else if (sx.capitalTypes && c >= 'A' && c <= 'Z' && hasSmallLetter(b, i + 1, to))
                s = Type;
            instruction = label;
            take(to, s);
            continue;
        }
        ++i;
        firstOnLine = false;
    }
}

// XML and HTML: state 0 text, 1 in a comment, 2 in a tag; and in a page's
// <script> (3), <style> (4, 5 when it is Sass or Less) and PHP (6), whose
// code scanCode colors, `inBlock` whether the text begins in one of its
// /* */ comments.
void scanXml(const unichar *b, NSUInteger end, int state, bool inBlock, std::vector<Span> &out)
{
    const auto add = [&out](NSUInteger from, NSUInteger to, HighlightStyle s) {
        if (to > from)
            out.push_back({from, to - from, s});
    };
    // The code from `from` in `language`, to `close` or the end. Where it ends.
    const auto embedded = [&](NSUInteger from, const char *language, const QString &close, bool anyCase,
                              bool startsInBlock) {
        const NSUInteger stop = findFrom(b, from, end, close, anyCase);
        if (const Syntax *sx = syntaxFor(QString::fromLatin1(language))) {
            std::vector<Span> spans;
            scanCode(*sx, b + from, stop - from, startsInBlock ? 1 : 0, spans);
            for (Span s : spans) {
                s.at += from;
                out.push_back(s);
            }
        }
        return stop;
    };
    const QString scriptClose = QStringLiteral("</script");
    const QString styleClose = QStringLiteral("</style");
    const QString phpClose = QStringLiteral("?>");
    const QString commentClose = QStringLiteral("-->");
    NSUInteger i = 0;
    if (state >= 3) {
        if (state == 6) {
            i = embedded(0, "php", phpClose, false, inBlock);
            if (matchAt(b, i, end, phpClose)) {
                add(i, i + 2, Tag);
                i += 2;
            }
        } else {
            i = state == 3 ? embedded(0, "js", scriptClose, true, inBlock)
                           : embedded(0, state == 5 ? "scss" : "css", styleClose, true, inBlock);
        }
        state = 0;
    }
    QString tagName;          // the open tag's, in lower case
    NSUInteger tagStart = 0;
    while (i < end) {
        if (state == 1) {
            const NSUInteger close = findFrom(b, i, end, commentClose);
            const NSUInteger stop = close < end ? close + 3 : end;
            add(i, stop, Comment);
            i = stop;
            state = 0;
            continue;
        }
        const unichar c = b[i];
        if (state == 2) {
            if (c == '>' || (c == '/' && i + 1 < end && b[i + 1] == '>') || (c == '?' && i + 1 < end && b[i + 1] == '>')) {
                const NSUInteger stop = c == '>' ? i + 1 : i + 2;
                add(i, stop, Tag);
                i = stop;
                state = 0;
                if (c == '>' && tagName == QLatin1String("script")) {
                    i = embedded(i, "js", scriptClose, true, false);
                } else if (c == '>' && tagName == QLatin1String("style")) {
                    const QString tag = QString(reinterpret_cast<const QChar *>(b + tagStart), qsizetype(stop - tagStart)).toLower();
                    const bool sass = tag.contains(QLatin1String("scss")) || tag.contains(QLatin1String("sass"))
                        || tag.contains(QLatin1String("less"));
                    i = embedded(i, sass ? "scss" : "css", styleClose, true, false);
                }
                tagName.clear();
            } else if (c == '"' || c == '\'') {
                NSUInteger stop = i + 1;
                while (stop < end && b[stop] != c)
                    ++stop;
                stop = std::min(stop + 1, end);
                add(i, stop, String);
                i = stop;
            } else if (isIdentStart(c)) {
                NSUInteger stop = i + 1;
                while (stop < end && (isIdentChar(b[stop]) || b[stop] == ':' || b[stop] == '-' || b[stop] == '.'))
                    ++stop;
                add(i, stop, Attr);
                i = stop;
            } else {
                ++i;
            }
            continue;
        }
        if (c == '<') {
            if (matchAtNoCase(b, i, end, QStringLiteral("<?php")) || matchAt(b, i, end, QStringLiteral("<?="))) {
                const NSUInteger open = i + (b[i + 2] == '=' ? 3 : 5);
                add(i, open, Tag);
                i = embedded(open, "php", phpClose, false, false);
                if (matchAt(b, i, end, phpClose)) {
                    add(i, i + 2, Tag);
                    i += 2;
                }
                continue;
            }
            if (matchAt(b, i, end, QStringLiteral("<!--"))) {
                const NSUInteger close = findFrom(b, i + 4, end, commentClose);
                const NSUInteger stop = close < end ? close + 3 : end;
                add(i, stop, Comment);
                i = stop;
                continue;
            }
            if (matchAt(b, i, end, QStringLiteral("<![CDATA["))) {
                const NSUInteger close = findFrom(b, i + 9, end, QStringLiteral("]]>"));
                const NSUInteger stop = close < end ? close + 3 : end;
                add(i, stop, String);
                i = stop;
                continue;
            }
            if (i + 1 < end && (b[i + 1] == '!' || b[i + 1] == '?')) {
                NSUInteger stop = i + 2;
                while (stop < end && b[stop] != '>')
                    ++stop;
                stop = std::min(stop + 1, end);
                add(i, stop, Keyword);
                i = stop;
                continue;
            }
            NSUInteger stop = i + 1;
            if (stop < end && b[stop] == '/')
                ++stop;
            const NSUInteger name = stop;
            while (stop < end && (isIdentChar(b[stop]) || b[stop] == ':' || b[stop] == '-' || b[stop] == '.'))
                ++stop;
            tagName = name == i + 1 ? QString(reinterpret_cast<const QChar *>(b + name), qsizetype(stop - name)).toLower()
                                    : QString();
            tagStart = i;
            add(i, stop, Tag);
            i = stop;
            state = 2;
            continue;
        }
        if (c == '&') {
            NSUInteger stop = i + 1;
            while (stop < end && stop < i + 12 && b[stop] != ';' && !isBlank(b[stop]) && b[stop] != '\n')
                ++stop;
            if (stop < end && b[stop] == ';') {
                add(i, stop + 1, Number);
                i = stop + 1;
                continue;
            }
        }
        ++i;
    }
}

void scanMarkdown(const unichar *b, NSUInteger end, bool inFence, std::vector<Span> &out)
{
    const auto add = [&out](NSUInteger from, NSUInteger to, HighlightStyle s) {
        if (to > from)
            out.push_back({from, to - from, s});
    };
    NSUInteger line = 0;
    while (line < end) {
        const NSUInteger lineEnd = lineEndFrom(b, line, end);
        NSUInteger t = line;
        while (t < lineEnd && t < line + 3 && b[t] == ' ')
            ++t;
        const bool fence = matchAt(b, t, lineEnd, QStringLiteral("```")) || matchAt(b, t, lineEnd, QStringLiteral("~~~"));
        if (fence || inFence) {
            add(line, lineEnd, String);
            if (fence)
                inFence = !inFence;
        } else if (t < lineEnd && b[t] == '#') {
            NSUInteger h = t;
            while (h < lineEnd && b[h] == '#')
                ++h;
            if (h - t <= 6 && (h == lineEnd || b[h] == ' '))
                add(line, lineEnd, Heading);
        } else if (t < lineEnd && b[t] == '>') {
            add(line, lineEnd, Comment);
        } else {
            NSUInteger i = t;
            if (i + 1 < lineEnd && (b[i] == '-' || b[i] == '*' || b[i] == '+') && b[i + 1] == ' ') {
                add(i, i + 1, Keyword);
                i += 2;
            } else {
                NSUInteger d = i;
                while (d < lineEnd && isDigit(b[d]))
                    ++d;
                if (d > i && d + 1 < lineEnd && (b[d] == '.' || b[d] == ')') && b[d + 1] == ' ') {
                    add(i, d + 1, Keyword);
                    i = d + 2;
                }
            }
            NSUInteger close = i;   // the next ']', looked for once: a line can be full of '['
            while (i < lineEnd) {
                if (b[i] == '`') {
                    NSUInteger stop = i + 1;
                    while (stop < lineEnd && b[stop] != '`')
                        ++stop;
                    stop = std::min(stop + 1, lineEnd);
                    add(i, stop, String);
                    i = stop;
                } else if (b[i] == '[') {
                    if (close <= i)
                        close = i + 1;
                    while (close < lineEnd && b[close] != ']')
                        ++close;
                    if (close + 1 < lineEnd && b[close + 1] == '(') {
                        NSUInteger paren = close + 2;
                        while (paren < lineEnd && b[paren] != ')')
                            ++paren;
                        paren = std::min(paren + 1, lineEnd);
                        add(i, close + 1, Key);
                        add(close + 1, paren, Attr);
                        i = paren;
                    } else {
                        ++i;
                    }
                } else {
                    ++i;
                }
            }
        }
        line = lineEnd + 1;
    }
}

// ---- color themes ------------------------------------------------------------------
//
// A theme colors the editor of a file: its text, selection, caret and line
// numbers, and each style. Chosen for a group of languages in Settings >
// Editor (colorGroupOf), or for one file in its status bar. Each has a
// variant for a dark background and one for a light one, the one used told
// by the background's luminance (lightText), then each color made readable
// on that background (readable): a profile's or a custom background can be
// any. "profile", the default, is the profile's text color with the colors
// the editor always had.
//
// The background is chosen apart (backgroundChoice): the profile's, the
// theme's dark or light one, either as macOS's appearance is (auto), or a
// color of the person's (custom).

struct ThemeVariant
{
    const char *background;             // the theme's, chosen as Dark or Light
    const char *text;                   // nullptr: the profile's
    const char *selection;              // a tint, 75% over the background; nullptr: the text's, 30%
    const char *styles[StyleCount];     // Plain's (nullptr) is the text's
};

struct ColorTheme
{
    const char *id;
    const char *name;
    ThemeVariant dark;
    ThemeVariant light;
};

// Every color checked against its variant's background (WCAG ratio): the
// text and every style at least 4.5:1.
const std::vector<ColorTheme> &colorThemes()
{
    //                                            Comment    String     Number     Keyword    Key        Tag
    //                                            Attr       Literal    Heading    Variable   Type       Directive
    static const std::vector<ColorTheme> themes = {
        { "profile", "Same as Profile",
          { "#1E1E1E", nullptr, nullptr,
            { nullptr, "#6A9955", "#CE9178", "#B5CEA8", "#C586C0", "#9CDCFE", "#569CD6",
                       "#9CDCFE", "#569CD6", "#569CD6", "#4FC1FF", "#4EC9B0", "#C586C0" } },
          { "#FFFFFF", nullptr, nullptr,
            { nullptr, "#008000", "#A31515", "#098658", "#AF00DB", "#0451A5", "#800000",
                       "#E50000", "#0000FF", "#0000FF", "#001080", "#267F99", "#AF00DB" } } },
        { "green", "Green Phosphor",
          { "#0A140C", "#4AF27A", "#1A5C30",
            { nullptr, "#2EA356", "#C2FF7A", "#7DFFC4", "#D8FFE0", "#8CFFA8", "#D8FFE0",
                       "#8CFFA8", "#7DFFC4", "#D8FFE0", "#A6FFBF", "#5CFFD0", "#E2FF8A" } },
          { "#EEF6EE", "#0E4A1E", "#B9DEC2",
            { nullptr, "#4A7556", "#2F5F00", "#006248", "#08351A", "#1F5E2E", "#08351A",
                       "#1F5E2E", "#006248", "#08351A", "#2D6A3E", "#005E44", "#4F5E00" } } },
        { "amber", "Amber Phosphor",
          { "#160F02", "#FFB000", "#5C3D00",
            { nullptr, "#B87A00", "#FFD27A", "#FFE3A3", "#FFF0D6", "#FFC34D", "#FFF0D6",
                       "#FFC34D", "#FFE3A3", "#FFF0D6", "#FFCB6B", "#FFDA94", "#FF9A4D" } },
          { "#FFF6E5", "#5A3A00", "#F2D9A6",
            { nullptr, "#7D5F33", "#8A4B00", "#6E4A00", "#3D2600", "#6B4400", "#3D2600",
                       "#6B4400", "#6E4A00", "#3D2600", "#6E4E0E", "#694610", "#963B00" } } },
        // A DOS-era editor's: yellow and white on blue.
        { "blue", "Blue Editor",
          { "#0000AA", "#FFFF55", "#0000FF",
            { nullptr, "#AAAAAA", "#55FFFF", "#FF77FF", "#FFFFFF", "#55FFFF", "#FFFFFF",
                       "#55FF55", "#FF77FF", "#FFFFFF", "#55FF55", "#55FF55", "#FF8888" } },
          { "#E6EBFF", "#00007A", "#B8C4FF",
            { nullptr, "#55557A", "#006070", "#800080", "#000040", "#006070", "#000040",
                       "#005E00", "#800080", "#000040", "#005E00", "#005E00", "#990000" } } },
        { "studio", "Studio",
          { "#1F1F24", "#DFDFE0", "#2F4F73",
            { nullptr, "#7F8C98", "#FC6A5D", "#D0BF69", "#FC5FA3", "#67B7A4", "#FC5FA3",
                       "#D69A66", "#FC5FA3", "#5DD8FF", "#67B7A4", "#5DD8FF", "#FD8F3F" } },
          { "#FFFFFF", "#1D1D1F", "#B2D7FF",
            { nullptr, "#5D6C79", "#C41A16", "#1C00CF", "#9B2393", "#326D74", "#9B2393",
                       "#815F03", "#9B2393", "#0B4F79", "#326D74", "#0B4F79", "#643820" } } },
        { "paper", "Paper",
          { "#0D1117", "#E6EDF3", "#264F78",
            { nullptr, "#8B949E", "#A5D6FF", "#79C0FF", "#FF7B72", "#79C0FF", "#7EE787",
                       "#79C0FF", "#79C0FF", "#79C0FF", "#FFA657", "#FFA657", "#D2A8FF" } },
          { "#FFFFFF", "#1F2328", "#B6E3FF",
            { nullptr, "#59636E", "#0A3069", "#0550AE", "#CF222E", "#0550AE", "#116329",
                       "#0550AE", "#0550AE", "#0550AE", "#953800", "#953800", "#8250DF" } } },
    };
    return themes;
}

const ColorTheme &colorTheme(const QString &id)
{
    for (const ColorTheme &t : colorThemes())
        if (id == QLatin1String(t.id))
            return t;
    return colorThemes().front();
}

// Light text reads better on `background` than dark: white has the higher
// contrast on it (its luminance under about 0.18).
bool lightText(const QColor &background)
{
    return CodeHighlighter::contrast(Qt::white, background) >= CodeHighlighter::contrast(Qt::black, background);
}

// `c`, or, short of `ratio` on `background`, mixed towards white or black,
// whichever reads better there, until it has it. Black or white has 4.58:1
// at least on any background, so 4.5 is always reached.
QColor readable(const QColor &c, const QColor &background, double ratio)
{
    if (CodeHighlighter::contrast(c, background) >= ratio)
        return c;
    const QColor towards = lightText(background) ? QColor(Qt::white) : QColor(Qt::black);
    for (int step = 1; step <= 20; ++step) {
        const QColor m = CodeHighlighter::mix(c, towards, step / 20.0);
        if (CodeHighlighter::contrast(m, background) >= ratio)
            return m;
    }
    return towards;
}

// The groups of Settings > Editor (defaultAppGroupList) whose files take the
// colors chosen there, by key, and their languages (languageNames): every
// language is in one. PDFs and pictures have none.
const std::vector<std::pair<const char *, const char *>> &colorGroupLanguages()
{
    static const std::vector<std::pair<const char *, const char *>> groups = {
        { "json", "json" },
        { "markdown", "markdown" },
        { "yaml", "yaml" },
        { "xml", "xml" },
        { "text", "plain" },
        { "web", "css scss js jsx tsx typescript html" },
        { "apple", "swift objc objcpp" },
        { "c", "c cpp" },
        { "dotnet", "csharp fsharp vb sln" },
        { "scripts", "python shell perl ruby lua powershell batch tcl awk" },
        { "languages", "java kotlin go rust dart scala groovy haskell erlang elixir lisp julia nim zig sql "
                       "verilog vhdl r matlab prolog proto qml glsl" },
        { "old", "asm cobol fortran fortran-fixed pascal ada smalltalk" },
        { "build", "make cmake toml ini env dockerfile" },
    };
    return groups;
}

QString colorGroupOf(const QString &language)
{
    static const QHash<QString, QString> byLanguage = [] {
        QHash<QString, QString> h;
        for (const auto &g : colorGroupLanguages())
            for (const QString &l : QString::fromLatin1(g.second).split(QLatin1Char(' '), Qt::SkipEmptyParts))
                h.insert(l, QString::fromLatin1(g.first));
        return h;
    }();
    return byLanguage.value(language);
}

// What was chosen for one file in its pane (its status bar's theme, its
// header's background), by its path: kept while the app runs, for its next
// pane or reload, as a chosen language is; not saved. "" follows its group.
struct FileColors
{
    QString theme;
    QString background;
    QColor custom;
};

QHash<QString, FileColors> &chosenColors()
{
    static QHash<QString, FileColors> chosen;
    return chosen;
}

// ---- what a file is -----------------------------------------------------------------

struct Detected
{
    QString kind;       // text, pdf, image, web, quicklook, binary, missing
    QString language;
    QString message;    // for binary and missing
    QString typeName;   // the type's description (Quick Look)
    bool canPreview = false;
};

// The language of text file `path`: from its name or, where an extension is
// shared (.h, .m, .pl, .fs, .inc, .cl), what the file holds; without a known
// name, its first line.
QString languageOf(const QString &path, NSData *head)
{
    const QFileInfo info(path);
    const QString name = info.fileName().toLower();
    const QString ext = info.suffix().toLower();
    static const QHash<QString, QString> byExt = [] {
        QHash<QString, QString> h;
        const auto put = [&h](const char *exts, const char *lang) {
            for (const QString &e : QString::fromLatin1(exts).split(QLatin1Char(' '), Qt::SkipEmptyParts))
                h.insert(e, QString::fromLatin1(lang));
        };
        put("json jsonc json5 geojson webmanifest har ipynb", "json");
        put("xml plist svg xsd xsl xslt storyboard xib csproj fsproj vbproj vcxproj props targets nuspec resx rss "
            "atom xaml", "xml");
        put("html htm xhtml shtml vue svelte php phtml php3 php4 php5 phps", "html");
        put("yaml yml", "yaml");
        put("toml", "toml");
        put("md markdown mdown mkd", "markdown");
        put("sh bash zsh fish ksh command", "shell");
        put("env", "env");
        put("swift", "swift");
        put("c", "c");
        put("cc cpp cxx c++ hpp hh hxx h++ ipp tpp inl cu cuh ino metal", "cpp");
        put("mm", "objcpp");
        put("java", "java");
        put("kt kts", "kotlin");
        put("scala sc sbt", "scala");
        put("groovy gvy gradle", "groovy");
        put("dart", "dart");
        put("cs csx", "csharp");
        put("fsi fsx fsscript ml mli", "fsharp");
        put("vb vbs vba bas", "vb");
        put("sln", "sln");
        put("go", "go");
        put("rs", "rust");
        put("zig", "zig");
        put("js mjs cjs", "js");
        put("ts mts cts", "typescript");
        put("jsx", "jsx");
        put("tsx", "tsx");
        put("qml", "qml");
        put("glsl frag vert geom comp tesc tese vsh fsh hlsl fx cg", "glsl");
        put("proto", "proto");
        put("py pyw pyi", "python");
        put("rb rake gemspec ru", "ruby");
        put("pm t", "perl");
        put("lua", "lua");
        put("r", "r");
        put("jl", "julia");
        put("nim nims nimble", "nim");
        put("hs lhs", "haskell");
        put("erl hrl", "erlang");
        put("ex exs", "elixir");
        put("clj cljs cljc edn lisp lsp el scm ss rkt sld", "lisp");
        put("v vh sv svh", "verilog");
        put("vhd vhdl", "vhdl");
        put("tcl tk", "tcl");
        put("awk", "awk");
        put("sql", "sql");
        put("ps1 psm1 psd1", "powershell");
        put("bat cmd", "batch");
        put("mk mak make pro pri", "make");
        put("cmake", "cmake");
        put("dockerfile containerfile", "dockerfile");
        put("asm s nasm a51 z80 a65", "asm");
        put("cbl cob cpy cobol", "cobol");
        put("f for f77 fpp ftn", "fortran-fixed");
        put("f90 f95 f03 f08", "fortran");
        put("pas pp dpr dpk lpr", "pascal");
        put("adb ads ada", "ada");
        put("st", "smalltalk");
        put("css", "css");
        put("scss sass less", "scss");
        put("ini cfg conf properties gitconfig editorconfig", "ini");
        return h;
    }();
    if (name == QLatin1String(".env") || name.startsWith(QLatin1String(".env.")))
        return QStringLiteral("env");
    static const QSet<QString> shellNames = words(".bashrc .bash_profile .zshrc .zprofile .zshenv .profile .bash_logout");
    if (shellNames.contains(name))
        return QStringLiteral("shell");
    static const QHash<QString, QString> byName = {
        {QStringLiteral("makefile"), QStringLiteral("make")},
        {QStringLiteral("gnumakefile"), QStringLiteral("make")},
        {QStringLiteral("bsdmakefile"), QStringLiteral("make")},
        {QStringLiteral("dockerfile"), QStringLiteral("dockerfile")},
        {QStringLiteral("containerfile"), QStringLiteral("dockerfile")},
        {QStringLiteral("cmakelists.txt"), QStringLiteral("cmake")},
        {QStringLiteral("gemfile"), QStringLiteral("ruby")},
        {QStringLiteral("rakefile"), QStringLiteral("ruby")},
        {QStringLiteral("podfile"), QStringLiteral("ruby")},
        {QStringLiteral("fastfile"), QStringLiteral("ruby")},
        {QStringLiteral("brewfile"), QStringLiteral("ruby")},
        {QStringLiteral("vagrantfile"), QStringLiteral("ruby")},
        {QStringLiteral("jenkinsfile"), QStringLiteral("groovy")},
    };
    if (const auto named = byName.constFind(name); named != byName.constEnd())
        return named.value();
    if (name.startsWith(QLatin1String("makefile.")))
        return QStringLiteral("make");
    if (name.startsWith(QLatin1String("dockerfile.")))
        return QStringLiteral("dockerfile");
    const QByteArray text = QByteArray::fromRawData(static_cast<const char *>(head.bytes), qsizetype(head.length));
    const auto has = [&text](const char *s) { return text.contains(s); };
    const auto lineStarts = [&text](const char *s) {
        return text.startsWith(s) || text.contains(QByteArray("\n") + s);
    };
    if (ext == QLatin1String("h")) {
        if (has("@interface") || has("@protocol") || has("@end") || has("#import") || has("NS_ASSUME_NONNULL"))
            return QStringLiteral("objc");
        if (has("class ") || has("namespace ") || has("template") || has("std::") || has("public:"))
            return QStringLiteral("cpp");
        return QStringLiteral("c");
    }
    if (ext == QLatin1String("m")) {
        // Objective-C, unless it reads as MATLAB: no #import, @ words or
        // #include, and a line that opens with function, classdef or %.
        if (has("#import") || has("#include") || has("@interface") || has("@implementation") || has("@end"))
            return QStringLiteral("objc");
        if (lineStarts("function") || lineStarts("classdef") || lineStarts("%"))
            return QStringLiteral("matlab");
        return QStringLiteral("objc");
    }
    if (ext == QLatin1String("pl")) {
        // Perl, unless it reads as Prolog: a :- rule, and nothing of Perl.
        const bool perl = text.startsWith("#!") || has("use strict") || has("use warnings") || has("my $")
            || has("my @") || has("my %") || lineStarts("sub ") || lineStarts("package ");
        return !perl && (lineStarts(":-") || has(":-\n") || has(") :-")) ? QStringLiteral("prolog") : QStringLiteral("perl");
    }
    if (ext == QLatin1String("fs"))
        return has("#version") || has("gl_") || has("void main") ? QStringLiteral("glsl") : QStringLiteral("fsharp");
    if (ext == QLatin1String("inc"))
        return has("<?php") ? QStringLiteral("html") : QStringLiteral("asm");
    if (ext == QLatin1String("cl")) {
        const QByteArray start = text.trimmed();
        return start.startsWith('(') || start.startsWith(';') ? QStringLiteral("lisp") : QStringLiteral("c");
    }
    const auto it = byExt.constFind(ext);
    if (it != byExt.constEnd())
        return it.value();
    // The first line: a #! names the interpreter; { or [ or <? say what follows.
    const QByteArray first = text.left(200).split('\n').value(0).trimmed();
    if (first.startsWith("#!")) {
        static const std::vector<std::pair<const char *, const char *>> interpreters = {
            {"python", "python"}, {"node", "js"}, {"deno", "js"}, {"bun", "js"}, {"ruby", "ruby"},
            {"perl", "perl"}, {"php", "html"}, {"lua", "lua"}, {"tclsh", "tcl"}, {"wish", "tcl"},
            {"awk", "awk"}, {"Rscript", "r"}, {"julia", "julia"}, {"elixir", "elixir"}, {"escript", "erlang"},
            {"pwsh", "powershell"}, {"swift", "swift"}, {"groovy", "groovy"},
        };
        for (const auto &[needle, language] : interpreters) {
            if (first.contains(needle))
                return QString::fromLatin1(language);
        }
        return QStringLiteral("shell");
    }
    if (first.startsWith("<?php"))
        return QStringLiteral("html");
    const QByteArray lower = first.toLower();
    if (lower.startsWith("<!doctype html") || lower.startsWith("<html"))
        return QStringLiteral("html");
    if (first.startsWith("<?xml") || first.startsWith("<!DOCTYPE"))
        return QStringLiteral("xml");
    if (first.startsWith('{') || first.startsWith('['))
        return QStringLiteral("json");
    return QStringLiteral("plain");
}
} // namespace

// The text of `data`, and how it was written: a byte order mark first, else
// UTF-8, else UTF-16 told by its zero bytes, else Windows Latin 1, else ISO
// Latin 1. nil when it is not text: zero bytes not in UTF-16's pattern, or
// more than a few control characters.
static NSString *decodeText(NSData *data, NSStringEncoding *encoding, bool *bom)
{
    const auto *b = static_cast<const unsigned char *>(data.bytes);
    const NSUInteger n = data.length;
    *bom = false;
    const auto decode = [&](NSUInteger skip, NSStringEncoding enc) -> NSString * {
        *encoding = enc;
        return [[[NSString alloc] initWithBytes:b + skip length:n - skip encoding:enc] autorelease];
    };
    if (n >= 3 && b[0] == 0xEF && b[1] == 0xBB && b[2] == 0xBF) {
        *bom = true;
        return decode(3, NSUTF8StringEncoding);
    }
    if (n >= 4 && b[0] == 0xFF && b[1] == 0xFE && b[2] == 0 && b[3] == 0) {
        *bom = true;
        return decode(4, NSUTF32LittleEndianStringEncoding);
    }
    if (n >= 4 && b[0] == 0 && b[1] == 0 && b[2] == 0xFE && b[3] == 0xFF) {
        *bom = true;
        return decode(4, NSUTF32BigEndianStringEncoding);
    }
    if (n >= 2 && b[0] == 0xFF && b[1] == 0xFE) {
        *bom = true;
        return decode(2, NSUTF16LittleEndianStringEncoding);
    }
    if (n >= 2 && b[0] == 0xFE && b[1] == 0xFF) {
        *bom = true;
        return decode(2, NSUTF16BigEndianStringEncoding);
    }
    // What the first 64 KB hold.
    const NSUInteger sample = std::min<NSUInteger>(n, 65536);
    NSUInteger zeroEven = 0, zeroOdd = 0, controls = 0;
    for (NSUInteger i = 0; i < sample; ++i) {
        const unsigned char c = b[i];
        if (c == 0) {
            ++((i & 1) ? zeroOdd : zeroEven);
        } else if (c < 0x20 && c != '\t' && c != '\n' && c != '\r' && c != '\f' && c != '\v' && c != 0x1B && c != '\b') {
            ++controls;
        }
    }
    if (zeroEven + zeroOdd > 0) {
        const NSUInteger pairs = std::max<NSUInteger>(1, sample / 2);
        if (zeroOdd * 10 >= pairs * 3 && zeroEven * 20 < pairs)
            return decode(0, NSUTF16LittleEndianStringEncoding);
        if (zeroEven * 10 >= pairs * 3 && zeroOdd * 20 < pairs)
            return decode(0, NSUTF16BigEndianStringEncoding);
        return nil;
    }
    if (controls * 50 > sample)
        return nil;
    if (NSString *s = decode(0, NSUTF8StringEncoding))
        return s;
    if (NSString *s = decode(0, NSWindowsCP1252StringEncoding))
        return s;
    return decode(0, NSISOLatin1StringEncoding);
}

// What the file at `path` is, by its name and by what is in it, read at `real`,
// where it is.
static Detected detect(const QString &path, const QString &real)
{
    Detected d;
    struct stat st;
    if (::stat(QFile::encodeName(path).constData(), &st) != 0) {
        d.kind = QStringLiteral("missing");
        d.message = QObject::tr("“%1” is not there: it was moved, renamed or deleted.").arg(QFileInfo(path).fileName());
        return d;
    }
    if (S_ISDIR(st.st_mode)) {
        d.kind = QStringLiteral("binary");
        d.message = QObject::tr("“%1” is a folder.").arg(QFileInfo(path).fileName());
        return d;
    }
    // Never opened: a pipe nothing writes to would hold the app there.
    if (!S_ISREG(st.st_mode)) {
        d.kind = QStringLiteral("binary");
        d.message = QObject::tr("“%1” is a pipe, a socket or a device, with no contents to show.")
                        .arg(QFileInfo(path).fileName());
        return d;
    }
    NSURL *url = [NSURL fileURLWithPath:path.toNSString()];
    UTType *type = nil;
    [url getResourceValue:&type forKey:NSURLContentTypeKey error:nil];
    if (type)
        d.typeName = QString::fromNSString(type.localizedDescription ?: @"");
    NSFileHandle *file = openedFile(real, &st, nullptr);
    NSData *head = [file readDataUpToLength:65536 error:nil];
    [file closeFile];
    if (!head) {
        d.kind = QStringLiteral("binary");
        d.message = QObject::tr("“%1” cannot be read: CRT Plus may lack the permission.").arg(QFileInfo(path).fileName());
        return d;
    }
    const bool pdfMagic = head.length >= 5 && memcmp(head.bytes, "%PDF-", 5) == 0;
    if (pdfMagic || (type && [type conformsToType:UTTypePDF])) {
        d.kind = QStringLiteral("pdf");
        return d;
    }
    const QString ext = QFileInfo(path).suffix().toLower();
    if (ext == QLatin1String("svg") || (type && [type conformsToType:UTTypeSVG])) {
        d.kind = QStringLiteral("web");
        d.language = QStringLiteral("xml");
        d.canPreview = true;
        return d;
    }
    if (type && [type conformsToType:UTTypeHTML]) {
        d.kind = QStringLiteral("web");
        d.language = QStringLiteral("html");
        d.canPreview = true;
        return d;
    }
    // ImageIO tells a picture by its first bytes, whatever its name says.
    if (CGImageSourceRef source = CGImageSourceCreateWithData((CFDataRef)head, nullptr)) {
        CFStringRef identifier = CGImageSourceGetType(source);
        UTType *imageType = identifier ? [UTType typeWithIdentifier:(NSString *)identifier] : nil;
        const bool image = imageType && [imageType conformsToType:UTTypeImage] && ![imageType conformsToType:UTTypePDF];
        CFRelease(source);
        if (image) {
            d.kind = QStringLiteral("image");
            return d;
        }
    }
    if (st.st_size == 0 || [&] {
            NSStringEncoding enc = 0;
            bool bom = false;
            return decodeText(head, &enc, &bom) != nil;
        }()) {
        d.kind = QStringLiteral("text");
        d.language = languageOf(path, head);
        return d;
    }
    // Quick Look shows the documents, media and archives of the types macOS
    // knows; a program, or a file of a type it does not know, it can only
    // show as an icon.
    const bool unknown = !type || type.dynamic || [type isEqual:UTTypeData]
        || [type conformsToType:UTTypeExecutable] || [type conformsToType:UTTypeUnixExecutable]
        || [type conformsToType:[UTType typeWithIdentifier:@"public.object-code"]];
    if (unknown || [type conformsToType:UTTypeApplicationBundle]) {
        d.kind = QStringLiteral("binary");
        d.message = QObject::tr("“%1” is not text, and macOS has no preview of its kind (%2).")
                        .arg(QFileInfo(path).fileName(),
                             d.typeName.isEmpty() ? QObject::tr("unknown") : d.typeName);
        return d;
    }
    d.kind = QStringLiteral("quicklook");
    return d;
}

// The font `family` at `size` points, from font file `source` when given (one
// of the app's resources, ":/...", is not known to macOS: the app hands it to
// Qt alone), else by its family name; macOS's monospaced one when neither is
// found.
static NSFont *makeFont(const QString &family, const QString &source, CGFloat size)
{
    CFArrayRef descriptors = nullptr;
    if (source.startsWith(QLatin1Char(':')) || source.startsWith(QLatin1String("qrc:"))) {
        const QByteArray bytes = QResource(source.startsWith(QLatin1String("qrc:")) ? source.mid(3) : source).uncompressedData();
        if (!bytes.isEmpty()) {
            NSData *data = [NSData dataWithBytes:bytes.constData() length:NSUInteger(bytes.size())];
            descriptors = CTFontManagerCreateFontDescriptorsFromData((CFDataRef)data);
        }
    } else if (!source.isEmpty() && QFileInfo::exists(source)) {
        descriptors = CTFontManagerCreateFontDescriptorsFromURL((CFURLRef)[NSURL fileURLWithPath:source.toNSString()]);
    }
    NSFont *font = nil;
    if (descriptors) {
        CTFontDescriptorRef chosen = nullptr;
        for (CFIndex i = 0; i < CFArrayGetCount(descriptors); ++i) {
            auto desc = static_cast<CTFontDescriptorRef>(CFArrayGetValueAtIndex(descriptors, i));
            CFStringRef name = static_cast<CFStringRef>(CTFontDescriptorCopyAttribute(desc, kCTFontFamilyNameAttribute));
            const bool match = name && QString::fromCFString(name) == family;
            if (name)
                CFRelease(name);
            if (!chosen || match)
                chosen = desc;
            if (match)
                break;
        }
        if (chosen)
            font = [(NSFont *)CTFontCreateWithFontDescriptor(chosen, size, nullptr) autorelease];
        CFRelease(descriptors);
    }
    if (!font && !family.isEmpty())
        font = [[NSFontManager sharedFontManager] fontWithFamily:family.toNSString() traits:0 weight:5 size:size];
    return font ?: [NSFont monospacedSystemFontOfSize:size weight:NSFontWeightRegular];
}

// ---- native views ----------------------------------------------------------------------

@class CRTFilePaneHost;

// The editor's line numbers: one at the first line fragment of each line.
@interface CRTFileLineRuler : NSRulerView
{
@public
    LineIndex *lines;   // the host's
    NSFont *textFont;   // retained
    NSFont *numberFont; // retained
    NSColor *numberColor; // retained
    NSColor *backColor;   // retained
}
- (void)fitThickness;
@end

@implementation CRTFileLineRuler
- (instancetype)initWithScrollView:(NSScrollView *)scroll
{
    self = [super initWithScrollView:scroll orientation:NSVerticalRuler];
    if (self) {
        self.reservedThicknessForMarkers = 0;
        self.reservedThicknessForAccessoryView = 0;
        self.clipsToBounds = YES;   // see drawHashMarksAndLabelsInRect:
        numberFont = [[NSFont monospacedDigitSystemFontOfSize:10 weight:NSFontWeightRegular] retain];
        numberColor = [[NSColor secondaryLabelColor] retain];
        backColor = [[NSColor textBackgroundColor] retain];
    }
    return self;
}

- (void)dealloc
{
    [textFont release];
    [numberFont release];
    [numberColor release];
    [backColor release];
    [super dealloc];
}

- (BOOL)isFlipped
{
    return YES;
}

- (BOOL)isOpaque
{
    return YES;
}

- (void)fitThickness
{
    const NSUInteger count = lines ? lines->count() : 1;
    int digits = 1;
    for (NSUInteger n = count; n >= 10; n /= 10)
        ++digits;
    digits = std::max(digits, 3);
    const CGFloat digit = [@"8" sizeWithAttributes:@{NSFontAttributeName: numberFont}].width;
    const CGFloat thickness = std::ceil(digit * digits + 16);
    if (std::abs(self.ruleThickness - thickness) > 0.5)
        self.ruleThickness = thickness;
}

- (void)drawHashMarksAndLabelsInRect:(NSRect)rect
{
    // Its own width only. A view does not clip to its bounds when the app is
    // built with the macOS 14 SDK or later, and the rect asked for can be the
    // whole scroll view's: filled, it covered the text beside it.
    [backColor set];
    NSRectFill(NSIntersectionRect(rect, self.bounds));
    auto *textView = static_cast<NSTextView *>(self.clientView);
    NSLayoutManager *layout = textView.layoutManager;
    NSTextContainer *container = textView.textContainer;
    if (!layout || !container || !lines)
        return;
    const NSPoint origin = textView.textContainerOrigin;
    const NSRect visible = NSOffsetRect(textView.visibleRect, -origin.x, -origin.y);
    const NSRange glyphs = [layout glyphRangeForBoundingRect:visible inTextContainer:container];
    NSMutableParagraphStyle *right = [[[NSMutableParagraphStyle alloc] init] autorelease];
    right.alignment = NSTextAlignmentRight;
    NSDictionary *attributes = @{NSFontAttributeName: numberFont, NSForegroundColorAttributeName: numberColor,
                                 NSParagraphStyleAttributeName: right};
    // Level with the text's first baseline in each line fragment.
    const CGFloat drop = textFont ? std::max<CGFloat>(0, textFont.ascender - numberFont.ascender) : 0;
    const CGFloat width = NSWidth(self.bounds) - 8;
    NSString *text = textView.string;
    const auto draw = [&](NSUInteger number, NSRect fragment) {
        const NSRect inRuler = [self convertRect:NSOffsetRect(fragment, origin.x, origin.y) fromView:textView];
        NSString *label = [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(number)];
        [label drawInRect:NSMakeRect(0, NSMinY(inRuler) + drop, width, NSHeight(inRuler)) withAttributes:attributes];
    };
    NSUInteger glyph = glyphs.location;
    while (glyph < NSMaxRange(glyphs)) {
        NSRange fragmentGlyphs;
        const NSRect fragment = [layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:&fragmentGlyphs];
        if (fragmentGlyphs.length == 0)
            break;
        const NSUInteger ch = [layout characterIndexForGlyphAtIndex:fragmentGlyphs.location];
        // A wrapped line's next fragments have no number.
        if (ch == 0 || [text characterAtIndex:ch - 1] == '\n')
            draw(lines->lineOf(ch) + 1, fragment);
        glyph = NSMaxRange(fragmentGlyphs);
    }
    // The empty line after a final line break.
    const NSRect extra = layout.extraLineFragmentRect;
    if (!NSIsEmptyRect(extra) && NSIntersectsRect(extra, visible))
        draw(lines->count(), extra);
}
@end

// The editor. A Command key that is not the editor's (CRTFilePaneHost's monitor
// has those) goes on to Qt's view, as it would without the editor, so the
// app's shortcuts that are not in its menus still work; a file dropped on it
// is opened in the pane, any other drop is the editor's.
@interface CRTFileTextView : NSTextView
{
@public
    CRTFilePaneHost *host;   // assign
    NSMutableIndexSet *forwardedKeys;   // retained
}
@end

// The editor's undo. AppKit names a paste, a cut and a drop also when they were
// refused (textView:shouldChangeTextInRanges:replacementStrings:), and a name
// with no edit to it makes a step of its own, that undoes nothing, marks the
// text changed and ends what there was to redo.
@interface CRTFileUndoManager : NSUndoManager
@end

@implementation CRTFileUndoManager
- (void)setActionName:(NSString *)name
{
    if (self.groupingLevel)
        [super setActionName:name];
}
@end

// The editor's layout manager. The syntax colors of what is in view are set
// as one change of it (highlightVisible): macOS looks up what is in view at
// each change (measured: 21 s for the colors of long lines of Hindi).
@interface CRTFileLayoutManager : NSLayoutManager
{
@public
    BOOL coloring;
}
@end

// The pictures' clip view: a picture smaller than the pane is centred in it.
@interface CRTFileCentringClipView : NSClipView
@end

@implementation CRTFileCentringClipView
- (NSRect)constrainBoundsRect:(NSRect)proposed
{
    NSRect r = [super constrainBoundsRect:proposed];
    NSView *doc = self.documentView;
    if (!doc)
        return r;
    const NSRect f = doc.frame;
    if (NSWidth(r) > NSWidth(f))
        r.origin.x = NSMinX(f) - (NSWidth(r) - NSWidth(f)) / 2;
    if (NSHeight(r) > NSHeight(f))
        r.origin.y = NSMinY(f) - (NSHeight(r) - NSHeight(f)) / 2;
    return r;
}
@end

// An SVG or HTML file's page: a file dropped on it is opened in the pane, not
// loaded as the page.
@interface CRTFileWebView : WKWebView
{
@public
    CRTFilePaneHost *host;   // assign
}
@end

// A PDF's view and a picture's: a file dropped on either is opened in the
// pane. PDFKit's and NSImageView's own are registered for a drag of files
// (NSFilenamesPboardType) and refuse it, and AppKit offers a drag to the
// deepest view registered for one of its types, not to the one under that:
// a file from Finder dropped on a PDF or a picture did nothing.
@interface CRTFilePdfView : PDFView
{
@public
    CRTFilePaneHost *host;   // assign
}
@end

@interface CRTFileImageView : NSImageView
{
@public
    CRTFilePaneHost *host;   // assign
}
@end

// Over a Quick Look preview, in front of what it shows: a drag of files to
// the pane. Quick Look's views are its own, and some are registered for a
// drag of files and refuse it (a Word document's or a web archive's,
// QLWeb2View); AppKit offers a drag to this one, registered for files only,
// in front of them, while a click, the pointer or any other drag goes
// through it (hitTest:).
@interface CRTFileDropCatcher : NSView
{
@public
    CRTFilePaneHost *host;   // assign
}
@end

// The outline round the pane while files it would open are dragged over it,
// as a terminal pane's (PreprocessedTerminal's fileDropArea): over all of
// the pane, the pointer and drags going through it to the views under it.
@interface CRTFileDropOutline : NSView
@end

// The file explorer's edge, over the line between it and the file, dragged
// to size it (FilePaneView::explorerWidth).
@interface CRTFileExplorerGrip : NSView
{
@public
    CRTFilePaneHost *host;   // assign
    CGFloat startX;          // where the drag began, in the window
    CGFloat startWidth;      // the explorer's width then
}
@end

// The status bar's items, left to right after the path. One with a menu
// (FilePaneView::statusChoices) shows it when clicked.
enum StatusItem {
    StatusReadOnly,
    StatusCounts,
    StatusCaret,
    StatusIndent,
    StatusEncoding,
    StatusEnding,
    StatusTheme,  // the text's colors (FilePaneView::themeChoice)
    StatusLanguage,
    StatusSize,   // a PDF's, a picture's or a page's, for the text's items
    StatusView,   // what that view shows (FilePaneView::setInfo)
    StatusItemCount
};

// A status bar item: its text in the pane's font and color, no bezel.
@interface CRTFileStatusItem : NSButton
{
@public
    NSInteger which;    // a StatusItem
    BOOL hasMenu;
    NSString *full;     // retained; what it says given the room
    NSString *brief;    // retained; or this, shorter, when there is not; nil for none
}
@end

// The file's path in the status bar, cut in its middle: double-clicked,
// shown in Finder. A button as the items are, its text drawn as theirs is,
// on the same baseline.
@interface CRTFileStatusPath : NSButton
{
@public
    CRTFilePaneHost *host;   // assign
    NSString *text;          // retained
}
@end

/// The pane's native view, over the item's place in the window: a bar for
/// notices (the file changed on disk, a save that failed), a search bar for
/// PDFs and pages, the content, of which one shows: the editor, a PDF, a
/// picture, a page, Quick Look, or a message; and a status bar under it.
@interface CRTFilePaneHost : NSView <NSTextViewDelegate, NSTextStorageDelegate, WKNavigationDelegate, PDFViewDelegate,
                                     NSSearchFieldDelegate, CRTFileExplorerOwner, CRTOptionGripView>
{
@public
    FilePaneView *owner;   // assign; cleared before the item releases the view
    BOOL offWindow;
    // Option-dragging the pane's edge from over the view, whichever content
    // shows, the explorer too: as from a page (optiongrip.h).
    CRTOptionGrip *grip;   // retained
    id monitor;            // retained
    LineIndex *lines;

    NSView *noticeBar;
    NSTextField *noticeLabel;
    NSButton *noticeButtons[2];
    NSButton *noticeClose;
    QColor noticeTint;

    NSView *searchBar;
    NSSearchField *searchField;
    NSTextField *searchStatus;
    NSButton *searchDone;

    NSView *shown;         // one of the content views below, or nil

    NSScrollView *textScroll;
    CRTFileTextView *textView;
    NSTextStorage *storage;
    CRTFileLineRuler *ruler;
    NSUndoManager *undo;
    BOOL reloading;        // the text is being made the file's, a change at a time (reloadText)

    NSView *pdfBox;
    CRTFilePdfView *pdfView;
    PDFThumbnailView *thumbnails;
    BOOL sidebarShown;

    NSScrollView *imageScroll;
    CRTFileImageView *imageView;
    NSSize imagePixels;
    NSInteger imageFrames;
    BOOL imageFit;

    CRTFileWebView *webView;
    NSURL *waitingPage;                // retained: held back until its rules are there (loadWaitingPage)

    QLPreviewView *quickLook;
    NSView *quickLookBox;              // shown for Quick Look: the preview, the catcher over it
    CRTFileDropCatcher *dropCatcher;

    NSView *messageBox;
    NSTextField *messageLabel;
    NSButton *messageButton;

    NSView *statusBar;
    NSView *statusRule;    // the line over it
    CRTFileStatusPath *statusPath;
    CRTFileStatusItem *statusItems[StatusItemCount];
    CGFloat statusBarHeight;
    NSFont *statusFont;    // retained
    NSColor *statusColor;  // retained

    CRTFileDropOutline *dropOutline;  // retained; made at the first drag of files
    BOOL dropOutlineShown;            // shown, or fading in
    NSUInteger dropOutlineFades;      // counts them: one turned round does not hide it
    QColor dropTint;                  // the outline's: the text's color
    NSInteger dragSequence;           // the drag read last (readDrag:), 0 for none
    BOOL dragCarriesFiles;            // it has files or folders on it
    NSArray<NSString *> *dragFiles;   // retained: its files' paths, folders left out

    CRTFileExplorer *explorer;        // retained; made when first shown
    NSView *explorerClip;             // retained, with it: what it slides in, cut at its right
    CRTFileExplorerGrip *explorerGrip;   // retained, with it
    BOOL explorerShown;               // shown, or on its way in
    CGFloat explorerReveal;           // how far in it is, 0 to 1 (showExplorer:animated:)
    CADisplayLink *explorerSlide;     // retained, while it slides; it retains the view
    CGFloat explorerSlideFrom;
    CFTimeInterval explorerSlideStart, explorerSlideTime;
    CGFloat explorerWidth;            // as dragged; narrower where the pane is (layoutViews)

    CRTEase *imageZoom;               // retained, while a picture's zoom eases
    CGFloat imageZoomTarget;          // where it goes

    BOOL noticeShown;                 // shown, or on its way in
    CGFloat noticeReveal;             // how much of it is in: 0 to 1
    CRTEase *noticeSlide;             // retained, while it slides

    CRTEase *flash;                   // retained, while lines flash (flashRanges:)
    NSColor *flashColor;             // retained: theirs now, told from others by identity
    CGFloat flashAlpha;               // its alpha at the start

    CRTEase *follow;                  // retained, while the text scrolls to a change (followChanges)
    CFTimeInterval personActed;       // when the person last did something in the pane, 0 for never
    BOOL pressedHere;                 // the last mouse button pressed was over the pane
}
- (instancetype)initWithOwner:(FilePaneView *)owner;
- (void)tearDown;
- (void)gripCursorSoon;
- (void)layoutViews;
- (NSView *)keyboardView;
- (NSImage *)picture;
- (NSArray<NSValue *> *)flashRuns;
- (void)setFlashAlpha:(CGFloat)alpha;
- (void)showContent:(NSView *)view;
- (void)makeText;
- (BOOL)linesFit:(NSArray<NSString *> *)strings in:(NSArray<NSValue *> *)ranges;
- (BOOL)showPdf:(NSURL *)url why:(QString *)why;
- (BOOL)showImage:(NSURL *)url why:(QString *)why;
- (void)showWeb:(NSURL *)url;
- (void)showQuickLook:(NSURL *)url;
- (void)showMessage:(NSString *)text button:(NSString *)button;
- (void)showNotice:(NSString *)text first:(NSString *)first second:(NSString *)second animated:(BOOL)animated;
- (void)hideNoticeAnimated:(BOOL)animated;
- (void)revealNotice:(BOOL)on animated:(BOOL)animated;
- (void)flashRanges:(NSArray<NSValue *> *)ranges color:(NSColor *)color;
- (void)fadeFlash;
- (void)endFlash;
- (void)stopFollowing;
- (void)personActs;
- (BOOL)personIsBusy;
- (void)showSearch;
- (void)hideSearch;
- (void)searchBackwards:(BOOL)backwards;
- (void)fitImage;
- (void)fitImageAnimated:(BOOL)animated;
- (BOOL)imageOpensFitted;
- (void)setImageMagnification:(CGFloat)magnification;
- (void)setImageMagnification:(CGFloat)magnification animated:(BOOL)animated;
- (CGFloat)imageMagnificationAhead;
- (BOOL)carriesFiles:(id<NSDraggingInfo>)info;
- (NSDragOperation)fileDragOver:(id<NSDraggingInfo>)info;
- (void)fileDragGone;
- (BOOL)takeFileDrag:(id<NSDraggingInfo>)info;
- (void)textFinderAction:(NSTextFinderAction)action;
- (void)setStatusPath:(NSString *)path tip:(NSString *)tip label:(NSString *)label;
- (void)setStatus:(StatusItem)which text:(NSString *)text brief:(NSString *)brief label:(NSString *)label
             menu:(BOOL)menu;
- (void)layoutStatus;
- (BOOL)explorerHasKeyboard;
- (void)resizeExplorerTo:(CGFloat)width done:(BOOL)done;
- (void)showExplorer:(BOOL)on animated:(BOOL)animated;
- (void)stopExplorerSlide;
@end

// The drag methods of a view of the pane's that takes drags of its own (the
// editor, a page, a PDF, a picture): a drag with files or folders on it is
// the pane's (CRTFilePaneHost's fileDragOver: and takeFileDrag:), its files
// opened in it and folders alone refused, outlined only while it has files;
// any other, as text dragged in the editor or a link onto a page, the
// view's own. `Super` is its AppKit class, asked for the methods it may not
// have.
#define CRT_FILE_DROPS_GO_TO_PANE(Super)                                                          \
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info                                      \
{                                                                                                 \
    if ([host carriesFiles:info])                                                                 \
        return [host fileDragOver:info];                                                          \
    return [Super instancesRespondToSelector:_cmd] ? [super draggingEntered:info] : NSDragOperationNone; \
}                                                                                                 \
- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info                                      \
{                                                                                                 \
    if ([host carriesFiles:info])                                                                 \
        return [host fileDragOver:info];                                                          \
    return [Super instancesRespondToSelector:_cmd] ? [super draggingUpdated:info] : NSDragOperationNone; \
}                                                                                                 \
- (void)draggingExited:(id<NSDraggingInfo>)info                                                  \
{                                                                                                 \
    if ([host carriesFiles:info])                                                                 \
        [host fileDragGone];                                                                      \
    else if ([Super instancesRespondToSelector:_cmd])                                             \
        [super draggingExited:info];                                                              \
}                                                                                                 \
- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info                                         \
{                                                                                                 \
    if ([host carriesFiles:info])                                                                 \
        return YES;                                                                               \
    return [Super instancesRespondToSelector:_cmd] ? [super prepareForDragOperation:info] : YES;  \
}                                                                                                 \
- (BOOL)performDragOperation:(id<NSDraggingInfo>)info                                            \
{                                                                                                 \
    if ([host carriesFiles:info])                                                                 \
        return [host takeFileDrag:info];                                                          \
    return [Super instancesRespondToSelector:_cmd] && [super performDragOperation:info];           \
}                                                                                                 \
- (void)concludeDragOperation:(id<NSDraggingInfo>)info                                           \
{                                                                                                 \
    if (![host carriesFiles:info] && [Super instancesRespondToSelector:_cmd])                     \
        [super concludeDragOperation:info];                                                       \
}                                                                                                 \
- (void)draggingEnded:(id<NSDraggingInfo>)info                                                   \
{                                                                                                 \
    [host fileDragGone];                                                                          \
    if ([Super instancesRespondToSelector:_cmd])                                                  \
        [super draggingEnded:info];                                                               \
}

@implementation CRTFileTextView
- (void)dealloc
{
    [forwardedKeys release];
    [super dealloc];
}

- (void)keyDown:(NSEvent *)event
{
    NSView *qtView = host.superview;
    if ((event.modifierFlags & NSEventModifierFlagCommand) && qtView) {
        if (!forwardedKeys)
            forwardedKeys = [[NSMutableIndexSet alloc] init];
        [forwardedKeys addIndex:event.keyCode];
        [qtView keyDown:event];
        return;
    }
    [super keyDown:event];
}

// Spaces to the next tab stop when the file is indented with spaces
// (the status bar's indentation).
- (void)insertTab:(id)sender
{
    FilePaneView *owner = host ? host->owner : nullptr;
    if (!owner || !owner->indentsWithSpaces() || !self.editable) {
        [super insertTab:sender];
        return;
    }
    NSString *text = self.string;
    const NSUInteger at = self.selectedRange.location;
    const NSUInteger lineStart = [text lineRangeForRange:NSMakeRange(at, 0)].location;
    const int width = std::max(1, owner->indentWidth());
    const NSUInteger column = displayColumn(text, lineStart, at, width);
    [self insertText:[@"" stringByPaddingToLength:NSUInteger(width) - column % NSUInteger(width) withString:@" "
                                  startingAtIndex:0]
        replacementRange:self.selectedRange];
}

// What is copied, or dragged elsewhere, without the cuts made to show it
// (longLineCuts).
- (BOOL)writeSelectionToPasteboard:(NSPasteboard *)pasteboard type:(NSPasteboardType)type
{
    const BOOL written = [super writeSelectionToPasteboard:pasteboard type:type];
    FilePaneView *owner = host ? host->owner : nullptr;
    NSString *copied = written && owner && owner->shownInParts() ? [pasteboard stringForType:type] : nil;
    return copied ? [pasteboard setString:[copied stringByReplacingOccurrencesOfString:PartSeparator withString:@""]
                                  forType:type]
                  : written;
}

- (void)keyUp:(NSEvent *)event
{
    NSView *qtView = host.superview;
    if ([forwardedKeys containsIndex:event.keyCode] && qtView) {
        [forwardedKeys removeIndex:event.keyCode];
        [qtView keyUp:event];
        return;
    }
    [super keyUp:event];
}

CRT_FILE_DROPS_GO_TO_PANE(NSTextView)
@end

@implementation CRTFileLayoutManager
- (void)invalidateDisplayForCharacterRange:(NSRange)range
{
    if (!coloring)
        [super invalidateDisplayForCharacterRange:range];
}
@end

@implementation CRTFileStatusItem
- (void)dealloc
{
    [full release];
    [brief release];
    [super dealloc];
}
@end

@implementation CRTFileStatusPath
- (void)dealloc
{
    [text release];
    [super dealloc];
}

// No action of its own: a click does nothing, a double-click shows the file.
- (void)mouseDown:(NSEvent *)event
{
    if (event.clickCount == 2 && host && host->owner)
        host->owner->revealInFinder();
}

// VoiceOver's way to the double-click.
- (NSArray<NSAccessibilityCustomAction *> *)accessibilityCustomActions
{
    if (!host || !host->owner || host->owner->path().isEmpty())
        return @[];
    CRTFilePaneHost *theHost = host;
    return @[[[[NSAccessibilityCustomAction alloc] initWithName:@"Show in Finder" handler:^BOOL {
        if (!theHost->owner)
            return NO;
        theHost->owner->revealInFinder();
        return YES;
    }] autorelease]];
}
@end

@implementation CRTFileWebView
CRT_FILE_DROPS_GO_TO_PANE(WKWebView)
@end

@implementation CRTFilePdfView
CRT_FILE_DROPS_GO_TO_PANE(PDFView)
@end

@implementation CRTFileImageView
CRT_FILE_DROPS_GO_TO_PANE(NSImageView)
@end

@implementation CRTFileDropCatcher
CRT_FILE_DROPS_GO_TO_PANE(NSView)

- (NSView *)hitTest:(NSPoint)point
{
    return nil;
}
@end

@implementation CRTFileDropOutline
- (NSView *)hitTest:(NSPoint)point
{
    return nil;
}
@end

static NSCursor *columnCursor()
{
    if (@available(macOS 15, *))
        return [NSCursor columnResizeCursor];
    return [NSCursor resizeLeftRightCursor];
}

@implementation CRTFileExplorerGrip
- (instancetype)initWithFrame:(NSRect)frame
{
    self = [super initWithFrame:frame];
    if (self) {
        self.accessibilityElement = YES;
        self.accessibilityRole = NSAccessibilitySplitterRole;
        self.accessibilityLabel = QCoreApplication::translate("FilePaneView", "File Explorer Width").toNSString();
    }
    return self;
}

// Its presses are its own, wherever the window is moved from.
- (BOOL)mouseDownCanMoveWindow
{
    return NO;
}

- (BOOL)acceptsFirstMouse:(NSEvent *)event
{
    return YES;
}

- (void)updateTrackingAreas
{
    for (NSTrackingArea *area in self.trackingAreas)
        [self removeTrackingArea:area];
    [self addTrackingArea:[[[NSTrackingArea alloc]
                              initWithRect:NSZeroRect
                                   options:NSTrackingCursorUpdate | NSTrackingActiveInActiveApp | NSTrackingInVisibleRect
                                     owner:self
                                  userInfo:nil] autorelease]];
    [super updateTrackingAreas];
}

- (void)cursorUpdate:(NSEvent *)event
{
    [columnCursor() set];
}

- (void)resetCursorRects
{
    [self addCursorRect:self.bounds cursor:columnCursor()];
}

- (void)mouseDown:(NSEvent *)event
{
    startX = event.locationInWindow.x;
    startWidth = host ? NSWidth(host->explorer.frame) - 1 : 0;
}

- (void)mouseDragged:(NSEvent *)event
{
    [columnCursor() set];
    [host resizeExplorerTo:startWidth + event.locationInWindow.x - startX done:NO];
}

- (void)mouseUp:(NSEvent *)event
{
    [host resizeExplorerTo:startWidth + event.locationInWindow.x - startX done:YES];
}
@end

static NSButton *smallButton(NSString *title, id target, SEL action, NSInteger tag)
{
    NSButton *button = [NSButton buttonWithTitle:title target:target action:action];
    button.controlSize = NSControlSizeSmall;
    button.font = [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
    button.bezelStyle = NSBezelStylePush;
    button.tag = tag;
    [button sizeToFit];
    return [button retain];
}

static NSTextField *label(NSString *text)
{
    NSTextField *field = [NSTextField labelWithString:text];
    field.lineBreakMode = NSLineBreakByTruncatingTail;
    return [field retain];
}

static const CGFloat NoticeHeight = 30;
static const CGFloat SearchHeight = 32;
// The file explorer's width: what it can be dragged to, and what the file
// keeps beside it; in a pane narrower than both it is not shown.
static const CGFloat ExplorerMinWidth = 120;
static const CGFloat ExplorerMaxWidth = 800;
static const CGFloat ExplorerContentMinWidth = 120;
// Its slide in or out, all the way (showExplorer:animated:).
static const CFTimeInterval ExplorerSlideTime = 0.22;


@implementation CRTFilePaneHost
- (instancetype)initWithOwner:(FilePaneView *)theOwner
{
    self = [super initWithFrame:NSMakeRect(0, 0, 100, 100)];
    if (!self)
        return nil;
    owner = theOwner;
    lines = new LineIndex;
    grip = [[CRTOptionGrip alloc] initWithView:self];
    sidebarShown = YES;
    explorerWidth = 220;
    self.wantsLayer = YES;
    [self registerForDraggedTypes:@[NSPasteboardTypeFileURL]];

    noticeBar = [[NSView alloc] initWithFrame:NSZeroRect];
    noticeBar.wantsLayer = YES;
    noticeBar.hidden = YES;
    // Only its part that is in while it slides (revealNotice:animated:).
    noticeBar.clipsToBounds = YES;
    noticeBar.layer.masksToBounds = YES;
    noticeLabel = label(@"");
    [noticeBar addSubview:noticeLabel];
    for (NSInteger i = 0; i < 2; ++i) {
        noticeButtons[i] = smallButton(@"", self, @selector(noticeButton:), i + 1);
        [noticeBar addSubview:noticeButtons[i]];
    }
    noticeClose = [[NSButton alloc] initWithFrame:NSMakeRect(0, 0, 20, 20)];
    noticeClose.bordered = NO;
    noticeClose.image = [NSImage imageWithSystemSymbolName:@"xmark" accessibilityDescription:@"Close"];
    noticeClose.target = self;
    noticeClose.action = @selector(noticeButton:);
    noticeClose.tag = 0;
    [noticeBar addSubview:noticeClose];
    [self addSubview:noticeBar];

    searchBar = [[NSView alloc] initWithFrame:NSZeroRect];
    searchBar.hidden = YES;
    searchField = [[NSSearchField alloc] initWithFrame:NSMakeRect(0, 0, 240, 22)];
    searchField.controlSize = NSControlSizeSmall;
    searchField.font = [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
    searchField.delegate = self;
    searchField.target = self;
    searchField.action = @selector(searchFieldEntered:);
    searchField.sendsWholeSearchString = YES;
    [searchBar addSubview:searchField];
    searchStatus = label(@"");
    searchStatus.font = [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
    searchStatus.textColor = [NSColor secondaryLabelColor];
    [searchBar addSubview:searchStatus];
    searchDone = smallButton(@"Done", self, @selector(hideSearch), 0);
    [searchBar addSubview:searchDone];
    [self addSubview:searchBar];

    statusBar = [[NSView alloc] initWithFrame:NSZeroRect];
    statusBar.wantsLayer = YES;
    statusBar.hidden = YES;
    statusBar.accessibilityElement = YES;
    statusBar.accessibilityRole = NSAccessibilityGroupRole;
    statusBar.accessibilityLabel = @"Status bar";
    statusRule = [[NSView alloc] initWithFrame:NSZeroRect];
    statusRule.wantsLayer = YES;
    [statusBar addSubview:statusRule];
    statusPath = [[CRTFileStatusPath alloc] initWithFrame:NSZeroRect];
    statusPath->host = self;
    statusPath.bordered = NO;
    statusPath.imagePosition = NSNoImage;
    statusPath.refusesFirstResponder = YES;
    ((NSButtonCell *)statusPath.cell).highlightsBy = NSNoCellMask;
    statusPath.accessibilityRole = NSAccessibilityStaticTextRole;
    statusPath.accessibilityHelp = @"Double-click to show the file in Finder";
    [statusBar addSubview:statusPath];
    for (NSInteger i = 0; i < StatusItemCount; ++i) {
        CRTFileStatusItem *item = [[CRTFileStatusItem alloc] initWithFrame:NSZeroRect];
        item->which = i;
        item.bordered = NO;
        item.imagePosition = NSNoImage;
        item.cell.lineBreakMode = NSLineBreakByClipping;
        ((NSButtonCell *)item.cell).highlightsBy = NSNoCellMask;
        item.alignment = NSTextAlignmentCenter;
        item.refusesFirstResponder = YES;   // a click leaves the caret where it is
        item.target = self;
        item.action = @selector(statusItemPressed:);
        item.hidden = YES;
        statusItems[i] = item;
        [statusBar addSubview:item];
    }
    [self addSubview:statusBar];
    return self;
}

- (void)dealloc
{
    [self tearDown];
    [noticeBar release];
    [noticeLabel release];
    [noticeButtons[0] release];
    [noticeButtons[1] release];
    [noticeClose release];
    [searchBar release];
    [searchField release];
    [searchStatus release];
    [searchDone release];
    [statusBar release];
    [statusRule release];
    statusPath->host = nil;
    [statusPath release];
    for (NSInteger i = 0; i < StatusItemCount; ++i)
        [statusItems[i] release];
    [statusFont release];
    [statusColor release];
    [dropOutline release];
    [dragFiles release];
    [explorer release];
    [explorerClip release];
    [explorerGrip release];
    [grip release];
    delete lines;
    [super dealloc];
}

// Everything that could call back into the owner, stopped: the item is going.
- (void)tearDown
{
    owner = nullptr;
    [grip detach];
    if (monitor) {
        [NSEvent removeMonitor:monitor];
        [monitor release];
        monitor = nil;
    }
    [[NSNotificationCenter defaultCenter] removeObserver:self];
    searchField.delegate = nil;
    if (storage)
        storage.delegate = nil;
    textView.delegate = nil;
    // Run twice, by the item and by dealloc: an ivar of nil is no message.
    if (textView)
        textView->host = nil;
    [textScroll release];
    textScroll = nil;
    [textView release];
    textView = nil;
    [storage release];
    storage = nil;
    [ruler release];
    ruler = nil;
    [undo removeAllActions];
    [undo release];
    undo = nil;
    pdfView.document = nil;
    pdfView.delegate = nil;
    if (pdfView)
        pdfView->host = nil;
    [pdfView release];
    pdfView = nil;
    [thumbnails release];
    thumbnails = nil;
    [pdfBox release];
    pdfBox = nil;
    if (imageView)
        imageView->host = nil;
    [imageView release];
    imageView = nil;
    [imageScroll release];
    imageScroll = nil;
    if (webView) {
        retireView(webView);
        webView->host = nil;
        [webView release];
        webView = nil;
    }
    [waitingPage release];
    waitingPage = nil;
    if (quickLook) {
        [quickLook close];
        [quickLook release];
        quickLook = nil;
    }
    if (dropCatcher) {
        dropCatcher->host = nil;
        [dropCatcher unregisterDraggedTypes];
    }
    [dropCatcher release];
    dropCatcher = nil;
    [quickLookBox release];
    quickLookBox = nil;
    [messageBox release];
    messageBox = nil;
    [messageLabel release];
    messageLabel = nil;
    [messageButton release];
    messageButton = nil;
    [self stopExplorerSlide];   // its display link retains this view
    [imageZoom stop];           // and its block this view
    [imageZoom release];
    imageZoom = nil;
    [noticeSlide stop];         // the same
    [noticeSlide release];
    noticeSlide = nil;
    [self endFlash];            // the same
    [explorer tearDown];
    if (explorerGrip)
        explorerGrip->host = nil;
    shown = nil;
}

- (BOOL)isFlipped
{
    return YES;
}

- (void)setFrameSize:(NSSize)size
{
    [super setFrameSize:size];
    [self layoutViews];
}

- (void)layoutViews
{
    const CGFloat fullWidth = NSWidth(self.bounds), h = NSHeight(self.bounds);
    // The file explorer at the left, from the top down to the status bar,
    // which runs under both; the notice, the search bar and the file beside
    // it, in `w`.
    // While it slides (showExplorer:animated:), only its part that is in,
    // `left` of its `treeWidth`, and the file beside that; its edge to drag
    // once it is all in.
    CGFloat left = 0, treeWidth = 0;
    const BOOL tree = explorer && explorerReveal > 0 && fullWidth - 1 - ExplorerMinWidth >= ExplorerContentMinWidth;
    if (tree) {
        treeWidth = std::clamp(explorerWidth, ExplorerMinWidth, fullWidth - 1 - ExplorerContentMinWidth) + 1;
        const CGFloat scale = self.window ? self.window.backingScaleFactor : 1;
        left = explorerReveal >= 1 ? treeWidth : std::round(treeWidth * explorerReveal * scale) / scale;
    }
    if (explorer) {
        const BOOL hadKeyboard = !tree && !explorer.hidden && [self explorerHasKeyboard];
        explorer.hidden = !tree;
        explorerClip.hidden = !tree;
        explorerGrip.hidden = !tree || !explorerShown || explorerReveal < 1;
        if (hadKeyboard)
            [self.window makeFirstResponder:[self keyboardView]];
    }
    const CGFloat w = fullWidth - left;
    CGFloat y = 0;
    if (!noticeBar.hidden) {
        // While it slides, its lower part, as tall as is in: what it holds,
        // laid out from its bottom (not flipped), comes down with it.
        const CGFloat scale = self.window ? self.window.backingScaleFactor : 1;
        const CGFloat noticeHeight =
            noticeReveal >= 1 ? NoticeHeight : std::round(NoticeHeight * noticeReveal * scale) / scale;
        noticeBar.frame = NSMakeRect(left, y, w, noticeHeight);
        CGFloat right = w - 8;
        noticeClose.frame = NSMakeRect(right - 20, (NoticeHeight - 20) / 2, 20, 20);
        right -= 26;
        for (NSInteger i = 1; i >= 0; --i) {
            NSButton *button = noticeButtons[i];
            if (button.hidden)
                continue;
            const NSSize size = button.fittingSize;
            button.frame = NSMakeRect(right - size.width, (NoticeHeight - size.height) / 2, size.width, size.height);
            right -= size.width + 6;
        }
        const CGFloat labelHeight = noticeLabel.fittingSize.height;
        noticeLabel.frame = NSMakeRect(10, (NoticeHeight - labelHeight) / 2, std::max<CGFloat>(0, right - 14), labelHeight);
        y += noticeHeight;
    }
    if (!searchBar.hidden) {
        searchBar.frame = NSMakeRect(left, y, w, SearchHeight);
        const NSSize done = searchDone.fittingSize;
        searchDone.frame = NSMakeRect(w - 8 - done.width, (SearchHeight - done.height) / 2, done.width, done.height);
        const CGFloat fieldWidth = std::min<CGFloat>(260, std::max<CGFloat>(80, w - done.width - 140));
        searchField.frame = NSMakeRect(8, (SearchHeight - 22) / 2, fieldWidth, 22);
        const CGFloat statusX = 8 + fieldWidth + 8;
        const CGFloat statusHeight = searchStatus.fittingSize.height;
        searchStatus.frame = NSMakeRect(statusX, (SearchHeight - statusHeight) / 2,
                                        std::max<CGFloat>(0, NSMinX(searchDone.frame) - 8 - statusX), statusHeight);
        y += SearchHeight;
    }
    CGFloat bottom = h;
    if (!statusBar.hidden) {
        bottom = std::max(y, h - statusBarHeight);
        statusBar.frame = NSMakeRect(0, bottom, fullWidth, h - bottom);
        [self layoutStatus];
    }
    if (tree) {
        const CGFloat treeBottom = statusBar.hidden ? h : std::max<CGFloat>(0, h - statusBarHeight);
        explorerClip.frame = NSMakeRect(0, 0, left, treeBottom);
        explorer.frame = NSMakeRect(left - treeWidth, 0, treeWidth, treeBottom);
        explorerGrip.frame = NSMakeRect(left - 4, 0, 7, treeBottom);
    }
    const NSRect content = NSMakeRect(left, y, w, std::max<CGFloat>(0, bottom - y));
    if (shown)
        shown.frame = content;
    if (shown == pdfBox) {
        const BOOL side = sidebarShown && NSWidth(content) >= 360;
        thumbnails.hidden = !side;
        const CGFloat sideWidth = side ? 112 : 0;
        thumbnails.frame = NSMakeRect(0, 0, sideWidth, NSHeight(content));
        pdfView.frame = NSMakeRect(sideWidth, 0, NSWidth(content) - sideWidth, NSHeight(content));
    } else if (shown == messageBox) {
        const CGFloat width = std::min<CGFloat>(420, NSWidth(content) - 40);
        const NSSize size = [messageLabel.cell cellSizeForBounds:NSMakeRect(0, 0, width, 10000)];
        const NSSize button = messageButton.hidden ? NSZeroSize : messageButton.fittingSize;
        const CGFloat total = size.height + (button.height > 0 ? button.height + 14 : 0);
        const CGFloat top = std::max<CGFloat>(10, (NSHeight(content) - total) / 2);
        messageLabel.frame = NSMakeRect((NSWidth(content) - width) / 2, top, width, size.height);
        messageButton.frame = NSMakeRect((NSWidth(content) - button.width) / 2, top + size.height + 14,
                                         button.width, button.height);
    } else if (shown == imageScroll && imageFit) {
        [self fitImage];
    }
}

// The view given the keyboard as the item gains active focus.
- (NSView *)keyboardView
{
    if (shown == textScroll && textView)
        return textView;
    if (shown == pdfBox && pdfView)
        return pdfView;
    if (shown == webView && webView)
        return webView;
    return self;
}

// Nor as a press the scene takes comes to it (CRTOptionGrip's hitTest:at:):
// the window gives the keyboard to the view pressed before it hands the
// press on, and the scene's press moves no keyboard.
- (BOOL)acceptsFirstResponder
{
    return !offWindow && !self.hidden && ![grip isScenePress:NSApp.currentEvent];
}

// Copy, of the Edit menu or Command-C, over a picture: the picture. Off over
// Quick Look and a message, which have none.
- (void)copy:(id)sender
{
    if (![self picture])
        return;
    NSPasteboard *board = [NSPasteboard generalPasteboard];
    [board clearContents];
    [board writeObjects:@[[self picture]]];
}

- (BOOL)validateMenuItem:(NSMenuItem *)item
{
    return item.action != @selector(copy:) || [self picture];
}

- (NSImage *)picture
{
    return shown == imageScroll ? imageView.image : nil;
}

// The host has the keyboard only over a picture, Quick Look or a message:
// the keys go on to Qt, as they would without it.
- (void)keyDown:(NSEvent *)event
{
    if (self.superview)
        [self.superview keyDown:event];
}

- (void)keyUp:(NSEvent *)event
{
    if (self.superview)
        [self.superview keyUp:event];
}

// ---- content ------------------------------------------------------------

// Shows `view` alone; what the others held is let go, but for the editor's
// text, which an SVG or HTML file's source keeps while its page shows.
- (void)showContent:(NSView *)view
{
    if (shown == view) {
        [self layoutViews];
        return;
    }
    NSView *old = shown;
    shown = view;
    if (old) {
        [old removeFromSuperview];
        if (old == pdfBox) {
            [[NSNotificationCenter defaultCenter] removeObserver:self name:nil object:pdfView];
            pdfView.document = nil;
        } else if (old == imageScroll) {
            imageView.image = nil;
        } else if (old == webView) {
            [waitingPage release];
            waitingPage = nil;
            [webView stopLoading];
            [webView loadHTMLString:@"" baseURL:nil];
        } else if (old == quickLookBox) {
            quickLook.previewItem = nil;
        }
    }
    if (view) {
        [self addSubview:view positioned:NSWindowBelow relativeTo:noticeBar];
        [self layoutViews];
    }
}

- (void)makeText
{
    if (textScroll)
        return;
    textScroll = [[NSScrollView alloc] initWithFrame:self.bounds];
    textScroll.hasVerticalScroller = YES;
    textScroll.hasHorizontalScroller = YES;
    textScroll.autohidesScrollers = YES;
    textScroll.borderType = NSNoBorder;
    textScroll.drawsBackground = YES;

    storage = [[NSTextStorage alloc] init];
    storage.delegate = self;
    NSLayoutManager *layout = [[[CRTFileLayoutManager alloc] init] autorelease];
    // Only what shows is laid out: a file of millions of lines opens at once.
    layout.allowsNonContiguousLayout = YES;
    [storage addLayoutManager:layout];
    NSTextContainer *container = [[[NSTextContainer alloc] initWithContainerSize:NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX)] autorelease];
    container.widthTracksTextView = NO;
    container.lineFragmentPadding = 4;
    [layout addTextContainer:container];

    textView = [[CRTFileTextView alloc] initWithFrame:NSMakeRect(0, 0, 100, 100) textContainer:container];
    textView->host = self;
    textView.delegate = self;
    textView.richText = NO;
    textView.importsGraphics = NO;
    textView.allowsUndo = YES;
    textView.usesFindBar = YES;
    textView.incrementalSearchingEnabled = YES;
    textView.automaticQuoteSubstitutionEnabled = NO;
    textView.automaticDashSubstitutionEnabled = NO;
    textView.automaticTextReplacementEnabled = NO;
    textView.automaticSpellingCorrectionEnabled = NO;
    textView.automaticLinkDetectionEnabled = NO;
    textView.automaticDataDetectionEnabled = NO;
    textView.automaticTextCompletionEnabled = NO;
    textView.continuousSpellCheckingEnabled = NO;
    textView.grammarCheckingEnabled = NO;
    textView.smartInsertDeleteEnabled = NO;
    textView.displaysLinkToolTips = NO;
    textView.usesFontPanel = NO;
    textView.usesRuler = NO;
    textView.minSize = NSMakeSize(0, 0);
    textView.maxSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
    textView.verticallyResizable = YES;
    textView.horizontallyResizable = YES;
    textView.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
    textView.textContainerInset = NSMakeSize(2, 4);
    textScroll.documentView = textView;

    ruler = [[CRTFileLineRuler alloc] initWithScrollView:textScroll];
    ruler->lines = lines;
    ruler.clientView = textView;
    textScroll.verticalRulerView = ruler;
    textScroll.hasVerticalRuler = YES;
    textScroll.rulersVisible = YES;

    // An undo of the pane's own: the window's would be shared with every
    // editor in it.
    undo = [[CRTFileUndoManager alloc] init];
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserver:self selector:@selector(undoClosedGroup:) name:NSUndoManagerDidCloseUndoGroupNotification object:undo];
    [center addObserver:self selector:@selector(undoUndid:) name:NSUndoManagerDidUndoChangeNotification object:undo];
    [center addObserver:self selector:@selector(undoRedid:) name:NSUndoManagerDidRedoChangeNotification object:undo];
    textScroll.contentView.postsBoundsChangedNotifications = YES;
    [center addObserver:self selector:@selector(textScrolled:) name:NSViewBoundsDidChangeNotification
                 object:textScroll.contentView];
    // The person's own scrolling, with a trackpad, a wheel or the scroller's
    // knob: AppKit posts none of these for a scroll the app makes.
    [center addObserver:self selector:@selector(personScrolled:) name:NSScrollViewDidLiveScrollNotification
                 object:textScroll];
    [center addObserver:self selector:@selector(personScrolled:) name:NSScrollViewDidEndLiveScrollNotification
                 object:textScroll];
}

- (NSUndoManager *)undoManagerForTextView:(NSTextView *)view
{
    return undo;
}

// Whether the text's lines can still be shown whole (longLineCuts) with
// `strings` in place of `ranges` of it. Only the lines those are in are looked
// at: what the ones about them take up is kept from edit to edit (LineIndex).
- (BOOL)linesFit:(NSArray<NSString *> *)strings in:(NSArray<NSValue *> *)ranges
{
    NSString *text = storage.string;
    NSFont *font = ruler->textFont;
    const NSUInteger first = lines->lineOf(ranges.firstObject.rangeValue.location);
    const NSUInteger last = lines->lineOf(NSMaxRange(ranges.lastObject.rangeValue));
    NSMutableString *edited = [NSMutableString string];   // those lines, as they would be
    NSUInteger at = lines->startOf(first);
    for (NSUInteger i = 0; i < ranges.count; ++i) {
        const NSRange range = ranges[i].rangeValue;
        [edited appendString:[text substringWithRange:NSMakeRange(at, range.location - at)]];
        [edited appendString:strings[i]];
        at = NSMaxRange(range);
    }
    [edited appendString:[text substringWithRange:NSMakeRange(at, lines->endOf(last, text.length) - at)]];

    const NSUInteger from = first - std::min<NSUInteger>(first, ViewLines - 1);
    const NSUInteger to = std::min<NSUInteger>(last + ViewLines, lines->count());
    std::vector<double> shares = lines->shares(text, font, from, first);
    for (const std::vector<double> &more : {lineShares(edited, font), lines->shares(text, font, last + 1, to)})
        shares.insert(shares.end(), more.begin(), more.end());
    const double full = fullestView(shares);
    // Too long already, as another font can make them: not longer still.
    return full <= 1 || full <= fullestView(lines->shares(text, font, from, to));
}

// Asked before each edit of the text: typed, pasted, dropped, Find's Replace,
// Format's, an AI tool's. One that would make its lines too long to show whole
// is refused, all of it, as macOS would hold the app up laying them out. Undo
// and redo are not: they bring back a text that was shown, and lose their step
// when refused. Nor is a reload, whose text was looked at whole and may pass
// the limit on its way.
- (BOOL)textView:(NSTextView *)view shouldChangeTextInRanges:(NSArray<NSValue *> *)ranges
    replacementStrings:(NSArray<NSString *> *)strings
{
    if (!strings || reloading || undo.isUndoing || undo.isRedoing || [self linesFit:strings in:ranges])
        return YES;
    if (owner)
        owner->nativeEditRefused();
    return NO;
}

// As NSDocument counts changes: a group closed (a typing run, a paste, a
// format) is one, an undo takes one back, a redo gives it again; the text is
// as saved when the count is.
- (void)undoClosedGroup:(NSNotification *)note
{
    if (owner && undo.groupingLevel == 0 && !undo.isUndoing && !undo.isRedoing)
        owner->nativeUndoStep(1);
}

- (void)undoUndid:(NSNotification *)note
{
    if (owner)
        owner->nativeUndoStep(-1);
}

- (void)undoRedid:(NSNotification *)note
{
    if (owner)
        owner->nativeUndoStep(1);
}

- (void)textScrolled:(NSNotification *)note
{
    if (owner)
        owner->nativeScrolled();
}

- (void)personScrolled:(NSNotification *)note
{
    (void)note;
    [self personActs];
}

- (void)textStorage:(NSTextStorage *)textStorage didProcessEditing:(NSTextStorageEditActions)editedMask
              range:(NSRange)editedRange changeInLength:(NSInteger)delta
{
    if (!(editedMask & NSTextStorageEditedCharacters))
        return;
    lines->edited(textStorage.string, editedRange, delta);
    if (owner)
        owner->nativeTextChanged();
}

- (void)textFinderAction:(NSTextFinderAction)action
{
    NSMenuItem *item = [[[NSMenuItem alloc] init] autorelease];
    item.tag = action;
    [textView performTextFinderAction:item];
}

// NO when it is no PDF, or takes too long to open: `*why` says which.
- (BOOL)showPdf:(NSURL *)url why:(QString *)why
{
    bool late = false;
    PDFDocument *document = openedInTime(^id(const QDeadlineTimer &patience) {
        PDFDocument *opened = [[[PDFDocument alloc] initWithURL:url] autorelease];
        // Each page is looked up here already: PDFView does so on the main
        // thread, measured 9 s for 20,000 in one list, and at once for those
        // Core Graphics has.
        const size_t pages = opened.pageCount;
        size_t found = 0;
        while (found < pages && !patience.hasExpired())
            CGPDFDocumentGetPage(opened.documentRef, ++found);
        return found == pages ? opened : nil;
    }, &late);
    if (!document) {
        *why = late ? takesTooLong(owner->title())
                    : FilePaneView::tr("“%1” could not be opened as a PDF: it may be damaged.").arg(owner->title());
        return NO;
    }
    if (!pdfBox) {
        pdfBox = [[NSView alloc] initWithFrame:self.bounds];
        pdfView = [[CRTFilePdfView alloc] initWithFrame:self.bounds];
        pdfView->host = self;
        pdfView.delegate = self;
        pdfView.autoScales = YES;
        pdfView.displayMode = kPDFDisplaySinglePageContinuous;
        pdfView.displaysPageBreaks = YES;
        thumbnails = [[PDFThumbnailView alloc] initWithFrame:NSZeroRect];
        thumbnails.PDFView = pdfView;
        thumbnails.thumbnailSize = NSMakeSize(84, 108);
        thumbnails.allowsDragging = NO;
        thumbnails.allowsMultipleSelection = NO;
        [pdfBox addSubview:thumbnails];
        [pdfBox addSubview:pdfView];
    }
    pdfView.document = document;
    pdfView.autoScales = YES;
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center removeObserver:self name:nil object:pdfView];
    [center addObserver:self selector:@selector(pdfChanged:) name:PDFViewPageChangedNotification object:pdfView];
    [center addObserver:self selector:@selector(pdfChanged:) name:PDFViewScaleChangedNotification object:pdfView];
    [self showContent:pdfBox];
    return YES;
}

// A link to another page of the PDF does not come here. Without this, PDFKit
// gives macOS whatever address the link has, and a /Launch action's file.
- (void)PDFViewWillClickOnLink:(PDFView *)sender withURL:(NSURL *)url
{
    (void)sender;
    openLink(url);
}

- (void)pdfChanged:(NSNotification *)note
{
    if (!owner)
        return;
    owner->nativeScrolled();
    // Also on the pane's resize while fitted, which rememberZoom tells.
    if ([note.name isEqualToString:PDFViewScaleChangedNotification])
        owner->nativeZoomedByHand();
}

// NO when it is no picture NSImage reads; or one too large (PictureLimit) or
// that takes too long to open, which `*why` then says. `*why` with YES: an
// animation shown still.
- (BOOL)showImage:(NSURL *)url why:(QString *)why
{
    const auto tooLarge = [&](const QString &size) {
        *why = FilePaneView::tr("“%1” is %2: too large to show as a picture.").arg(owner->title(), size);
        return NO;
    };
    const QLocale locale;
    const qint64 bytes = QFileInfo(owner->path()).size();
    if (bytes > FilePaneView::PictureLimit)
        return tooLarge(locale.formattedDataSize(bytes));
    // Read here first, however slow its disk: only the work the picture itself
    // makes is timed.
    [[[NSData alloc] initWithContentsOfURL:url] release];
    __block bool gif = false, tooMany = false;
    bool late = false;
    NSImage *image = openedInTime(^id(const QDeadlineTimer &) {
        // NSImage's time grows with the square of a file's pages or frames,
        // except a GIF's, and nothing stops it: measured 31 s for a TIFF of
        // 10,000 pages, so days for one of a million.
        if (CGImageSourceRef source = CGImageSourceCreateWithURL((CFURLRef)url, nullptr)) {
            gif = [(NSString *)CGImageSourceGetType(source) isEqualToString:UTTypeGIF.identifier];
            tooMany = !gif && CGImageSourceGetCount(source) > 10000;
            CFRelease(source);
        }
        return tooMany ? nil : [[[NSImage alloc] initWithContentsOfURL:url] autorelease];
    }, &late);
    if (late || (!image && tooMany)) {
        *why = takesTooLong(owner->title());
        return NO;
    }
    if (!image || image.representations.count == 0)
        return NO;
    // Its size in pixels: the largest of its representations (an icon has
    // several), one pixel a point at Actual Size.
    NSSize pixels = NSZeroSize;
    NSInteger bits = 8;
    NSInteger frames = 1;
    for (NSImageRep *rep in image.representations) {
        if (rep.pixelsWide * rep.pixelsHigh > pixels.width * pixels.height) {
            pixels = NSMakeSize(rep.pixelsWide, rep.pixelsHigh);
            bits = std::max<NSInteger>(8, rep.bitsPerSample);
        }
        if ([rep isKindOfClass:[NSBitmapImageRep class]]) {
            NSNumber *count = [(NSBitmapImageRep *)rep valueForProperty:NSImageFrameCount];
            frames = std::max<NSInteger>(frames, count.integerValue);
        }
    }
    if (pixels.width < 1 || pixels.height < 1)
        pixels = image.size;
    if (pixels.width < 1 || pixels.height < 1)
        return NO;
    // Nothing of it is decoded before it is drawn. A small file can hold a
    // picture of any size.
    const double decoded = pixels.width * pixels.height * 4 * bits / 8;
    if (decoded > FilePaneView::PictureLimit)
        return tooLarge(FilePaneView::tr("%1 × %2 pixels").arg(locale.toString(qRound64(pixels.width)),
                                                               locale.toString(qRound64(pixels.height))));
    // Each frame stays decoded once it was shown, except a GIF's: measured
    // 10 GB for the six frames of a file of 25 MB.
    const bool still = !gif && decoded * frames > FilePaneView::PictureLimit;
    if (still)
        *why = FilePaneView::tr("Shown still: playing its %1 frames would take too much memory.")
                   .arg(locale.toString(qlonglong(frames)));
    if (!imageScroll) {
        imageScroll = [[NSScrollView alloc] initWithFrame:self.bounds];
        CRTFileCentringClipView *clip = [[[CRTFileCentringClipView alloc] initWithFrame:self.bounds] autorelease];
        imageScroll.contentView = clip;
        imageScroll.hasVerticalScroller = YES;
        imageScroll.hasHorizontalScroller = YES;
        imageScroll.autohidesScrollers = YES;
        imageScroll.borderType = NSNoBorder;
        imageScroll.allowsMagnification = YES;
        imageScroll.minMagnification = 0.02;
        imageScroll.maxMagnification = 32;
        imageView = [[CRTFileImageView alloc] initWithFrame:NSZeroRect];
        imageView->host = self;
        imageView.imageScaling = NSImageScaleAxesIndependently;
        imageView.editable = NO;
        imageScroll.documentView = imageView;
        [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(imageMagnified:)
                                                     name:NSScrollViewDidEndLiveMagnifyNotification object:imageScroll];
    }
    image.size = pixels;
    imagePixels = pixels;
    imageFrames = frames;
    imageView.animates = !still;
    imageView.image = image;
    imageView.frame = NSMakeRect(0, 0, pixels.width, pixels.height);
    [self showContent:imageScroll];
    imageFit = [self imageOpensFitted];
    if (imageFit)
        [self fitImage];
    else
        [self setImageMagnification:1];
    return YES;
}

// A picture opens fitted when it is larger than the pane, else at its
// actual size (unless its zoom was kept: FilePaneView::restoreZoom).
- (BOOL)imageOpensFitted
{
    const NSSize room = imageScroll.contentSize;
    return imagePixels.width > room.width || imagePixels.height > room.height;
}

- (void)fitImage
{
    [self fitImageAnimated:NO];
}

// The picture fitted to the pane: eased there, `animated` (Zoom to Fit), or
// at once (the pane resized, which also stops an eased one).
- (void)fitImageAnimated:(BOOL)animated
{
    const NSSize room = imageScroll.contentSize;
    if (imagePixels.width < 1 || imagePixels.height < 1 || room.width < 1 || room.height < 1)
        return;
    const CGFloat scale = std::min(room.width / imagePixels.width, room.height / imagePixels.height);
    if (animated) {
        [self setImageMagnification:scale animated:YES];
        return;
    }
    [imageZoom stop];
    [imageZoom release];
    imageZoom = nil;
    if (std::abs(imageScroll.magnification - scale) > 1e-4)
        imageScroll.magnification = scale;
    if (owner)
        owner->nativeImageZoomed();
}

- (void)setImageMagnification:(CGFloat)magnification
{
    [self setImageMagnification:magnification animated:NO];
}

// The picture at `magnification`, about the middle of what is in sight: at
// once, or, `animated` (the person's zoom in, out or to actual size), eased
// there in a fifth of a second, at once all the same with Reduce Motion.
// Its own display link rather than the scroll view's animator, which,
// measured, left the zoom where it was for the whole time, then jumped.
- (void)setImageMagnification:(CGFloat)magnification animated:(BOOL)animated
{
    const NSRect visible = imageScroll.documentVisibleRect;
    const NSPoint centre = NSMakePoint(NSMidX(visible), NSMidY(visible));
    const CGFloat to = std::clamp<CGFloat>(magnification, imageScroll.minMagnification, imageScroll.maxMagnification);
    const CGFloat from = imageScroll.magnification;
    [imageZoom stop];
    [imageZoom release];
    imageZoom = nil;
    if (!animated || !inSight(self) || reducesMotion() || std::abs(to - from) < 1e-4) {
        [imageScroll setMagnification:to centeredAtPoint:centre];
        if (owner)
            owner->nativeImageZoomed();
        return;
    }
    imageZoomTarget = to;
    imageZoom = [[CRTEase easeIn:self time:0.2 step:^(double x) {
        [imageScroll setMagnification:from + (to - from) * x centeredAtPoint:centre];
        if (owner)
            owner->nativeImageZoomed();
    } done:^{
        [imageZoom release];
        imageZoom = nil;
    }] retain];
}

// The picture's zoom, or where it is easing to: a zoom in or out pressed
// again meanwhile goes on from there.
- (CGFloat)imageMagnificationAhead
{
    return imageZoom ? imageZoomTarget : imageScroll.magnification;
}

- (void)imageMagnified:(NSNotification *)note
{
    imageFit = NO;
    if (owner) {
        owner->nativeImageZoomed();
        owner->nativeZoomedByHand();
    }
}

// Shows a file as a page, which runs no script and loads nothing from the
// network: the file can come from anyone, and opening it would tell them so,
// with whatever its scripts found out, open other apps, and put a page of
// theirs in the file's place.
- (void)showWeb:(NSURL *)url
{
    if (!webView) {
        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        // Nothing kept: a file's page shares no cookies or storage with the
        // browser panes.
        config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
        config.defaultWebpagePreferences.allowsContentJavaScript = NO;
        webView = [[CRTFileWebView alloc] initWithFrame:self.bounds configuration:config];
        webView->host = self;
        webView.navigationDelegate = self;
        webView.allowsMagnification = YES;
    }
    [self showContent:webView];
    [waitingPage release];
    waitingPage = [url retain];
    [self loadWaitingPage];
}

// The rules that keep a page off the network are compiled once for the app, as
// the first page is shown. The page waits for them, as one loaded before would
// have asked for its pictures by then, and is not shown without them.
- (void)loadWaitingPage
{
    static WKContentRuleList *rules = nil;   // retained, for the app's life
    if (!waitingPage)
        return;
    if (rules) {
        [webView.configuration.userContentController addContentRuleList:rules];
        [webView loadFileURL:waitingPage allowingReadAccessToURL:waitingPage.URLByDeletingLastPathComponent];
        [waitingPage release];
        waitingPage = nil;
        return;
    }
    [[WKContentRuleListStore defaultStore]
        compileContentRuleListForIdentifier:@"CRTPlusFilePages"
                     encodedContentRuleList:
        @"[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block\"}},"
         "{\"trigger\":{\"url-filter\":\"^file:\"},\"action\":{\"type\":\"ignore-previous-rules\"}},"
         "{\"trigger\":{\"url-filter\":\"^about:\"},\"action\":{\"type\":\"ignore-previous-rules\"}},"
         "{\"trigger\":{\"url-filter\":\"^data:\"},\"action\":{\"type\":\"ignore-previous-rules\"}},"
         "{\"trigger\":{\"url-filter\":\"^blob:\"},\"action\":{\"type\":\"ignore-previous-rules\"}}]"
                          completionHandler:^(WKContentRuleList *list, NSError *error) {
        @autoreleasepool {
            if (list && !rules)
                rules = [list retain];
            if (rules) {
                [self loadWaitingPage];
            } else if (waitingPage) {
                qWarning("FilePaneView: the rules for a file's page did not compile: %s",
                         error.localizedDescription.UTF8String);
                [self showMessage:FilePaneView::tr("“%1” could not be shown as a page: CRT Plus could not block "
                                                   "what it loads from the internet.")
                                      .arg(owner->title()).toNSString()
                           button:@"Show in Finder"];
            }
        }
    }];
}

// Where a page may go: to a file in its folder or in one in that, and, sent
// there by the person, to a web page or a mail address, in the default app for
// it. buttonNumber tells those (a click, Return on a link, the menu's Open
// Link) from what a page does by itself, a refresh, which has 0 (measured).
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    NSURL *url = action.request.URL;
    const bool inFrame = action.targetFrame && !action.targetFrame.mainFrame;
    bool allowed = false;
    if (url.isFileURL)
        allowed = [self pageMayShow:url.path];
    else if ([url.absoluteString isEqualToString:@"about:blank"])   // showContent: leaves the view with it
        allowed = true;
    else if (inFrame && [url.scheme isEqualToString:@"data"])   // its page is in the file itself
        allowed = true;
    else if (action.navigationType == WKNavigationTypeLinkActivated && action.buttonNumber != 0)
        openLink(url);
    decisionHandler(allowed ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}

// The page itself, or a file in its folder or in one in that, wherever links
// on the way lead; no folder, and so no app or other package.
- (bool)pageMayShow:(NSString *)path
{
    if (!owner)
        return false;
    NSString *page = owner->path().toNSString();
    NSString *folder = [CRTFileExplorer canonicalPath:page.stringByDeletingLastPathComponent];
    NSString *real = [CRTFileExplorer canonicalPath:path];
    struct stat st;
    return stat(real.fileSystemRepresentation, &st) == 0 && S_ISREG(st.st_mode)
        && ([real hasPrefix:[folder stringByAppendingString:@"/"]]
            || [real isEqualToString:[CRTFileExplorer canonicalPath:page]]);
}

- (void)showQuickLook:(NSURL *)url
{
    if (!quickLook) {
        quickLookBox = [[NSView alloc] initWithFrame:self.bounds];
        quickLook = [[QLPreviewView alloc] initWithFrame:quickLookBox.bounds style:QLPreviewViewStyleNormal];
        quickLook.shouldCloseWithWindow = NO;
        quickLook.autostarts = YES;
        quickLook.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [quickLookBox addSubview:quickLook];
        // A sibling of the preview's in a box of the pane's, not one of its
        // subviews: Quick Look adds its own as the preview loads, in front.
        dropCatcher = [[CRTFileDropCatcher alloc] initWithFrame:quickLookBox.bounds];
        dropCatcher->host = self;
        dropCatcher.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        [dropCatcher registerForDraggedTypes:@[NSPasteboardTypeFileURL]];
        [quickLookBox addSubview:dropCatcher positioned:NSWindowAbove relativeTo:quickLook];
    }
    quickLook.previewItem = url;
    [self showContent:quickLookBox];
}

- (void)showMessage:(NSString *)text button:(NSString *)button
{
    if (!messageBox) {
        messageBox = [[NSView alloc] initWithFrame:self.bounds];
        messageLabel = [[NSTextField wrappingLabelWithString:@""] retain];
        messageLabel.alignment = NSTextAlignmentCenter;
        messageLabel.font = [NSFont systemFontOfSize:13];
        [messageBox addSubview:messageLabel];
        messageButton = smallButton(@"", self, @selector(messageButtonPressed:), 0);
        [messageBox addSubview:messageButton];
    }
    messageLabel.stringValue = text;
    messageButton.title = button ?: @"";
    messageButton.hidden = button.length == 0;
    [self showContent:messageBox];
}

- (void)messageButtonPressed:(id)sender
{
    if (owner)
        owner->revealInFinder();
}

// ---- the notice bar and the search bar -----------------------------------

- (void)showNotice:(NSString *)text first:(NSString *)first second:(NSString *)second animated:(BOOL)animated
{
    noticeLabel.stringValue = text;
    noticeLabel.toolTip = text;
    NSString *titles[2] = {first, second};
    for (int i = 0; i < 2; ++i) {
        noticeButtons[i].title = titles[i] ?: @"";
        noticeButtons[i].hidden = titles[i].length == 0;
    }
    noticeBar.layer.backgroundColor = nsColor(noticeTint).CGColor;
    if (noticeShown)
        [self layoutViews];   // another notice in place of the one shown
    else
        [self revealNotice:YES animated:animated];
}

- (void)hideNoticeAnimated:(BOOL)animated
{
    if (noticeShown || noticeSlide)
        [self revealNotice:NO animated:animated];
}

// The notice bar shown (`on`) or hidden: at once, or, `animated`, sliding
// down from the top of the pane or back up in a fifth of a second, easing
// in and out, the file moving with it; at once all the same with Reduce
// Motion or out of sight. Turned round while it slides, it goes back from
// where it is, in the time that way takes.
- (void)revealNotice:(BOOL)on animated:(BOOL)animated
{
    noticeShown = on;
    [noticeSlide stop];
    [noticeSlide release];
    noticeSlide = nil;
    const CGFloat from = noticeBar.hidden ? 0 : noticeReveal, to = on ? 1 : 0;
    if (!animated || !inSight(self) || reducesMotion() || std::abs(to - from) < 1e-3) {
        noticeReveal = to;
        noticeBar.hidden = !on;
        [self layoutViews];
        return;
    }
    noticeReveal = from;
    noticeBar.hidden = NO;
    [self layoutViews];
    noticeSlide = [[CRTEase easeIn:self time:0.2 * std::abs(to - from) step:^(double x) {
        noticeReveal = from + (to - from) * x;
        [self layoutViews];
    } done:^{
        noticeBar.hidden = !noticeShown;
        [self layoutViews];
        [noticeSlide release];
        noticeSlide = nil;
    }] retain];
}

// `ranges` of the text marked in `color`, fading out in about four fifths
// of a second, easing in and out: lines another program changed, as a
// reload shows them. With Reduce Motion, marked as long, then gone at once;
// not out of sight. While the text scrolls to them (followChanges) they stay
// marked as they are, and fade once there.
- (void)flashRanges:(NSArray<NSValue *> *)ranges color:(NSColor *)color
{
    [self endFlash];
    if (!textView || !ranges.count || !color || !inSight(self))
        return;
    NSLayoutManager *layout = textView.layoutManager;
    const NSUInteger length = textView.textStorage.length;
    // A color of its own (a copy): the flash's runs are told by it.
    flashColor = [[color colorWithAlphaComponent:color.alphaComponent] retain];
    flashAlpha = color.alphaComponent;
    for (NSValue *value in ranges) {
        const NSRange range = NSIntersectionRange(value.rangeValue, NSMakeRange(0, length));
        if (range.length)
            [layout addTemporaryAttribute:NSBackgroundColorAttributeName value:flashColor forCharacterRange:range];
    }
    [self fadeFlash];
}

- (void)fadeFlash
{
    [flash stop];
    [flash release];
    flash = nil;
    if (!flashColor)
        return;
    const BOOL fades = !reducesMotion();
    flash = [[CRTEase easeIn:self time:0.8 step:^(double x) {
        if (fades && x < 1)
            [self setFlashAlpha:flashAlpha * (1 - x)];
    } done:^{
        [self endFlash];
    }] retain];
}

// The runs in the flash's color, in `alpha` of it: where they are now, the
// text edited meanwhile.
- (void)setFlashAlpha:(CGFloat)alpha
{
    if (!textView || !flashColor)
        return;
    NSLayoutManager *layout = textView.layoutManager;
    NSColor *next = [[flashColor colorWithAlphaComponent:alpha] retain];
    for (NSValue *value in [self flashRuns])
        [layout addTemporaryAttribute:NSBackgroundColorAttributeName value:next forCharacterRange:value.rangeValue];
    [flashColor release];
    flashColor = next;
}

- (NSArray<NSValue *> *)flashRuns
{
    NSMutableArray<NSValue *> *runs = [NSMutableArray array];
    if (!textView || !flashColor)
        return runs;
    NSLayoutManager *layout = textView.layoutManager;
    const NSUInteger length = textView.textStorage.length;
    NSUInteger at = 0;
    while (at < length) {
        NSRange range = NSMakeRange(at, 1);
        const id value = [layout temporaryAttribute:NSBackgroundColorAttributeName atCharacterIndex:at
                                longestEffectiveRange:&range inRange:NSMakeRange(at, length - at)];
        if (value == flashColor && range.length)
            [runs addObject:[NSValue valueWithRange:range]];
        at = std::max(NSMaxRange(range), at + 1);
    }
    return runs;
}

// The flash gone, and the scroll to what it marks stopped where it is.
- (void)endFlash
{
    [follow stop];
    [follow release];
    follow = nil;
    [flash stop];
    [flash release];
    flash = nil;
    if (textView && flashColor) {
        NSLayoutManager *layout = textView.layoutManager;
        for (NSValue *value in [self flashRuns])
            [layout removeTemporaryAttribute:NSBackgroundColorAttributeName forCharacterRange:value.rangeValue];
    }
    [flashColor release];
    flashColor = nil;
}

// The scroll to a change over, or stopped where it is, the person having
// taken over: what changed fades from now.
- (void)stopFollowing
{
    if (!follow)
        return;
    [follow stop];
    [follow release];
    follow = nil;
    [self fadeFlash];
}

// The person did something in the pane: scrolled, clicked, typed, or moved
// the caret. A caret the pane itself moves, or puts back, comes here too:
// where it does, a QScopedValueRollback keeps personActed as it was.
- (void)personActs
{
    personActed = CACurrentMediaTime();
    [self stopFollowing];
}

// Whether the text must stay where it is, for the person: they did
// something in the pane in the last five seconds, hold a mouse button
// pressed in it, have text selected or the keyboard in the find bar.
- (BOOL)personIsBusy
{
    if (personActed > 0 && CACurrentMediaTime() - personActed < 5)
        return YES;
    if (pressedHere && NSEvent.pressedMouseButtons)
        return YES;
    if (textView.selectedRange.length)
        return YES;
    NSResponder *responder = self.window.firstResponder;
    return textScroll.findBarVisible && [responder isKindOfClass:[NSView class]]
        && [(NSView *)responder isDescendantOf:textScroll.findBarView];
}

- (void)noticeButton:(NSButton *)sender
{
    if (owner)
        owner->nativeNoticeAction(int(sender.tag));
}

// ---- the status bar -------------------------------------------------------

- (void)setStatusPath:(NSString *)path tip:(NSString *)tip label:(NSString *)label
{
    if (statusPath->text.length && ![statusPath->text isEqualToString:path ?: @""])
        crossFade(statusPath);   // another file, or the same renamed
    [statusPath->text release];
    statusPath->text = [(path ?: @"") copy];
    statusPath.toolTip = tip;
    statusPath.accessibilityLabel = label;
}

// What item `which` says, "" for nothing (hidden); `brief` when the full
// text has no room, `label` for VoiceOver and the tooltip.
- (void)setStatus:(StatusItem)which text:(NSString *)text brief:(NSString *)brief label:(NSString *)label
             menu:(BOOL)menu
{
    CRTFileStatusItem *item = statusItems[which];
    // A change of what the file is, cross-faded; not what changes as one
    // types or scrolls (the caret, the counts, a page's size, what a view
    // shows), nor a first one.
    if (which != StatusCaret && which != StatusCounts && which != StatusSize && which != StatusView
        && item->full.length && ![item->full isEqualToString:text ?: @""])
        crossFade(item);
    [item->full release];
    item->full = [(text ?: @"") copy];
    [item->brief release];
    item->brief = [brief copy];
    item->hasMenu = menu;
    item.accessibilityLabel = label;
    item.accessibilityRole = menu ? NSAccessibilityPopUpButtonRole : NSAccessibilityStaticTextRole;
    item.accessibilityHelp = menu ? @"Shows a menu to change it" : nil;
    item.toolTip = label;
}

// The path at the left, cut in its middle; the items at the right. Short
// of room, the indentation goes first, then the colors, the counts
// (shortened first), the encoding, the line endings, the caret, a file's
// size (shortened first), what its view shows, that it is read-only, and the
// language last.
- (void)layoutStatus
{
    const NSRect bounds = statusBar.bounds;
    const CGFloat w = NSWidth(bounds), h = NSHeight(bounds);
    statusRule.frame = NSMakeRect(0, h - 1, w, 1);   // not flipped: its top
    NSFont *font = statusFont ?: [NSFont systemFontOfSize:[NSFont smallSystemFontSize]];
    NSDictionary *attributes = @{NSFontAttributeName: font,
                                 NSForegroundColorAttributeName: statusColor ?: NSColor.secondaryLabelColor};
    const CGFloat gap = 14, margin = 8, pad = 6;
    const auto measure = [&](NSString *s) { return std::ceil([s sizeWithAttributes:attributes].width) + pad; };
    CGFloat width[StatusItemCount] = {};
    bool use[StatusItemCount] = {};
    bool brief[StatusItemCount] = {};
    for (NSInteger i = 0; i < StatusItemCount; ++i) {
        use[i] = statusItems[i]->full.length > 0;
        if (use[i])
            width[i] = measure(statusItems[i]->full);
    }
    const auto total = [&] {
        CGFloat sum = 0;
        int n = 0;
        for (NSInteger i = 0; i < StatusItemCount; ++i) {
            if (use[i]) {
                sum += width[i];
                ++n;
            }
        }
        return sum + gap * std::max(0, n - 1);
    };
    NSString *path = statusPath->text ?: @"";
    const CGFloat pathWanted = path.length ? std::min<CGFloat>(120, measure(path)) : 0;
    const CGFloat room = w - 2 * margin - (pathWanted > 0 ? pathWanted + gap : 0);
    static const StatusItem drops[] = {StatusIndent, StatusTheme, StatusCounts,   StatusEncoding, StatusEnding,
                                       StatusCaret,  StatusSize,  StatusView,     StatusReadOnly, StatusLanguage};
    for (StatusItem d : drops) {
        if (total() <= room)
            break;
        if (!use[d])
            continue;
        if (statusItems[d]->brief.length) {
            brief[d] = true;
            width[d] = measure(statusItems[d]->brief);
            if (total() <= room)
                break;
        }
        use[d] = false;
    }
    const CGFloat lineHeight = std::ceil(font.ascender - font.descender + font.leading);
    const CGFloat itemHeight = std::min(h - 1, lineHeight + 4);
    CGFloat x = w - margin;
    for (NSInteger i = StatusItemCount - 1; i >= 0; --i) {
        CRTFileStatusItem *item = statusItems[i];
        item.hidden = !use[i];
        if (!use[i])
            continue;
        item.attributedTitle = [[[NSAttributedString alloc] initWithString:brief[i] ? item->brief : item->full
                                                                attributes:attributes] autorelease];
        item.frame = NSMakeRect(x - width[i], std::floor((h - 1 - itemHeight) / 2), width[i], itemHeight);
        x -= width[i] + gap;
    }
    const CGFloat pathWidth = std::min(x - margin, measure(path));
    statusPath.hidden = path.length == 0 || pathWidth < 30;
    NSMutableParagraphStyle *cut = [[[NSMutableParagraphStyle alloc] init] autorelease];
    cut.lineBreakMode = NSLineBreakByTruncatingMiddle;
    cut.alignment = NSTextAlignmentLeft;
    NSMutableDictionary *pathAttributes = [[attributes mutableCopy] autorelease];
    pathAttributes[NSParagraphStyleAttributeName] = cut;
    statusPath.attributedTitle = [[[NSAttributedString alloc] initWithString:path attributes:pathAttributes] autorelease];
    statusPath.frame = NSMakeRect(margin, std::floor((h - 1 - itemHeight) / 2), std::max<CGFloat>(0, pathWidth),
                                  itemHeight);
}

// An item with a menu: the menu, from what the pane says it can be, as a
// pop-up's, the item ticked over the item.
- (void)statusItemPressed:(CRTFileStatusItem *)item
{
    if (!owner || !item->hasMenu)
        return;
    NSMenu *menu = [[[NSMenu alloc] initWithTitle:@""] autorelease];
    menu.autoenablesItems = NO;
    NSMenuItem *ticked = nil;
    for (const FilePaneView::StatusChoice &choice : owner->statusChoices(int(item->which))) {
        if (choice.kind == FilePaneView::StatusChoice::Separator) {
            [menu addItem:[NSMenuItem separatorItem]];
            continue;
        }
        if (choice.kind == FilePaneView::StatusChoice::Header) {
            [menu addItem:[NSMenuItem sectionHeaderWithTitle:choice.title.toNSString()]];
            continue;
        }
        NSMenuItem *entry = [[[NSMenuItem alloc] initWithTitle:choice.title.toNSString()
                                                        action:@selector(statusMenuChose:)
                                                 keyEquivalent:@""] autorelease];
        entry.target = self;
        entry.tag = item->which;
        entry.representedObject = choice.value.toNSString();
        entry.enabled = choice.enabled;
        if (choice.checked) {
            entry.state = NSControlStateValueOn;
            if (!ticked)
                ticked = entry;
        }
        [menu addItem:entry];
    }
    [menu popUpMenuPositioningItem:ticked atLocation:NSMakePoint(0, item.isFlipped ? 0 : NSHeight(item.bounds))
                            inView:item];
}

- (void)statusMenuChose:(NSMenuItem *)entry
{
    if (owner)
        owner->nativeStatusChoice(int(entry.tag), QString::fromNSString(entry.representedObject));
}

- (void)textViewDidChangeSelection:(NSNotification *)note
{
    [self personActs];
    if (owner)
        owner->nativeSelectionChanged();
}

- (void)showSearch
{
    searchBar.hidden = NO;
    [self layoutViews];
    [self.window makeFirstResponder:searchField];
}

- (void)hideSearch
{
    if (searchBar.hidden)
        return;
    const BOOL hadKeyboard = [self.window.firstResponder isKindOfClass:[NSView class]]
        && [(NSView *)self.window.firstResponder isDescendantOf:searchBar];
    searchBar.hidden = YES;
    searchStatus.stringValue = @"";
    if (webView && shown == webView)
        [webView findString:@"" withConfiguration:[[[WKFindConfiguration alloc] init] autorelease]
           completionHandler:^(WKFindResult *) {}];
    [self layoutViews];
    if (hadKeyboard)
        [self.window makeFirstResponder:[self keyboardView]];
}

- (void)searchFieldEntered:(id)sender
{
    const BOOL backwards = (NSApp.currentEvent.modifierFlags & NSEventModifierFlagShift) != 0;
    [self searchBackwards:backwards];
}

- (BOOL)control:(NSControl *)control textView:(NSTextView *)fieldEditor doCommandBySelector:(SEL)command
{
    if (control == searchField && command == @selector(cancelOperation:)) {
        [self hideSearch];
        return YES;
    }
    return NO;
}

- (void)searchBackwards:(BOOL)backwards
{
    NSString *text = searchField.stringValue;
    if (text.length == 0) {
        searchStatus.stringValue = @"";
        return;
    }
    if (shown == pdfBox && pdfView.document) {
        const NSStringCompareOptions options = NSCaseInsensitiveSearch | (backwards ? NSBackwardsSearch : 0);
        PDFSelection *found = [pdfView.document findString:text fromSelection:pdfView.currentSelection withOptions:options];
        if (!found)   // round again from the other end
            found = [pdfView.document findString:text fromSelection:nil withOptions:options];
        if (found) {
            [pdfView setCurrentSelection:found animate:YES];
            [pdfView scrollSelectionToVisible:nil];
            searchStatus.stringValue = @"";
        } else {
            searchStatus.stringValue = @"Not found";
        }
    } else if (shown == webView && webView) {
        WKFindConfiguration *config = [[[WKFindConfiguration alloc] init] autorelease];
        config.backwards = backwards;
        config.wraps = YES;
        config.caseSensitive = NO;
        NSTextField *status = [searchStatus retain];
        [webView findString:text withConfiguration:config completionHandler:^(WKFindResult *result) {
            status.stringValue = result.matchFound ? @"" : @"Not found";
            [status release];
        }];
    }
}

// ---- keys, clicks and the pane's edge ------------------------------------

// Whether the window's keyboard is in this view.
- (BOOL)hasKeyboard
{
    NSResponder *responder = self.window.firstResponder;
    return responder == self || ([responder isKindOfClass:[NSView class]] && [(NSView *)responder isDescendantOf:self]);
}

// Whether it is in the file explorer.
- (BOOL)explorerHasKeyboard
{
    NSResponder *responder = self.window.firstResponder;
    return explorer && [responder isKindOfClass:[NSView class]] && [(NSView *)responder isDescendantOf:explorer];
}

// The explorer's edge dragged (CRTFileExplorerGrip): as wide as it can be
// and leave the file its room; the pane told once the drag is done.
- (void)resizeExplorerTo:(CGFloat)width done:(BOOL)done
{
    if (!explorer)
        return;
    const CGFloat most = std::min(ExplorerMaxWidth, NSWidth(self.bounds) - 1 - ExplorerContentMinWidth);
    explorerWidth = std::clamp(width, ExplorerMinWidth, std::max(ExplorerMinWidth, most));
    [self layoutViews];
    if (done && owner)
        owner->nativeExplorerResized(explorerWidth);
}

// The explorer shown (`on`) or hidden: at once, or, `animated`, sliding in
// from the pane's left edge or out to it in a little over a fifth of a
// second, easing in and out, the file narrowing or widening beside it, as a
// window's sidebar does; at once all the same while Reduce Motion is on or
// out of sight (inSight). Turned round while it slides, it slides back from where
// it is, in the time that way takes. It watches the disk from when it
// starts in to when it is all out (CRTFileExplorer.watching). A pane too
// narrow for it hides it at once (layoutViews).
//
// Driven by a display link of its own rather than the view's animator:
// measured, the animator dropped a value set with no duration, and a slide
// set after that one never moved.
- (void)showExplorer:(BOOL)on animated:(BOOL)animated
{
    explorerShown = on;
    if (on)
        explorer.watching = YES;
    // Its keyboard the file's as it starts out, not once it is out.
    if (!on && [self explorerHasKeyboard])
        [self.window makeFirstResponder:[self keyboardView]];
    const CGFloat to = on ? 1 : 0;
    const CFTimeInterval time = ExplorerSlideTime * std::fabs(to - explorerReveal);
    if (!animated || !inSight(self) || time <= 0 || reducesMotion()) {
        [self stopExplorerSlide];
        [self setExplorerReveal:to];
        if (!on)
            explorer.watching = NO;
        return;
    }
    // Timed from now, or, out of sight (a frozen pane's view is hidden),
    // from its first frame, which comes once it is in sight again.
    explorerSlideFrom = explorerReveal;
    explorerSlideStart = self.hiddenOrHasHiddenAncestor ? 0 : CACurrentMediaTime();
    explorerSlideTime = time;
    if (!explorerSlide) {
        explorerSlide = [[self displayLinkWithTarget:self selector:@selector(slideExplorer:)] retain];
        [explorerSlide addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
    }
}

// A frame of the slide: where it is on the ease-in-ease-out curve; once it
// is all in or out, done.
- (void)slideExplorer:(CADisplayLink *)link
{
    (void)link;
    const CGFloat to = explorerShown ? 1 : 0;
    if (explorerSlideStart <= 0)
        explorerSlideStart = CACurrentMediaTime();
    const double x = (CACurrentMediaTime() - explorerSlideStart) / explorerSlideTime;
    if (x < 1) {
        [self setExplorerReveal:explorerSlideFrom + (to - explorerSlideFrom) * easeInOut(x)];
        return;
    }
    [self stopExplorerSlide];
    [self setExplorerReveal:to];
    if (!explorerShown)
        explorer.watching = NO;
}

- (void)stopExplorerSlide
{
    [explorerSlide invalidate];
    [explorerSlide release];
    explorerSlide = nil;
}

- (void)setExplorerReveal:(CGFloat)reveal
{
    explorerReveal = std::clamp<CGFloat>(reveal, 0, 1);
    [self layoutViews];
}

// ---- the file explorer's asks (CRTFileExplorerOwner) ----------------------

- (void)explorer:(CRTFileExplorer *)sender openFile:(NSString *)path beside:(BOOL)beside
{
    if (owner)
        owner->nativeExplorerOpen(QString::fromNSString(path), beside);
}

- (void)explorerRootChanged:(CRTFileExplorer *)sender
{
    if (owner)
        owner->nativeExplorerRootChanged();
}

- (void)explorer:(CRTFileExplorer *)sender movedPath:(NSString *)from to:(NSString *)to
{
    if (owner)
        owner->nativeExplorerMoved(QString::fromNSString(from), QString::fromNSString(to));
}

- (QQuickItem *)gripItem
{
    return owner;
}

- (QVariantList)gripAreas
{
    return owner ? owner->optionGripAreas() : QVariantList();
}

- (BOOL)gripOffWindow
{
    return offWindow;
}

// The cursor of what is under the pointer again: a page's (the HTML
// preview), as CRTWebView's; the editor's I-beam over its text; else the
// arrow, until the content sets its own at the next move.
- (void)gripCursorBack:(NSPoint)point
{
    NSView *qtView = self.superview;
    if (shown == webView && webView
        && NSPointInRect([webView convertPoint:point fromView:qtView], webView.visibleRect)) {
        tellTrackingAreasOfPointer(webView);
        return;
    }
    const BOOL overText = shown == textScroll && textView
        && NSPointInRect([textView convertPoint:point fromView:qtView], textView.visibleRect);
    [(overText ? [NSCursor IBeamCursor] : [NSCursor arrowCursor]) set];
}

- (void)gripCursorSoon
{
    [grip cursorSoon];
}

// The keys of the editor and the viewers while they have the keyboard, ahead
// of the menu bar, which would otherwise take Command-C, -V, -F and the rest
// for the terminal (QNSView's performKeyEquivalent: hands no Command key to
// the views in it); and a click in the view, which makes the pane the
// focused one. The resize cursor over the pane's edge with Option held is
// the grip's (viewMovedToWindow). The handler does not retain the view,
// which removes it as it goes (tearDown).
- (void)viewDidMoveToWindow
{
    [super viewDidMoveToWindow];
    [grip viewMovedToWindow];
    // Out of a window, no frame comes for the explorer's slide, the
    // picture's zoom, the notice's slide or a flash: done at once.
    if (!self.window && explorerSlide)
        [self showExplorer:explorerShown animated:NO];
    if (!self.window && imageZoom)
        [self setImageMagnification:imageZoomTarget animated:NO];
    if (!self.window && noticeSlide)
        [self revealNotice:noticeShown animated:NO];
    if (!self.window && (flash || follow))
        [self endFlash];
    if (!self.window || monitor)
        return;
    __block CRTFilePaneHost *view = self;
    monitor = [[NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskKeyDown | NSEventMaskLeftMouseDown
                                                             | NSEventMaskRightMouseDown | NSEventMaskOtherMouseDown
                                                     handler:^NSEvent *(NSEvent *event) {
        if (event.type != NSEventTypeKeyDown)
            view->pressedHere = NO;
        if (!view->owner || event.window != view.window)
            return event;
        if (event.type == NSEventTypeKeyDown) {
            if (!view.hidden && !view->offWindow && [view hasKeyboard])
                [view personActs];
            return [view commandKey:event] ? nil : event;
        }
        [view noteClick:event];
        return event;
    }] retain];
}

- (BOOL)commandKey:(NSEvent *)event
{
    const NSEventModifierFlags flags = event.modifierFlags;
    if (!(flags & NSEventModifierFlagCommand) || (flags & NSEventModifierFlagControl))
        return NO;
    if (self.hidden || offWindow || ![self hasKeyboard])
        return NO;
    NSString *key = event.charactersIgnoringModifiers.lowercaseString;
    if (key.length != 1)
        return NO;
    return owner->handleCommandKey(QString::fromNSString(key), (flags & NSEventModifierFlagShift) != 0,
                                   (flags & NSEventModifierFlagOption) != 0);
}

- (void)noteClick:(NSEvent *)event
{
    if (self.hidden || offWindow || !self.superview || [grip isScenePress:event])
        return;
    const NSPoint point = [self.superview convertPoint:event.locationInWindow fromView:nil];
    if (![grip pointerOverView:point])
        return;
    pressedHere = YES;
    // Not a click in the notice bar: its Reload shows what changed, as a
    // change on disk with no edits here does.
    if (noticeBar.hidden || !NSPointInRect([noticeBar convertPoint:event.locationInWindow fromView:nil], noticeBar.bounds))
        [self personActs];
    owner->nativeClicked();
}

// As CRTWebView's: a press the scene takes comes to this view, to be handed
// on to Qt's, and not to the editor, which would start a selection or move
// the caret; while Option alone is held where the scene has it, nothing
// else is this view's but the events the views in it have whatever is held.
- (NSView *)hitTest:(NSPoint)point
{
    return [grip hitTest:[super hitTest:point] at:point];
}

- (void)mouseDown:(NSEvent *)event
{
    if (![grip handOnDown:event])
        [super mouseDown:event];
}

- (void)mouseDragged:(NSEvent *)event
{
    if (![grip handOnDragged:event])
        [super mouseDragged:event];
}

- (void)mouseUp:(NSEvent *)event
{
    if (![grip handOnUp:event])
        [super mouseUp:event];
}

// ---- files dropped on the pane --------------------------------------------

// What the drag over the pane carries, read once a drag (its sequence
// number): draggingUpdated: comes at every move of the pointer, and a drag
// from another app is read from the pasteboard server.
- (void)readDrag:(id<NSDraggingInfo>)info
{
    const NSInteger sequence = info.draggingSequenceNumber;
    if (dragSequence && sequence == dragSequence)
        return;
    dragSequence = sequence;
    NSPasteboard *pasteboard = info.draggingPasteboard;
    NSDictionary *fileURLsOnly = @{NSPasteboardURLReadingFileURLsOnlyKey: @YES};
    dragCarriesFiles = [pasteboard canReadObjectForClasses:@[[NSURL class]] options:fileURLsOnly];
    NSMutableArray<NSString *> *files = [NSMutableArray array];
    if (dragCarriesFiles) {
        for (NSURL *url in [pasteboard readObjectsForClasses:@[[NSURL class]] options:fileURLsOnly]) {
            NSNumber *directory = nil;
            [url getResourceValue:&directory forKey:NSURLIsDirectoryKey error:nil];
            if (!directory.boolValue && url.path.length)
                [files addObject:url.path];
        }
    }
    [dragFiles release];
    dragFiles = [files copy];
}

- (BOOL)carriesFiles:(id<NSDraggingInfo>)info
{
    [self readDrag:info];
    return dragCarriesFiles;
}

// A drag of files or folders over the pane: taken, and the pane outlined,
// while it has a file; refused for folders alone.
- (NSDragOperation)fileDragOver:(id<NSDraggingInfo>)info
{
    [self readDrag:info];
    const BOOL files = owner && dragFiles.count > 0;
    [self showDropOutline:files];
    return files ? NSDragOperationCopy : NSDragOperationNone;
}

- (void)fileDragGone
{
    [self showDropOutline:NO];
    dragSequence = 0;
}

// The drop: its first file opened in the pane, the others as files opened
// from outside are (FilePaneView::nativeDropped).
- (BOOL)takeFileDrag:(id<NSDraggingInfo>)info
{
    [self readDrag:info];
    NSArray<NSString *> *files = [[dragFiles retain] autorelease];
    [self fileDragGone];
    if (!owner || files.count == 0)
        return NO;
    QStringList paths;
    for (NSString *path in files)
        paths << QString::fromNSString(path);
    owner->nativeDropped(paths);
    return YES;
}

// Over the views in the pane, as the last of them; the text's color, a
// twelfth of it over the pane and all of it round it, with its corners.
// It fades in and out (at once with Reduce Motion).
- (void)showDropOutline:(BOOL)on
{
    if (!on) {
        if (!dropOutlineShown)
            return;
        dropOutlineShown = NO;
        const NSUInteger fade = ++dropOutlineFades;
        fadeView(dropOutline, 0, ^{
            if (dropOutlineFades == fade)
                dropOutline.hidden = YES;
        });
        return;
    }
    if (!dropOutline) {
        dropOutline = [[CRTFileDropOutline alloc] initWithFrame:self.bounds];
        dropOutline.wantsLayer = YES;
        dropOutline.autoresizingMask = NSViewWidthSizable | NSViewHeightSizable;
        dropOutline.layer.borderWidth = 2;
    }
    NSColor *tint = nsColor(dropTint.isValid() ? dropTint : QColor(Qt::white));
    dropOutline.frame = self.bounds;
    dropOutline.layer.cornerRadius = self.layer.cornerRadius;
    dropOutline.layer.borderColor = tint.CGColor;
    dropOutline.layer.backgroundColor = [tint colorWithAlphaComponent:0.12].CGColor;
    if (self.subviews.lastObject != dropOutline)
        [self addSubview:dropOutline positioned:NSWindowAbove relativeTo:nil];
    if (dropOutlineShown)
        return;
    dropOutlineShown = YES;
    ++dropOutlineFades;
    if (dropOutline.hidden) {
        dropOutline.alphaValue = 0;
        dropOutline.hidden = NO;
    }
    fadeView(dropOutline, 1, nil);
}

// The pane's own, for a drag over what has none: the status bar, a notice,
// a message, a Quick Look preview.
- (NSDragOperation)draggingEntered:(id<NSDraggingInfo>)info
{
    return [self carriesFiles:info] ? [self fileDragOver:info] : NSDragOperationNone;
}

- (NSDragOperation)draggingUpdated:(id<NSDraggingInfo>)info
{
    return [self carriesFiles:info] ? [self fileDragOver:info] : NSDragOperationNone;
}

- (void)draggingExited:(id<NSDraggingInfo>)info
{
    [self fileDragGone];
}

- (BOOL)prepareForDragOperation:(id<NSDraggingInfo>)info
{
    return [self carriesFiles:info];
}

- (BOOL)performDragOperation:(id<NSDraggingInfo>)info
{
    return [self takeFileDrag:info];
}

- (void)draggingEnded:(id<NSDraggingInfo>)info
{
    [self fileDragGone];
}
@end

// ---- FilePaneView ---------------------------------------------------------------------

// The status bar's names and menus.
namespace {

// The languages the status bar's menu offers, Plain Text first, then by name.
const QList<QPair<QString, QString>> &languageNames()
{
    static const QList<QPair<QString, QString>> names = [] {
        QList<QPair<QString, QString>> list = {
            {QStringLiteral("ada"), QStringLiteral("Ada")},
            {QStringLiteral("asm"), QStringLiteral("Assembly")},
            {QStringLiteral("awk"), QStringLiteral("Awk")},
            {QStringLiteral("batch"), QStringLiteral("Batch")},
            {QStringLiteral("c"), QStringLiteral("C")},
            {QStringLiteral("cmake"), QStringLiteral("CMake")},
            {QStringLiteral("cobol"), QStringLiteral("COBOL")},
            {QStringLiteral("cpp"), QStringLiteral("C++")},
            {QStringLiteral("csharp"), QStringLiteral("C#")},
            {QStringLiteral("css"), QStringLiteral("CSS")},
            {QStringLiteral("dart"), QStringLiteral("Dart")},
            {QStringLiteral("dockerfile"), QStringLiteral("Dockerfile")},
            {QStringLiteral("elixir"), QStringLiteral("Elixir")},
            {QStringLiteral("env"), QStringLiteral("Environment (.env)")},
            {QStringLiteral("erlang"), QStringLiteral("Erlang")},
            {QStringLiteral("fsharp"), QStringLiteral("F#")},
            {QStringLiteral("fortran"), QStringLiteral("Fortran")},
            {QStringLiteral("fortran-fixed"), QStringLiteral("Fortran (Fixed Form)")},
            {QStringLiteral("glsl"), QStringLiteral("GLSL")},
            {QStringLiteral("go"), QStringLiteral("Go")},
            {QStringLiteral("groovy"), QStringLiteral("Groovy")},
            {QStringLiteral("haskell"), QStringLiteral("Haskell")},
            {QStringLiteral("html"), QStringLiteral("HTML")},
            {QStringLiteral("ini"), QStringLiteral("INI")},
            {QStringLiteral("java"), QStringLiteral("Java")},
            {QStringLiteral("js"), QStringLiteral("JavaScript")},
            {QStringLiteral("json"), QStringLiteral("JSON")},
            {QStringLiteral("jsx"), QStringLiteral("JSX")},
            {QStringLiteral("julia"), QStringLiteral("Julia")},
            {QStringLiteral("kotlin"), QStringLiteral("Kotlin")},
            {QStringLiteral("lisp"), QStringLiteral("Lisp")},
            {QStringLiteral("lua"), QStringLiteral("Lua")},
            {QStringLiteral("make"), QStringLiteral("Makefile")},
            {QStringLiteral("markdown"), QStringLiteral("Markdown")},
            {QStringLiteral("matlab"), QStringLiteral("MATLAB")},
            {QStringLiteral("nim"), QStringLiteral("Nim")},
            {QStringLiteral("objc"), QStringLiteral("Objective-C")},
            {QStringLiteral("objcpp"), QStringLiteral("Objective-C++")},
            {QStringLiteral("pascal"), QStringLiteral("Pascal")},
            {QStringLiteral("perl"), QStringLiteral("Perl")},
            {QStringLiteral("powershell"), QStringLiteral("PowerShell")},
            {QStringLiteral("prolog"), QStringLiteral("Prolog")},
            {QStringLiteral("proto"), QStringLiteral("Protocol Buffers")},
            {QStringLiteral("python"), QStringLiteral("Python")},
            {QStringLiteral("qml"), QStringLiteral("QML")},
            {QStringLiteral("r"), QStringLiteral("R")},
            {QStringLiteral("ruby"), QStringLiteral("Ruby")},
            {QStringLiteral("rust"), QStringLiteral("Rust")},
            {QStringLiteral("scala"), QStringLiteral("Scala")},
            {QStringLiteral("scss"), QStringLiteral("SCSS")},
            {QStringLiteral("shell"), QStringLiteral("Shell")},
            {QStringLiteral("sln"), QStringLiteral("Visual Studio Solution")},
            {QStringLiteral("smalltalk"), QStringLiteral("Smalltalk")},
            {QStringLiteral("sql"), QStringLiteral("SQL")},
            {QStringLiteral("swift"), QStringLiteral("Swift")},
            {QStringLiteral("tcl"), QStringLiteral("Tcl")},
            {QStringLiteral("toml"), QStringLiteral("TOML")},
            {QStringLiteral("tsx"), QStringLiteral("TSX")},
            {QStringLiteral("typescript"), QStringLiteral("TypeScript")},
            {QStringLiteral("vb"), QStringLiteral("Visual Basic")},
            {QStringLiteral("verilog"), QStringLiteral("Verilog")},
            {QStringLiteral("vhdl"), QStringLiteral("VHDL")},
            {QStringLiteral("xml"), QStringLiteral("XML")},
            {QStringLiteral("yaml"), QStringLiteral("YAML")},
            {QStringLiteral("zig"), QStringLiteral("Zig")},
        };
        std::sort(list.begin(), list.end(), [](const auto &a, const auto &b) {
            return QString::compare(a.second, b.second, Qt::CaseInsensitive) < 0;
        });
        list.prepend({QStringLiteral("plain"), QStringLiteral("Plain Text")});
        return list;
    }();
    return names;
}

QString languageName(const QString &language)
{
    for (const auto &name : languageNames()) {
        if (name.first == language)
            return name.second;
    }
    return language;
}

// The language chosen in a status bar for a file, by its path: kept while
// the app runs, for the file's next pane or reload; not saved.
QHash<QString, QString> &chosenLanguages()
{
    static QHash<QString, QString> chosen;
    return chosen;
}

// Each file's zoom, for when it opens again, after a relaunch too: a PDF's
// scale factor (pdf), a picture's magnification, 0 for fitted (image). Kept
// in QSettings under ZoomSetting, newest first, ZoomKept files at most, by
// the file's standardized path. A file at the zoom it opens with when none
// is kept has none (rememberZoom). The text's is one for every file
// (sharedTextZoom).
struct KeptZoom
{
    QString path;
    QString kind;
    double zoom;
};
constexpr int ZoomKept = 200;
const char *const ZoomSetting = "filePanes/zoom";

QList<KeptZoom> &keptZooms()
{
    static QList<KeptZoom> kept = [] {
        QList<KeptZoom> out;
        const QVariantList saved = QSettings().value(QLatin1String(ZoomSetting)).toList();
        for (const QVariant &v : saved) {
            const QVariantMap m = v.toMap();
            const QString path = m.value(QStringLiteral("path")).toString();
            const QString kind = m.value(QStringLiteral("kind")).toString();
            bool ok = false;
            const double zoom = m.value(QStringLiteral("zoom")).toDouble(&ok);
            const bool knownKind = kind == QLatin1String("pdf") || kind == QLatin1String("image");
            if (path.isEmpty() || !knownKind || !ok || !std::isfinite(zoom) || out.size() >= ZoomKept)
                continue;
            out << KeptZoom{path, kind, zoom};
        }
        return out;
    }();
    return kept;
}

void saveKeptZooms()
{
    QVariantList list;
    for (const KeptZoom &k : keptZooms())
        list << QVariantMap{{QStringLiteral("path"), k.path}, {QStringLiteral("kind"), k.kind},
                            {QStringLiteral("zoom"), k.zoom}};
    QSettings().setValue(QLatin1String(ZoomSetting), list);
}

QString zoomPath(const QString &path)
{
    return QString::fromNSString(path.toNSString().stringByStandardizingPath);
}

// The zoom kept for file `path` shown as `kind`, if any. Found, it is the
// newest again: the files opened most stay.
std::optional<double> keptZoom(const QString &path, const QString &kind)
{
    if (path.isEmpty())
        return std::nullopt;
    const QString key = zoomPath(path);
    QList<KeptZoom> &kept = keptZooms();
    for (qsizetype i = 0; i < kept.size(); ++i) {
        if (kept[i].path != key)
            continue;
        if (kept[i].kind != kind)
            return std::nullopt;
        const double zoom = kept[i].zoom;
        if (i > 0) {
            kept.move(i, 0);
            saveKeptZooms();
        }
        return zoom;
    }
    return std::nullopt;
}

// `zoom` kept for file `path` shown as `kind`, newest; none kept for it when
// `zoom` is not given. Saved only when that changes what is kept.
void keepZoom(const QString &path, const QString &kind, std::optional<double> zoom)
{
    if (path.isEmpty())
        return;
    const QString key = zoomPath(path);
    QList<KeptZoom> &kept = keptZooms();
    qsizetype at = -1;
    for (qsizetype i = 0; i < kept.size(); ++i)
        if (kept[i].path == key) at = i;
    if (at < 0 && !zoom)
        return;
    if (at == 0 && zoom && kept[0].kind == kind && std::abs(kept[0].zoom - *zoom) < 1e-4)
        return;
    if (at >= 0)
        kept.removeAt(at);
    if (zoom) {
        kept.prepend(KeptZoom{key, kind, *zoom});
        while (kept.size() > ZoomKept)
            kept.removeLast();
    }
    saveKeptZooms();
}

// The editor's zoom, in steps of 10% from the profile's font size, the same
// for every text file, in every pane, after a relaunch too (TextZoomSetting).
constexpr int TextZoomMin = -6;
constexpr int TextZoomMax = 14;
const char *const TextZoomSetting = "filePanes/textZoom";

int &sharedTextZoom()
{
    static int steps = qBound(TextZoomMin, QSettings().value(QLatin1String(TextZoomSetting)).toInt(), TextZoomMax);
    return steps;
}

// The file panes there are, for the editor's zoom changed in one of them,
// and a file renamed in one's explorer.
QSet<FilePaneView *> &filePaneViews()
{
    static QSet<FilePaneView *> views;
    return views;
}

// The folder a file explorer was last at, in any pane: where one shown on a
// new file starts.
const char *const ExplorerRootSetting = "filePanes/explorerRoot";

// `path` as the person is shown it, their home folder as ~.
QString shownPath(const QString &path)
{
    const QString home = QDir::homePath();
    return path.startsWith(home + QLatin1Char('/')) ? QLatin1Char('~') + path.mid(home.size()) : path;
}

// Where `path` is, the symbolic links on the way followed; for what is not
// there, where the folder it would be in is, and the rest of it.
QString realPath(const QString &path)
{
    @autoreleasepool {
        return QString::fromNSString([CRTFileExplorer canonicalPath:path.toNSString()]);
    }
}

// Whether a symbolic link leads `path` to `real`, its realPath. Told from the
// two alone, as FileSave::check_links tells it from the disk, which can change
// before it is looked at again: /tmp, /var and /etc, which macOS makes links, are
// none here either, nor is a name in another case or with its accents written
// otherwise.
bool isLinked(const QString &path, const QString &real)
{
    @autoreleasepool {
        NSString *there = real.toNSString(), *said = path.toNSString();
        return [there caseInsensitiveCompare:said] != NSOrderedSame
            && [there caseInsensitiveCompare:[@"/private" stringByAppendingString:said]] != NSOrderedSame;
    }
}

QString encodingName(unsigned long encoding, bool bom)
{
    switch (encoding) {
    case NSUTF8StringEncoding:
        return bom ? FilePaneView::tr("UTF-8 with BOM") : QStringLiteral("UTF-8");
    case NSUTF16LittleEndianStringEncoding:
        return QStringLiteral("UTF-16 LE");
    case NSUTF16BigEndianStringEncoding:
        return QStringLiteral("UTF-16 BE");
    case NSUTF32LittleEndianStringEncoding:
        return QStringLiteral("UTF-32 LE");
    case NSUTF32BigEndianStringEncoding:
        return QStringLiteral("UTF-32 BE");
    case NSWindowsCP1252StringEncoding:
        return FilePaneView::tr("Windows Latin 1");
    default:
        return FilePaneView::tr("ISO Latin 1");
    }
}

QString endingName(const QString &ending)
{
    return ending == QLatin1String("\r\n") ? QStringLiteral("CRLF")
        : ending == QLatin1String("\r")    ? QStringLiteral("CR")
                                           : QStringLiteral("LF");
}

// The encodings the status bar's menu offers: its value, the encoding, and
// whether the file starts with a byte order mark.
struct EncodingChoice
{
    const char *value;
    unsigned long encoding;
    bool bom;
};
const EncodingChoice encodingChoices[] = {
    {"utf8", NSUTF8StringEncoding, false},
    {"utf8bom", NSUTF8StringEncoding, true},
    {"utf16le", NSUTF16LittleEndianStringEncoding, true},
    {"utf16be", NSUTF16BigEndianStringEncoding, true},
    {"utf32le", NSUTF32LittleEndianStringEncoding, true},
    {"utf32be", NSUTF32BigEndianStringEncoding, true},
    {"cp1252", NSWindowsCP1252StringEncoding, false},
    {"latin1", NSISOLatin1StringEncoding, false},
};

// Characters and words are counted at once in a text or selection up to
// this long, else off the main thread (the text) or told in UTF-16 units
// (a selection).
constexpr NSUInteger CountNowLimit = 200000;
// The text's, in the background, once the edits have paused this long (ms).
constexpr int CountPause = 400;

} // namespace

FilePaneView::FilePaneView(QQuickItem *parent)
    : QQuickItem(parent)
    , m_renderedGeneration(std::make_shared<std::atomic<quint64>>(0))
{
    setFlag(ItemHasContents, true);
    filePaneViews().insert(this);
    @autoreleasepool {
        m_host = [[CRTFilePaneHost alloc] initWithOwner:this];
        // Shown once it is placed over the item in a window.
        m_host.hidden = YES;
    }
    m_diskTimer = new QTimer(this);
    m_diskTimer->setSingleShot(true);
    connect(m_diskTimer, &QTimer::timeout, this, &FilePaneView::checkDisk);
    m_countTimer = new QTimer(this);
    m_countTimer->setSingleShot(true);
    connect(m_countTimer, &QTimer::timeout, this, &FilePaneView::showCounts);
    m_zoomTimer = new QTimer(this);
    m_zoomTimer->setSingleShot(true);
    m_zoomTimer->setInterval(400);
    connect(m_zoomTimer, &QTimer::timeout, this, &FilePaneView::rememberZoom);
    connect(this, &FilePaneView::pathChanged, this, &FilePaneView::syncExplorerSoon);
    // A background that follows macOS's appearance ("auto") changes with it.
    connect(QGuiApplication::styleHints(), &QStyleHints::colorSchemeChanged, this, [this] {
        if (!m_tearingDown && backgroundChoice() == QLatin1String("auto")) {
            applyAppearance();
            emit appearanceChanged();
        }
    });
    applyAppearance();
}

FilePaneView::~FilePaneView()
{
    filePaneViews().remove(this);
    @autoreleasepool {
        if (m_zoomTimer->isActive())
            rememberZoom();
        m_tearingDown = true;
        // The frameSwapped connection has the window as its context, so it
        // outlives this item unless it is cut here.
        for (const auto &c : std::as_const(m_windowConnections))
            disconnect(c);
        for (const auto &c : std::as_const(m_ancestorConnections))
            disconnect(c);
        unwatch();
        releaseKeyboard();   // else the window itself is left with the keyboard
        [m_host tearDown];
        [m_host removeFromSuperview];
        [m_host release];
        m_host = nil;
    }
}

QString FilePaneView::title() const
{
    return m_path.isEmpty() ? tr("Untitled") : QFileInfo(m_path).fileName();
}

bool FilePaneView::editable() const
{
    return m_kind == QLatin1String("text") && !m_readOnly;
}

// ---- appearance ---------------------------------------------------------------

void FilePaneView::setWordWrap(bool on)
{
    m_wordWrapSet = true;
    if (m_wordWrap == on)
        return;
    m_wordWrap = on;
    applyAppearance();
    emit wordWrapChanged();
}

void FilePaneView::setLineNumbers(bool on)
{
    if (m_lineNumbers == on)
        return;
    m_lineNumbers = on;
    applyAppearance();
    emit lineNumbersChanged();
}

void FilePaneView::setFontFamily(const QString &family)
{
    if (m_fontFamily == family)
        return;
    m_fontFamily = family;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setFontSource(const QString &source)
{
    if (m_fontSource == source)
        return;
    m_fontSource = source;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setFontSize(qreal size)
{
    if (qIsNaN(size) || size <= 0 || qFuzzyCompare(size, m_fontSize))
        return;
    m_fontSize = size;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setTextColor(const QColor &color)
{
    if (!color.isValid() || color == m_textColor)
        return;
    m_textColor = color;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setBackgroundColor(const QColor &color)
{
    if (!color.isValid() || color == m_backgroundColor)
        return;
    m_backgroundColor = color;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setGroupThemes(const QVariantMap &themes)
{
    if (themes == m_groupThemes)
        return;
    m_groupThemes = themes;
    applyAppearance();
    updateStatus();
    emit appearanceChanged();
}

void FilePaneView::setGroupBackgrounds(const QVariantMap &backgrounds)
{
    if (backgrounds == m_groupBackgrounds)
        return;
    m_groupBackgrounds = backgrounds;
    applyAppearance();
    emit appearanceChanged();
}

void FilePaneView::setGroupCustomBackgrounds(const QVariantMap &colors)
{
    if (colors == m_groupCustomBackgrounds)
        return;
    m_groupCustomBackgrounds = colors;
    applyAppearance();
    emit appearanceChanged();
}

// The theme of the text's colors: the file's, else its group's (by its
// language: a language chosen in the status bar brings its group's), else
// the profile's.
QString FilePaneView::themeChoice() const
{
    if (!m_fileTheme.isEmpty())
        return m_fileTheme;
    const QString group = colorGroupOf(m_language);
    const QString theme = group.isEmpty() ? QString() : m_groupThemes.value(group).toString();
    return theme.isEmpty() ? QStringLiteral("profile") : QLatin1String(colorTheme(theme).id);
}

static bool isBackgroundChoice(const QString &choice)
{
    return choice == QLatin1String("profile") || choice == QLatin1String("dark") || choice == QLatin1String("light")
           || choice == QLatin1String("auto") || choice == QLatin1String("custom");
}

QString FilePaneView::backgroundChoice() const
{
    QString choice = m_fileBackground;
    if (choice.isEmpty()) {
        const QString group = colorGroupOf(m_language);
        if (!group.isEmpty())
            choice = m_groupBackgrounds.value(group).toString();
    }
    return isBackgroundChoice(choice) ? choice : QStringLiteral("profile");
}

void FilePaneView::setBackgroundChoice(const QString &choice)
{
    if (!isBackgroundChoice(choice) || choice == m_fileBackground)
        return;
    m_fileBackground = choice;
    keepChosenColors();
    applyAppearance();
    emit appearanceChanged();
}

QColor FilePaneView::customBackground() const
{
    if (m_fileCustomBackground.isValid())
        return m_fileCustomBackground;
    const QString group = colorGroupOf(m_language);
    const QColor color(group.isEmpty() ? QString() : m_groupCustomBackgrounds.value(group).toString());
    return color.isValid() ? color : m_backgroundColor;
}

void FilePaneView::setCustomBackground(const QColor &color)
{
    if (!color.isValid())
        return;
    QColor opaque = color.toRgb();
    opaque.setAlpha(255);
    if (opaque == m_fileCustomBackground && m_fileBackground == QLatin1String("custom"))
        return;
    m_fileCustomBackground = opaque;
    m_fileBackground = QStringLiteral("custom");
    keepChosenColors();
    applyAppearance();
    emit appearanceChanged();
}

// The file's own choices, for its next pane or reload (chosenColors).
void FilePaneView::keepChosenColors()
{
    if (m_path.isEmpty())
        return;
    if (m_fileTheme.isEmpty() && m_fileBackground.isEmpty() && !m_fileCustomBackground.isValid())
        chosenColors().remove(m_path);
    else
        chosenColors().insert(m_path, FileColors{m_fileTheme, m_fileBackground, m_fileCustomBackground});
}

// The colors the editor is drawn in, from the theme and the background
// chosen and the profile's: the background first, then the theme's variant
// for it (lightText), each color readable on it (readable). The profile's
// own text on its own background stays as the profile has it. What is not
// text (a PDF, a picture, a page) has the profile's.
void FilePaneView::resolveColors()
{
    const bool text = m_kind == QLatin1String("text") || m_kind.isEmpty();
    const ColorTheme &theme = colorTheme(text ? themeChoice() : QStringLiteral("profile"));
    const QString choice = text ? backgroundChoice() : QStringLiteral("profile");
    QColor background = m_backgroundColor.toRgb();
    if (choice == QLatin1String("dark")) {
        background = QColor(QLatin1String(theme.dark.background));
    } else if (choice == QLatin1String("light")) {
        background = QColor(QLatin1String(theme.light.background));
    } else if (choice == QLatin1String("auto")) {
        const bool dark = QGuiApplication::styleHints()->colorScheme() == Qt::ColorScheme::Dark;
        background = QColor(QLatin1String((dark ? theme.dark : theme.light).background));
    } else if (choice == QLatin1String("custom")) {
        background = customBackground().toRgb();
    }
    background.setAlpha(255);
    const ThemeVariant &variant = lightText(background) ? theme.dark : theme.light;
    QColor fg = variant.text ? QColor(QLatin1String(variant.text)) : m_textColor.toRgb();
    const bool profilePair = !variant.text && choice == QLatin1String("profile");
    if (!profilePair)
        fg = readable(fg, background, 4.5);
    m_editorBackground = background;
    m_editorText = fg;
    m_styleColors.resize(StyleCount);
    for (int s = 0; s < StyleCount; ++s)
        m_styleColors[s] = variant.styles[s] ? readable(QColor(QLatin1String(variant.styles[s])), background, 4.5)
                                              : QColor();
    m_selectionColor = variant.selection ? CodeHighlighter::mix(background, QColor(QLatin1String(variant.selection)), 0.75)
                                          : CodeHighlighter::mix(background, fg, 0.3);
    m_caretColor = fg;
    m_lineNumberColor = CodeHighlighter::mix(background, fg, variant.text ? 0.55 : 0.45);
    if (!profilePair)
        m_lineNumberColor = readable(m_lineNumberColor, background, 3.0);
}

void FilePaneView::setCornerRadius(qreal radius)
{
    if (qIsNaN(radius))
        return;
    radius = qMax<qreal>(0.0, radius);
    if (qFuzzyCompare(1.0 + radius, 1.0 + m_cornerRadius))
        return;
    m_cornerRadius = radius;
    @autoreleasepool {
        m_host.layer.cornerRadius = CGFloat(radius);
        m_host.layer.masksToBounds = radius > 0;
    }
    emit cornerRadiusChanged();
}

void FilePaneView::setSidebarShown(bool on)
{
    if (m_sidebarShown == on)
        return;
    m_sidebarShown = on;
    @autoreleasepool {
        m_host->sidebarShown = on;
        [m_host layoutViews];
    }
    emit sidebarShownChanged();
}

// ---- the file explorer ---------------------------------------------------------

// The explorer in the colors of the text (resolveColors): its background a
// shade off the file's, the selection the editor's.
static void styleExplorer(CRTFilePaneHost *h, const QColor &text, const QColor &background, const QColor &selection)
{
    if (!h->explorer)
        return;
    const QColor tree = CodeHighlighter::mix(background, text, 0.04);
    [h->explorer setText:nsColor(text)
              background:nsColor(tree)
                    rule:nsColor(CodeHighlighter::mix(background, text, 0.15))
               selection:nsColor(CodeHighlighter::mix(tree, text, 0.12))
         activeSelection:nsColor(selection)];
}

void FilePaneView::setExplorerShown(bool on)
{
    showExplorer(on, false);
}

void FilePaneView::toggleExplorer()
{
    showExplorer(!m_explorerShown, true);
}

void FilePaneView::showExplorer(bool on, bool animated)
{
    if (m_explorerShown == on || m_tearingDown)
        return;
    m_explorerShown = on;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (on && !h->explorer) {
            h->explorer = [[CRTFileExplorer alloc] initWithFrame:NSMakeRect(0, 0, m_explorerWidth, 100)];
            h->explorer.owner = h;
            // It slides in this (layoutViews), which a pane's corners left
            // square would not cut: nothing of it beside the pane.
            h->explorerClip = [[NSView alloc] initWithFrame:NSZeroRect];
            h->explorerClip.wantsLayer = YES;
            h->explorerClip.clipsToBounds = YES;
            h->explorerClip.layer.masksToBounds = YES;
            [h->explorerClip addSubview:h->explorer];
            h->explorerGrip = [[CRTFileExplorerGrip alloc] initWithFrame:NSZeroRect];
            h->explorerGrip->host = h;
            // Over the file and its bars, which come in under the notice
            // (showContent).
            [h addSubview:h->explorerClip];
            [h addSubview:h->explorerGrip];
            styleExplorer(h, m_editorText, m_editorBackground, m_selectionColor);
        }
        [h showExplorer:on animated:animated];
    }
    if (on)
        syncExplorerSoon();
    emit explorerChanged();
}

void FilePaneView::setExplorerWidth(qreal width)
{
    if (!std::isfinite(width))
        return;
    width = std::clamp<qreal>(width, ExplorerMinWidth, ExplorerMaxWidth);
    if (qFuzzyCompare(m_explorerWidth, width))
        return;
    m_explorerWidth = width;
    @autoreleasepool {
        m_host->explorerWidth = CGFloat(width);
        [m_host layoutViews];
    }
    emit explorerChanged();
}

// Taken as it is: a folder gone since, or a file shown that is not in it,
// is seen to when the explorer shows (syncExplorer).
void FilePaneView::setExplorerRoot(const QString &root)
{
    if (m_explorerRoot == root || m_tearingDown)
        return;
    m_explorerRoot = root;
    @autoreleasepool {
        if (CRTFileExplorer *explorer = m_host->explorer) {
            explorer.root = root.toNSString();
            [explorer revealPath:m_path.isEmpty() ? nil : m_path.toNSString()];
            if (explorer.root.length)
                m_explorerRoot = QString::fromNSString(explorer.root);
        }
    }
    emit explorerChanged();
}

// Coalesced and queued: a restored pane's properties (its createObject's)
// and its file come one after the other.
void FilePaneView::syncExplorerSoon()
{
    if (m_explorerSyncPending || m_tearingDown || !m_explorerShown)
        return;
    m_explorerSyncPending = true;
    QMetaObject::invokeMethod(this, &FilePaneView::syncExplorer, Qt::QueuedConnection);
}

void FilePaneView::syncExplorer()
{
    m_explorerSyncPending = false;
    @autoreleasepool {
        CRTFileExplorer *explorer = m_host ? m_host->explorer : nil;
        if (m_tearingDown || !m_explorerShown || !explorer)
            return;
        NSString *file = m_path.isEmpty() ? nil : m_realPath.toNSString();
        if (!explorer.root.length) {
            // The folder it was at (a restored pane's) while it holds the
            // file; with no file, that one, else the last any explorer was
            // at, else home. The file's folder otherwise, below.
            explorer.root = m_explorerRoot.toNSString();
            if (!file && !explorer.root.length)
                explorer.root = QSettings().value(QLatin1String(ExplorerRootSetting)).toString().toNSString();
            if (!file && !explorer.root.length)
                explorer.root = QDir::homePath().toNSString();
        }
        if (file && ![explorer containsPath:file])
            explorer.root = file.stringByDeletingLastPathComponent;
        [explorer revealPath:file];
        const QString root = QString::fromNSString(explorer.root);
        if (!root.isEmpty() && root != m_explorerRoot) {
            m_explorerRoot = root;
            QSettings().setValue(QLatin1String(ExplorerRootSetting), root);
            emit explorerChanged();
        }
    }
}

void FilePaneView::nativeExplorerOpen(const QString &path, bool beside)
{
    if (m_tearingDown || path.isEmpty())
        return;
    // From the event loop: not inside the click, which an alert would hold.
    QPointer<FilePaneView> self(this);
    QMetaObject::invokeMethod(this, [self, path, beside] {
        if (!self || self->m_tearingDown)
            return;
        if (beside) {
            emit self->openBeside(path);
            return;
        }
        if (self->m_realPath == path && realPath(path) == path)
            return;   // the file shown, no link put in its place since
        // Save, Don't Save or Cancel first, as for Open; cancelled, the file
        // shown is selected again.
        const int answer = self->askToSave();
        if (!self || self->m_tearingDown)
            return;
        if (answer >= 0)
            self->openForPerson(path);
        else
            self->syncExplorer();
    }, Qt::QueuedConnection);
}

// Another folder chosen at its top: kept, though the file shown is not in
// it, until another file is shown.
void FilePaneView::nativeExplorerRootChanged()
{
    if (m_tearingDown)
        return;
    @autoreleasepool {
        CRTFileExplorer *explorer = m_host->explorer;
        const QString root = QString::fromNSString(explorer.root);
        [explorer revealPath:m_path.isEmpty() ? nil : m_path.toNSString()];
        if (root.isEmpty() || root == m_explorerRoot)
            return;
        m_explorerRoot = root;
        QSettings().setValue(QLatin1String(ExplorerRootSetting), root);
    }
    emit explorerChanged();
}

void FilePaneView::nativeExplorerResized(qreal width)
{
    if (m_tearingDown || qFuzzyCompare(m_explorerWidth, width))
        return;
    m_explorerWidth = width;
    emit explorerChanged();
}

// In every file pane: another may show the file, or one in the folder.
void FilePaneView::nativeExplorerMoved(const QString &from, const QString &to)
{
    if (m_tearingDown)
        return;
    const QList<FilePaneView *> views = filePaneViews().values();
    for (const QPointer<FilePaneView> view : views)
        if (view && !view->m_tearingDown)
            view->followMove(from, to);
}

void FilePaneView::followMove(const QString &from, const QString &to)
{
    const auto moved = [&](const QString &path) {
        return path == from || path.startsWith(from + QLatin1Char('/')) ? to + path.mid(from.size()) : path;
    };
    const QString current = realPath(m_path), target = moved(current);
    // Where it is need not have moved with its path: a link to it was renamed.
    if (target != current && !isElsewhere(current))
        takePath(target, moved(m_realPath));
}

// The language, unless one was chosen in the status bar, which stays the
// text's, and whether there is a preview go by the file's name and what it
// holds, as when it is opened (detect): found again for another name, not
// for the same one in another folder.
void FilePaneView::takePath(const QString &path, const QString &real)
{
    const bool renamed = QFileInfo(path).fileName() != QFileInfo(m_path).fileName();
    const QString languageBefore = m_language;
    const bool couldPreview = m_canPreview;
    if (m_textLoadedFor == m_path)
        m_textLoadedFor = path;
    m_path = path;
    m_realPath = real;
    if (m_languageChosen)
        chosenLanguages().insert(path, m_language);
    if (renamed && (m_kind == QLatin1String("text") || m_kind == QLatin1String("web"))) {
        @autoreleasepool {
            const Detected d = detect(path, real);
            if (!m_languageChosen && !d.language.isEmpty())
                m_language = d.language;
            if (m_kind == QLatin1String("web") && !d.canPreview)
                setPreviewShown(false);   // a page no longer: its text, while it can still be turned to
            if (m_kind == QLatin1String("text")) {
                m_canPreview = d.canPreview;
                m_previewShown = false;
            }
        }
    }
    emit pathChanged();
    if (m_language != languageBefore || m_canPreview != couldPreview)
        emit kindChanged();
    rememberDiskState();
    watch();
    if (m_notice == Notice::Deleted)
        clearNotice();
    rememberZoom();   // kept for the new path too
    keepChosenColors();
    applyAppearance();   // the new language may be another group's
    highlightSoon();
    updateStatus();
    if (m_language != languageBefore)
        emit appearanceChanged();   // backgroundChoice, from the language's group
    // A preview reads the file again by the address it was given (reloadShown).
    @autoreleasepool {
        NSURL *url = [NSURL fileURLWithPath:path.toNSString()];
        if (m_kind == QLatin1String("web"))
            [m_host showWeb:url];
        else if (m_kind == QLatin1String("quicklook"))
            [m_host showQuickLook:url];
    }
}

// The profile's font and the colors chosen (resolveColors) on everything
// shown, and the text's wrap, line numbers and syntax colors, unless `text`
// is false: a text going behind its page keeps its look, and its place, which
// laying it out again would lose.
void FilePaneView::applyAppearance(bool text)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (!h)
            return;
        resolveColors();
        const bool dark = lightText(m_editorBackground);
        h.appearance = [NSAppearance appearanceNamed:dark ? NSAppearanceNameDarkAqua : NSAppearanceNameAqua];
        NSColor *fg = nsColor(m_editorText);
        NSColor *bg = nsColor(m_editorBackground);
        h.layer.backgroundColor = bg.CGColor;
        h->dropTint = m_editorText;
        h->noticeTint = CodeHighlighter::mix(m_editorBackground, dark ? QColor(255, 196, 0) : QColor(255, 170, 0), dark ? 0.22 : 0.3);
        h->noticeBar.layer.backgroundColor = nsColor(h->noticeTint).CGColor;
        h->noticeLabel.textColor = fg;
        h->searchBar.wantsLayer = YES;
        h->searchBar.layer.backgroundColor = nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.08)).CGColor;
        if (h->messageLabel)
            h->messageLabel.textColor = fg;
        if (h->pdfView)
            h->pdfView.backgroundColor = nsColor(CodeHighlighter::mix(m_editorBackground, QColor(Qt::black), dark ? 0.3 : 0.1));
        if (h->thumbnails)
            h->thumbnails.backgroundColor = nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.06));
        if (h->imageScroll)
            h->imageScroll.backgroundColor = bg;
        // The status bar: the profile's font, smaller and not zoomed with
        // the text, and its colors.
        const CGFloat statusSize = CGFloat(std::clamp<qreal>(m_fontSize * 0.85, 10, 13));
        NSFont *statusFont = makeFont(m_fontFamily, m_fontSource, statusSize);
        [h->statusFont release];
        h->statusFont = [statusFont retain];
        [h->statusColor release];
        h->statusColor = [nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.75)) retain];
        h->statusBarHeight = std::max<CGFloat>(
            20, std::ceil(statusFont.ascender - statusFont.descender + statusFont.leading) + 8);
        h->statusBar.layer.backgroundColor = nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.05)).CGColor;
        h->statusRule.layer.backgroundColor = nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.15)).CGColor;
        [h layoutViews];
        styleExplorer(h, m_editorText, m_editorBackground, m_selectionColor);

        if (!h->textView || !text)
            return;
        const CGFloat size = CGFloat(m_fontSize * std::pow(1.1, sharedTextZoom()));
        NSFont *font = makeFont(m_fontFamily, m_fontSource, size);
        NSTextView *tv = h->textView;
        NSMutableParagraphStyle *paragraph = [[[NSMutableParagraphStyle alloc] init] autorelease];
        const CGFloat space = [@" " sizeWithAttributes:@{NSFontAttributeName: font}].width;
        paragraph.tabStops = @[];
        paragraph.defaultTabInterval = std::max<CGFloat>(1, space * m_indentWidth);
        NSDictionary *attributes = @{NSFontAttributeName: font, NSForegroundColorAttributeName: fg,
                                     NSParagraphStyleAttributeName: paragraph};
        tv.typingAttributes = attributes;
        tv.defaultParagraphStyle = paragraph;
        tv.backgroundColor = bg;
        tv.drawsBackground = YES;
        tv.insertionPointColor = nsColor(m_caretColor);
        tv.selectedTextAttributes = @{NSBackgroundColorAttributeName: nsColor(m_selectionColor)};
        h->textScroll.backgroundColor = bg;
        NSTextStorage *storage = h->storage;
        if (storage.length) {
            [storage beginEditing];
            [storage setAttributes:attributes range:NSMakeRange(0, storage.length)];
            [storage endEditing];
        }
        // Wrapped to the pane's width, or one line a line, scrolled sideways.
        NSTextContainer *container = tv.textContainer;
        NSScrollView *scroll = h->textScroll;
        if (m_wordWrap) {
            scroll.hasHorizontalScroller = NO;
            tv.horizontallyResizable = NO;
            container.widthTracksTextView = YES;
            const NSSize content = scroll.contentSize;
            tv.frame = NSMakeRect(0, 0, content.width, NSHeight(tv.frame));
            container.containerSize = NSMakeSize(std::max<CGFloat>(10, content.width - 2 * tv.textContainerInset.width),
                                                 CGFLOAT_MAX);
        } else {
            scroll.hasHorizontalScroller = YES;
            container.widthTracksTextView = NO;
            container.containerSize = NSMakeSize(CGFLOAT_MAX, CGFLOAT_MAX);
            tv.horizontallyResizable = YES;
        }
        CRTFileLineRuler *ruler = h->ruler;
        [ruler->textFont release];
        ruler->textFont = [font retain];
        h->lines->forgetShares();   // which are the font's
        [ruler->numberFont release];
        ruler->numberFont = [[NSFont monospacedDigitSystemFontOfSize:std::max<CGFloat>(9, size * 0.8)
                                                              weight:NSFontWeightRegular] retain];
        [ruler->numberColor release];
        ruler->numberColor = [nsColor(m_lineNumberColor) retain];
        [ruler->backColor release];
        ruler->backColor = [nsColor(CodeHighlighter::mix(m_editorBackground, m_editorText, 0.04)) retain];
        [ruler fitThickness];
        scroll.rulersVisible = m_lineNumbers;
        ruler.needsDisplay = YES;
    }
    highlightSoon();
}

// ---- placement ---------------------------------------------------------------

void FilePaneView::geometryChange(const QRectF &newGeometry, const QRectF &oldGeometry)
{
    QQuickItem::geometryChange(newGeometry, oldGeometry);
    scheduleSync();
}

void FilePaneView::itemChange(ItemChange change, const ItemChangeData &value)
{
    QQuickItem::itemChange(change, value);
    switch (change) {
    case ItemSceneChange:
        attachToWindow(value.window);
        break;
    case ItemParentHasChanged:
        reconnectAncestors();
        scheduleSync();
        break;
    case ItemVisibleHasChanged:
        syncNativeFrame();   // at once, so a hidden pane never shows for a frame
        break;
    default:
        break;
    }
}

void FilePaneView::attachToWindow(QQuickWindow *window)
{
    @autoreleasepool {
        for (const auto &c : std::as_const(m_windowConnections))
            disconnect(c);
        m_windowConnections.clear();
        releaseKeyboard();
        [m_host removeFromSuperview];
        if (window) {
            // On macOS a window's id is its view.
            NSView *qtView = reinterpret_cast<NSView *>(window->winId());
            [qtView addSubview:m_host];
            m_windowConnections << connect(window, &QWindow::heightChanged, this, &FilePaneView::scheduleSync);
            m_windowConnections << connect(window, &QQuickWindow::activeFocusItemChanged, this,
                                           &FilePaneView::scheduleKeyboardSync);
            // As NativeWebView's: frameSwapped is emitted on the render
            // thread; the frame's freeze is noted there, and the native view
            // hidden on the GUI thread once a frame holds its picture.
            std::shared_ptr<std::atomic<quint64>> rendered = m_renderedGeneration;
            QPointer<FilePaneView> self(this);
            m_windowConnections << connect(window, &QQuickWindow::frameSwapped, window, [rendered, self, window] {
                const quint64 shown = rendered->load();
                QMetaObject::invokeMethod(window, [self, shown] {
                    if (self && self->m_frozen && shown == self->m_freezeGeneration && !self->m_snapshot.isNull())
                        self->hideBehindSnapshot();
                }, Qt::QueuedConnection);
            }, Qt::DirectConnection);
        }
        reconnectAncestors();
        syncNativeFrame();
        scheduleKeyboardSync();
    }
}

// Moving any ancestor moves the item without changing its own geometry.
void FilePaneView::reconnectAncestors()
{
    for (const auto &c : std::as_const(m_ancestorConnections))
        disconnect(c);
    m_ancestorConnections.clear();
    for (QQuickItem *a = parentItem(); a; a = a->parentItem()) {
        m_ancestorConnections << connect(a, &QQuickItem::xChanged, this, &FilePaneView::scheduleSync);
        m_ancestorConnections << connect(a, &QQuickItem::yChanged, this, &FilePaneView::scheduleSync);
        m_ancestorConnections << connect(a, &QQuickItem::parentChanged, this, [this] {
            reconnectAncestors();
            scheduleSync();
        });
    }
}

void FilePaneView::scheduleSync()
{
    if (window())
        polish();
    else
        syncNativeFrame();
}

void FilePaneView::updatePolish()
{
    syncNativeFrame();
}

static void keepingPlace(NSTextView *tv, void (^change)());

void FilePaneView::syncNativeFrame()
{
    @autoreleasepool {
        if (!m_host)
            return;
        NSView *qtView = m_host.superview;
        const QRectF r = mapRectToScene(boundingRect());
        m_laidOut = qtView && isVisible() && r.width() >= 1 && r.height() >= 1;
        const bool wasAway = m_host.hidden;
        const bool away = !m_laidOut || (m_frozen && wasAway);
        // Before it is hidden: AppKit would hand the keyboard of a view being
        // hidden on to another view in the window (NativeWebView's).
        if (away)
            releaseKeyboard();
        NSRect frame = m_host.frame;
        if (qtView) {
            // Hidden, it keeps the size it was last shown at, so that its
            // text is not laid out again until it shows. Never shown
            // yet, in a tab behind, it takes the pane's own place, which a
            // tab behind is given (TerminalTabs sizes every tab to the
            // stack): sized to the window instead, it read as showing more
            // lines than it shows, and its first showing laid the text out
            // again at the pane's width, which moved the line at its top
            // (measured: 69 lines read for 61 shown; top_line 100 came up as
            // line 42).
            const bool sized = r.width() >= 1 && r.height() >= 1;
            const double px = qtView.window ? qtView.window.backingScaleFactor : 2.0;
            QRectF placed;
            if (sized && (!away || m_shownSize.isEmpty())) {
                placed = onDevicePixels(r, px);
                if (!away)
                    m_shownSize = placed.size();
            } else {
                placed = QRectF(r.topLeft(), m_shownSize.isEmpty() ? QSizeF(NSWidth(qtView.bounds), NSHeight(qtView.bounds))
                                                                    : m_shownSize);
            }
            frame = hostRect(qtView, placed);
            if (away)
                frame.origin.x = -(NSWidth(frame) + OffWindowGap);
        }
        const NSRect f = frame;
        const auto place = ^{
            if (!NSEqualRects(m_host.frame, f))
                m_host.frame = f;
            m_host->offWindow = away;
            if (bool(m_host.hidden) != away)
                m_host.hidden = away;
        };
        // Another width has the text laid out again.
        if (!away && m_kind == QLatin1String("text") && m_host->textView && NSWidth(f) != NSWidth(m_host.frame))
            keepingPlace(m_host->textView, place);
        else
            place();
        if (!away && wasAway) {
            scheduleKeyboardSync();
            highlightSoon();
        }
    }
}

// ---- frozen -------------------------------------------------------------------

// PDFKit draws its pages in tiles of its own, which cacheDisplayInRect:
// leaves out: frozen, a PDF showed blank pages. The pages in sight are drawn
// over their places in `rep`, the host's picture.
static void drawPdfPages(CRTFilePaneHost *h, NSBitmapImageRep *rep)
{
    PDFView *pdf = h->pdfView;
    if (h->shown != h->pdfBox || !pdf || !pdf.document)
        return;
    NSGraphicsContext *context = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    if (!context)
        return;
    // The host is flipped, the picture's context is not.
    const CGFloat height = NSHeight(h.bounds);
    const auto unflipped = [height](NSRect r) {
        return NSMakeRect(NSMinX(r), height - NSMaxY(r), NSWidth(r), NSHeight(r));
    };
    const CGFloat scale = CGFloat(rep.pixelsWide) / std::max<CGFloat>(1, rep.size.width);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = context;
    NSRectClip(unflipped([h convertRect:pdf.visibleRect fromView:pdf]));
    for (PDFPage *page in pdf.visiblePages) {
        const NSRect inView = [pdf convertRect:[page boundsForBox:pdf.displayBox] fromPage:page];
        const NSRect place = unflipped([h convertRect:inView fromView:pdf]);
        if (NSIsEmptyRect(place))
            continue;
        NSImage *picture = [page thumbnailOfSize:NSMakeSize(NSWidth(place) * scale, NSHeight(place) * scale)
                                          forBox:pdf.displayBox];
        [picture drawInRect:place];
    }
    [NSGraphicsContext restoreGraphicsState];
}

void FilePaneView::setFrozen(bool on)
{
    if (m_frozen == on)
        return;
    m_frozen = on;
    const quint64 generation = ++m_freezeGeneration;
    emit frozenChanged();
    if (!on) {
        m_snapshot = QImage();
        m_snapshotDirty = true;
        syncNativeFrame();   // shows the native view at once
        update();            // drops the picture on the next frame
        return;
    }
    @autoreleasepool {
        if (m_host.hidden || !m_host.window)
            return;   // nothing in sight to picture
        // The view as drawn, at the window's pixels; a page's own picture
        // over its place, as WebKit draws out of process, and a PDF's pages
        // (drawPdfPages).
        NSRect bounds = m_host.bounds;
        NSBitmapImageRep *rep = [m_host bitmapImageRepForCachingDisplayInRect:bounds];
        QImage picture;
        if (rep) {
            [m_host cacheDisplayInRect:bounds toBitmapImageRep:rep];
            drawPdfPages(m_host, rep);
            if (CGImageRef cg = rep.CGImage)
                picture = imageFromCG(cg);
        }
        const qreal scale = NSWidth(bounds) > 0 && !picture.isNull() ? picture.width() / NSWidth(bounds) : 1;
        QPointer<FilePaneView> self(this);
        const auto done = [self, generation, scale](QImage image) {
            if (!self || self->m_tearingDown || !self->m_frozen || self->m_freezeGeneration != generation)
                return;
            cutCorners(image, self->m_cornerRadius * scale);
            self->m_snapshot = image;
            if (image.isNull()) {
                // No picture: hidden anyway, rather than over what froze it.
                self->hideBehindSnapshot();
                return;
            }
            self->m_snapshotDirty = true;
            self->update();
        };
        WKWebView *web = m_host->shown == m_host->webView ? m_host->webView : nil;
        if (!web || picture.isNull()) {
            done(picture);
            return;
        }
        const NSRect place = web.frame;
        WKSnapshotConfiguration *config = [[[WKSnapshotConfiguration alloc] init] autorelease];
        [web takeSnapshotWithConfiguration:config completionHandler:^(NSImage *image, NSError *) {
            QImage whole = picture;
            CGImageRef cg = image ? [image CGImageForProposedRect:nullptr context:nil hints:nil] : nullptr;
            if (cg && !whole.isNull()) {
                QPainter p(&whole);
                p.drawImage(QRectF(place.origin.x * scale, place.origin.y * scale, NSWidth(place) * scale,
                                   NSHeight(place) * scale),
                            imageFromCG(cg));
            }
            done(whole);
        }];
    }
}

QSGNode *FilePaneView::updatePaintNode(QSGNode *oldNode, UpdatePaintNodeData *)
{
    // Runs on the render thread with the GUI thread blocked.
    auto *opacityNode = static_cast<QSGOpacityNode *>(oldNode);
    if (!m_frozen || m_snapshot.isNull()) {
        delete opacityNode;
        return nullptr;
    }
    QSGSimpleTextureNode *textureNode;
    if (!opacityNode) {
        opacityNode = new QSGOpacityNode;
        textureNode = new QSGSimpleTextureNode;
        textureNode->setOwnsTexture(true);
        opacityNode->appendChildNode(textureNode);
        m_snapshotDirty = true;
    } else {
        textureNode = static_cast<QSGSimpleTextureNode *>(opacityNode->firstChild());
    }
    if (m_snapshotDirty) {
        textureNode->setTexture(window()->createTextureFromImage(m_snapshot));
        m_snapshotDirty = false;
    }
    textureNode->setRect(boundingRect());
    opacityNode->setOpacity(m_nativeOpacity);
    m_renderedGeneration->store(m_freezeGeneration);
    return opacityNode;
}

void FilePaneView::hideUnderCover()
{
    hideBehindSnapshot();
}

// GUI thread, once a frame that may hold the picture has been presented.
void FilePaneView::hideBehindSnapshot()
{
    if (!m_frozen || !m_host || m_host.hidden)
        return;
    @autoreleasepool {
        releaseKeyboard();
        m_host.hidden = YES;
    }
}

void FilePaneView::setNativeOpacity(qreal opacity)
{
    if (qIsNaN(opacity))
        return;
    opacity = qBound<qreal>(0.0, opacity, 1.0);
    if (qFuzzyCompare(1.0 + opacity, 1.0 + m_nativeOpacity))
        return;
    m_nativeOpacity = opacity;
    m_host.alphaValue = CGFloat(opacity);
    update();   // the frozen picture, if any
    emit nativeOpacityChanged();
}

// Read as AppKit hit-tests the view and hands it a press (CRTOptionGrip). The
// cursor follows a change of layout under a pointer that is still, as a
// page's (NativeWebView::setOptionGripAreas).
void FilePaneView::setOptionGripAreas(const QVariantList &areas)
{
    if (areas == m_optionGripAreas)
        return;
    m_optionGripAreas = areas;
    if (m_host) {
        @autoreleasepool {
            [m_host gripCursorSoon];
        }
    }
    emit optionGripAreasChanged();
}

// ---- keyboard -----------------------------------------------------------------

bool FilePaneView::viewHasKeyboard() const
{
    return m_host && [m_host hasKeyboard];
}

void FilePaneView::releaseKeyboard()
{
    @autoreleasepool {
        NSView *qtView = m_host.superview;
        if (!qtView || !viewHasKeyboard())
            return;
        [m_host.window makeFirstResponder:qtView];
    }
}

// Coalesced, as NativeWebView's: QML moves focus in steps within one turn.
void FilePaneView::scheduleKeyboardSync()
{
    if (m_keyboardSyncPending || m_tearingDown)
        return;
    m_keyboardSyncPending = true;
    QMetaObject::invokeMethod(this, [this] {
        m_keyboardSyncPending = false;
        syncKeyboard();
    }, Qt::QueuedConnection);
}

void FilePaneView::syncKeyboard()
{
    @autoreleasepool {
        QQuickWindow *w = window();
        NSWindow *nsWindow = m_host.window;
        if (!w || !nsWindow)
            return;
        QQuickItem *focused = w->activeFocusItem();
        if (!focused)
            return;
        if (focused != this)
            releaseKeyboard();
        else if (!m_host.hidden && !m_host->offWindow && !viewHasKeyboard())
            [nsWindow makeFirstResponder:[m_host keyboardView]];
    }
}

void FilePaneView::nativeClicked()
{
    if (m_tearingDown)
        return;
    // Queued: not inside AppKit's handling of the click.
    QMetaObject::invokeMethod(this, &FilePaneView::pageFocused, Qt::QueuedConnection);
}

bool FilePaneView::handleCommandKey(const QString &key, bool shift, bool option)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        const bool text = m_kind == QLatin1String("text") && h->textView;
        const bool inText = text && h.window.firstResponder == h->textView;
        const auto send = [h](SEL action) {
            [NSApp sendAction:action to:nil from:h];
            return true;
        };
        if (key == QLatin1String("s")) {
            if (!holdsText() || option)
                return false;
            // From the event loop: a modal panel inside the key monitor
            // would hold the event that opened it.
            QMetaObject::invokeMethod(this, [this, shift] { shift ? saveAs() : save(); }, Qt::QueuedConnection);
            return true;
        }
        if (key == QLatin1String("z")) {
            if (inText) {
                [h->textView breakUndoCoalescing];
                if (shift ? h->undo.canRedo : h->undo.canUndo)
                    shift ? [h->undo redo] : [h->undo undo];
                return true;
            }
            return send(shift ? @selector(redo:) : @selector(undo:));
        }
        // Shift-Command-E: the file explorer shown or hidden (Control-
        // Command-S is the window's sidebar's).
        if (key == QLatin1String("e") && shift && !option) {
            toggleExplorer();
            return true;
        }
        if (option) {
            if (key == QLatin1String("f") && text) {
                showFind(true);
                return true;
            }
            return false;
        }
        if (key == QLatin1String("x"))
            return send(@selector(cut:));
        if (key == QLatin1String("c"))
            return send(@selector(copy:));
        if (key == QLatin1String("v"))
            return send(shift && inText ? @selector(pasteAsPlainText:) : @selector(paste:));
        if (key == QLatin1String("a"))
            return send(@selector(selectAll:));
        if (key == QLatin1String("f")) {
            showFind(false);
            return true;
        }
        if (key == QLatin1String("g")) {
            if (text)
                [h textFinderAction:shift ? NSTextFinderActionPreviousMatch : NSTextFinderActionNextMatch];
            else
                [h searchBackwards:shift];
            return true;
        }
        if (key == QLatin1String("e") && text) {
            [h textFinderAction:NSTextFinderActionSetSearchString];
            return true;
        }
        if (key == QLatin1String("l") && text) {
            QMetaObject::invokeMethod(this, &FilePaneView::goToLine, Qt::QueuedConnection);
            return true;
        }
        return false;
    }
}

// ---- opening ------------------------------------------------------------------

void FilePaneView::openFile(const QString &path, int line)
{
    const QString full = expandedPath(path);
    if (full.isEmpty())
        return;
    m_pendingLine = qMax(0, line);
    load(full, realPath(full), false);
}

void FilePaneView::newFile()
{
    @autoreleasepool {
        if (m_zoomTimer->isActive())
            rememberZoom();   // the file shown before's
        unwatch();
        clearNotice(false);
        const bool moved = !m_path.isEmpty();
        m_path.clear();
        m_realPath.clear();
        m_textLoadedFor.clear();
        m_canPreview = false;
        m_readOnly = m_inParts = false;
        m_language = QStringLiteral("plain");
        m_encoding = NSUTF8StringEncoding;
        m_bom = false;
        m_lineEnding = QStringLiteral("\n");
        m_diskGone = false;
        m_languageChosen = false;
        m_indentSpaces = false;
        m_indentWidth = 4;
        m_fileTheme.clear();
        m_fileBackground.clear();
        m_fileCustomBackground = QColor();
        ++m_textGeneration;
        m_characters = m_words = -1;
        m_countTimer->stop();
        [m_host makeText];
        if (!m_wordWrapSet)
            m_wordWrap = true;
        applyAppearance();
        NSTextStorage *storage = m_host->storage;
        [storage replaceCharactersInRange:NSMakeRange(0, storage.length) withString:@""];
        [m_host->undo removeAllActions];
        m_host->textView.editable = YES;
        m_changeCount = m_savedCount = 0;
        setModified(false);
        [m_host showContent:m_host->textScroll];
        if (moved)
            emit pathChanged();
        m_kind = QStringLiteral("text");
        applyAppearance();   // as text, its group's colors
        emit kindChanged();
        updateStatus();
        countSoon();
        scheduleKeyboardSync();
        emit appearanceChanged();
    }
}

bool FilePaneView::chooseAndOpen()
{
    if (askToSave() < 0)
        return false;
    QPointer<FilePaneView> self(this);
    const QString chosen = FilePanes().chooseFile(m_path.isEmpty() ? QString() : QFileInfo(m_path).absolutePath());
    if (chosen.isEmpty() || !self)
        return false;   // or the pane went meanwhile
    openForPerson(chosen);
    return true;
}

void FilePaneView::openForPerson(const QString &path)
{
    QPointer<FilePaneView> self(this);
    // Looked up once: what is loaded is what was told from the file shown.
    const QString full = expandedPath(path), real = realPath(full);
    if (real != m_realPath)
        emit personOpenedFile();
    if (!self || m_tearingDown)
        return;
    m_pendingLine = 0;
    load(full, real, false);
}

void FilePaneView::nativeDropped(const QStringList &paths)
{
    if (m_tearingDown || paths.isEmpty())
        return;
    // From the event loop: not inside the drag, which an alert would hold.
    // The first file in this pane, as Open's is (Save, Don't Save or Cancel
    // for changes not saved); the others whatever is answered, once it is,
    // so that no tab opens under the alert.
    QPointer<FilePaneView> self(this);
    QMetaObject::invokeMethod(this, [self, paths] {
        if (self && self->askToSave() >= 0)
            self->openForPerson(paths.first());
        if (self && paths.size() > 1)
            emit self->filesDropped(paths.mid(1));
    }, Qt::QueuedConnection);
}

void FilePaneView::load(const QString &path, const QString &real, bool keepPlace)
{
    @autoreleasepool {
        if (m_zoomTimer->isActive())
            rememberZoom();   // the file shown before's
        unwatch();
        m_diskTimer->stop();
        const bool moved = path != m_path || real != m_realPath;
        m_path = path;
        m_realPath = real;
        if (moved)
            emit pathChanged();
        if (!keepPlace) {
            m_previewShown = true;
            clearNotice(false);   // another file: its own notices, if any
            // The text of the one before goes with it, its edits saved or
            // let go already (askToSave): not this file's, nor its own when
            // it is opened again.
            m_textLoadedFor.clear();
            setModified(false);
        } else if (m_notice == Notice::Changed || m_notice == Notice::Deleted || m_notice == Notice::Reordered) {
            clearNotice();
        }
        m_diskGone = false;
        if (m_textLoadedFor.isEmpty())
            m_readOnly = false;   // else as the text kept in the editor is, which could be saved (holdsText)

        const Detected d = detect(path, real);
        m_canPreview = d.canPreview;
        m_language = d.language;
        m_languageChosen = false;
        const auto chosen = chosenLanguages().constFind(path);
        if (chosen != chosenLanguages().constEnd()) {
            m_language = chosen.value();
            m_languageChosen = true;
        }
        const FileColors colors = chosenColors().value(path);
        m_fileTheme = colors.theme;
        m_fileBackground = colors.background;
        m_fileCustomBackground = colors.custom;
        ++m_textGeneration;
        m_characters = m_words = -1;
        m_countTimer->stop();
        NSURL *url = [NSURL fileURLWithPath:path.toNSString()];
        QString kind = d.kind;
        if (kind == QLatin1String("web") && !m_previewShown)
            kind = QStringLiteral("text");
        if (kind == QLatin1String("text")) {
            QString why;
            if (!loadText(keepPlace, &why)) {
                kind = QStringLiteral("binary");
                [m_host showMessage:why.toNSString() button:@"Show in Finder"];
            }
        } else if (kind == QLatin1String("pdf")) {
            QString why;
            if (![m_host showPdf:url why:&why]) {
                kind = QStringLiteral("binary");
                [m_host showMessage:why.toNSString() button:@"Show in Finder"];
            }
        } else if (kind == QLatin1String("image")) {
            QString why;
            if (![m_host showImage:url why:&why]) {
                if (why.isEmpty()) {
                    kind = QStringLiteral("quicklook");
                    [m_host showQuickLook:url];
                } else {
                    kind = QStringLiteral("binary");
                    [m_host showMessage:why.toNSString() button:@"Show in Finder"];
                }
            } else if (!why.isEmpty()) {
                showNotice(Notice::Message, why, false);
            }
        } else if (kind == QLatin1String("web")) {
            [m_host showWeb:url];
        } else if (kind == QLatin1String("quicklook")) {
            [m_host showQuickLook:url];
            m_quickLookType = d.typeName;
        } else {
            [m_host showMessage:d.message.toNSString()
                         button:kind == QLatin1String("missing") ? nil : @"Show in Finder"];
        }
        m_kind = kind;
        restoreZoom();
        emit kindChanged();
        if (kind != QLatin1String("text"))
            nativeScrolled();
        if (kind != QLatin1String("missing")) {
            rememberDiskState();
            watch();
        }
        applyAppearance();
        updateStatus();
        countSoon();
        scheduleKeyboardSync();
        emit appearanceChanged();   // backgroundChoice, from the file's group
    }
}

// The x of the editor scrolled all the way left. The line numbers float over
// its scroll view, which insets the text by their width (the clip view's
// automatic contentInsets): scrolled to x 0, its first columns were under them.
static CGFloat leftmostX(NSTextView *tv)
{
    NSClipView *clip = tv.enclosingScrollView.contentView;
    return clip ? -clip.contentInsets.left : 0;
}

// The part of the text the editor shows, in the text view's coordinates, as
// visibleRect gives it, but also while the pane is away (a tab behind,
// frozen): the host is hidden then, and a hidden view's visibleRect is empty,
// while its clip view keeps where the text was scrolled to.
static NSRect shownTextRect(NSTextView *tv)
{
    NSClipView *clip = tv.enclosingScrollView.contentView;
    return clip ? clip.documentVisibleRect : tv.visibleRect;
}

// The layout is non-contiguous: where a line not laid out yet is, is a guess.
// Shown, AppKit lays out what is in view, and keeps it in view across an
// edit; away it does neither, so a place found there to scroll to is a guess
// (measured: an edit above the view left it a line off, and a line scrolled
// to the top in a pane never shown came up as line 82 of the 150 asked).
// Away, then, the text is laid out for real from its start through character
// `index` and a pane's worth after it, a cost that grows with `index`
// (measured shown: about half a second to the middle of 5 MB).
static void layOutAwayThrough(NSTextView *tv, NSUInteger index)
{
    if (!NSIsEmptyRect(tv.visibleRect))
        return;
    const NSUInteger length = tv.textStorage.length;
    const NSUInteger after = 16384;   // characters: more than a pane of lines
    [tv.layoutManager ensureLayoutForCharacterRange:NSMakeRange(0, std::min(length, index + after))];
}

// shownTextRect, with the lines in it laid out first. Shown, AppKit lays out
// what is in view as it draws it; a pane never shown, a tab opened behind,
// has nothing laid out, and the lines a rect holds there are a guess
// (measured: a pane 30 lines high, never shown, read as showing lines 1 to
// 254). A rect laid out already costs nothing more. Read again once laid
// out: the layout sets the text's height, which can move the view.
static NSRect laidOutShownRect(NSTextView *tv)
{
    const NSPoint origin = tv.textContainerOrigin;
    [tv.layoutManager ensureLayoutForBoundingRect:NSOffsetRect(shownTextRect(tv), -origin.x, -origin.y)
                                  inTextContainer:tv.textContainer];
    return shownTextRect(tv);
}

namespace {
// Where the person is in the editor's text, kept across a change of it: the
// selection, the first character in view, how far into its line the view
// begins, and how far right it is scrolled.
struct TextPlace
{
    NSRange selection = NSMakeRange(0, 0);
    NSUInteger topChar = 0;
    CGFloat intoTop = 0, scrollX = 0;
};
} // namespace

// Also in a pane away, in a tab behind (shownTextRect), laid out there first
// (laidOutShownRect).
static TextPlace textPlace(NSTextView *tv)
{
    TextPlace place;
    place.selection = tv.selectedRange;
    const NSRect visible = laidOutShownRect(tv);
    if (tv.textStorage.length) {
        NSLayoutManager *layout = tv.layoutManager;
        const CGFloat top = NSMinY(visible) - tv.textContainerOrigin.y;
        const NSUInteger glyph = [layout glyphIndexForPoint:NSMakePoint(0, top) inTextContainer:tv.textContainer];
        place.topChar = [layout characterIndexForGlyphAtIndex:glyph];
        place.intoTop = top - NSMinY([layout lineFragmentRectForGlyphAtIndex:glyph effectiveRange:nullptr]);
    }
    // The clip view's, not the visible rect's: that one starts at 0 when the
    // text is scrolled to its left inset (leftmostX).
    place.scrollX = NSMinX(tv.enclosingScrollView.contentView.bounds);
    return place;
}

// The text scrolled back to `place`, its first character in view now
// character `top`.
static void scrollBack(NSTextView *tv, const TextPlace &place, NSUInteger top)
{
    if (top >= tv.textStorage.length)
        return;
    NSLayoutManager *layout = tv.layoutManager;
    const NSRange glyphs = [layout glyphRangeForCharacterRange:NSMakeRange(top, 0) actualCharacterRange:nullptr];
    const NSRect fragment = [layout lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:nullptr];
    [tv scrollPoint:NSMakePoint(place.scrollX, NSMinY(fragment) + tv.textContainerOrigin.y + place.intoTop)];
}

// How far down the text is scrolled with the line character `index` is on
// `third` thirds of the way down the editor, as the text is laid out now; no
// further than its end.
static CGFloat topForLineOf(NSTextView *tv, NSUInteger index, int third)
{
    NSLayoutManager *layout = tv.layoutManager;
    const NSRange glyphs = [layout glyphRangeForCharacterRange:NSMakeRange(index, 0) actualCharacterRange:nullptr];
    const NSRect fragment = [layout lineFragmentRectForGlyphAtIndex:glyphs.location effectiveRange:nullptr];
    const CGFloat height = NSHeight(shownTextRect(tv));
    const CGFloat top = NSMinY(fragment) + tv.textContainerOrigin.y - height * third / 3;
    return std::max<CGFloat>(0, std::min(top, NSHeight(tv.frame) - height));
}

// The line character `index` is on scrolled to `third` thirds of the way down
// the editor: 1 for Go to Line, not at its edge; 0 for the top.
static void scrollToLineOf(NSTextView *tv, NSUInteger index, int third)
{
    // The layout is non-contiguous: where a line not laid out yet is, and so
    // how tall the text is, are guesses, and scrolled to its guessed place a
    // line well past the first screenful lands short of the top. Shown,
    // AppKit's own scroll to it lays out its place for real (measured: line
    // 120 of 300 just opened came to the top as line 84 without it), at a few
    // ms where laying out all the text before it took most of a second for
    // 5 MB; away, it does not, and layOutAwayThrough does.
    if (NSIsEmptyRect(tv.visibleRect))
        layOutAwayThrough(tv, index);
    else
        [tv scrollRangeToVisible:NSMakeRange(index, 0)];
    [tv scrollPoint:NSMakePoint(leftmostX(tv), topForLineOf(tv, index, third))];
}

// Runs `change`, which has the text laid out again, its lines not where they
// were, and scrolls it back: the line at its top laid out for real
// (scrollToLineOf), then as far into it as it was.
static void keepingPlace(NSTextView *tv, void (^change)())
{
    const TextPlace place = textPlace(tv);
    change();
    scrollToLineOf(tv, place.topChar, 0);
    scrollBack(tv, place, place.topChar);
}

// The characters of the lines in view, those at least half in view; laid out
// first (laidOutShownRect).
static NSRange charactersInView(NSTextView *tv)
{
    const NSRect shown = laidOutShownRect(tv);
    NSLayoutManager *layout = tv.layoutManager;
    const CGFloat half = [layout defaultLineHeightForFont:tv.font] / 2;
    const NSRect rows = NSMakeRect(0, NSMinY(shown) - tv.textContainerOrigin.y + half, tv.textContainer.size.width,
                                   std::max<CGFloat>(1, NSHeight(shown) - 2 * half));
    return [layout characterRangeForGlyphRange:[layout glyphRangeForBoundingRect:rows inTextContainer:tv.textContainer]
                              actualGlyphRange:nullptr];
}

// How far right the text is scrolled to show `change`, the lines of it being
// in view: `x`, as it is, unless all of it is past one side or the other;
// then all the way left, when it shows there, else with its start a third of
// the way across.
static CGFloat rightForChange(NSTextView *tv, NSRange change, CGFloat x)
{
    NSLayoutManager *layout = tv.layoutManager;
    const NSRange glyphs = [layout glyphRangeForCharacterRange:NSIntersectionRange(change, charactersInView(tv))
                                          actualCharacterRange:nullptr];
    if (!glyphs.length)
        return x;   // text only taken out: nothing of it to show
    __block CGFloat left = CGFLOAT_MAX, right = -CGFLOAT_MAX;
    [layout enumerateLineFragmentsForGlyphRange:glyphs
                                     usingBlock:^(NSRect, NSRect used, NSTextContainer *container, NSRange row, BOOL *) {
        // Not past the line's end, where its line feed reaches to the edge.
        const NSRect box = NSIntersectionRect(used, [layout boundingRectForGlyphRange:NSIntersectionRange(row, glyphs)
                                                                      inTextContainer:container]);
        left = std::min(left, NSMinX(box));
        right = std::max(right, NSMaxX(box));
    }];
    left += tv.textContainerOrigin.x;
    right += tv.textContainerOrigin.x;
    // The line numbers are over the scroll view's left inset (leftmostX).
    NSClipView *clip = tv.enclosingScrollView.contentView;
    const CGFloat inset = clip.contentInsets.left, width = NSWidth(clip.bounds) - inset;
    if (right > x + inset && left < x + inset + width)
        return x;
    return left < width ? leftmostX(tv) : left - width / 3 - inset;
}

// What another program or an AI tool changed, brought in view: `places`, in
// order, an empty one where text was only taken out; `appended`, when it is
// one, of text added at the end. Where it is in view already, any of it, the
// text stays where it is. Else the first of them is scrolled to as Go to
// Line scrolls to its line, or the end of what was added there: in under a
// third of a second, easing in and out, from no further than two screens
// away, what is marked (flashRanges:) fading once there; at once with
// Reduce Motion, out of sight or away. The caret, the selection and the
// keyboard are left alone, and so is the text while the person is busy with
// it (personIsBusy), which its callers ask before they change it.
static void followChanges(CRTFilePaneHost *h, const std::vector<NSRange> &places, bool appended)
{
    NSTextView *tv = h->textView;
    const NSUInteger length = tv.textStorage.length;
    if (places.empty() || !length)
        return;
    const NSRange inView = charactersInView(tv);
    for (const NSRange &place : places) {
        // Of what was added at the end, its last character is what counts.
        const NSUInteger from = appended ? length - 1 : std::min(place.location, length - 1);
        const NSUInteger to = std::max(from + 1, std::min(NSMaxRange(place), length));
        if (NSIntersectionRange(NSMakeRange(from, to - from), inView).length)
            return;
    }
    const NSRange change = places.front();
    const NSUInteger index = appended ? length - 1 : std::min(change.location, length - 1);
    NSClipView *clip = tv.enclosingScrollView.contentView;
    const NSPoint from = clip.bounds.origin;
    scrollToLineOf(tv, index, 1);
    const CGFloat x = rightForChange(tv, change, from.x), y = NSMinY(clip.bounds);
    [tv scrollPoint:NSMakePoint(x, y)];
    if (h.hiddenOrHasHiddenAncestor || !inSight(h) || reducesMotion())
        return;
    // There and back before anything is drawn: the text is laid out where it
    // ends. What it passes on the way is laid out as it is drawn, which can
    // move that place, so it is asked for again at each frame.
    const CGFloat most = 2 * NSHeight(clip.bounds), start = std::clamp(from.y, y - most, y + most);
    [tv scrollPoint:NSMakePoint(from.x, start)];
    [h->flash stop];
    [h->flash release];
    h->flash = nil;
    h->follow = [[CRTEase easeIn:h time:0.3 step:^(double t) {
        const CGFloat to = topForLineOf(tv, std::min(index, tv.textStorage.length), 1);
        [tv scrollPoint:NSMakePoint(from.x + (x - from.x) * t, start + (to - start) * t)];
    } done:^{
        [h stopFollowing];
    }] retain];
}

namespace {
// A text file as read: its text, line feeds for its line endings, and how it
// was written.
struct FileText
{
    NSString *text = nil;   // autoreleased
    NSStringEncoding encoding = NSUTF8StringEncoding;
    bool bom = false;
    QString ending = QStringLiteral("\n");   // the first found, kept for the save
    qint64 size = 0;
    FilePaneView::DiskVersion disk;
    QByteArray digest;
    std::vector<NSUInteger> cuts;   // longLineCuts: with any, it is not shown as it is
};
} // namespace

// The text of the file at `real`, where it is (`title` in what goes wrong), to
// be shown in `font`. False, with `why`, when it cannot be read, is not text or
// is too large.
static bool readFileText(const QString &real, const QString &title, NSFont *font, FileText *file, QString *why)
{
    NSError *error = nil;
    // As it is before it is read: changed while it is, it is then not the one
    // read.
    struct stat st;
    NSFileHandle *opened = openedFile(real, &st, &error);
    if (opened && st.st_size > FilePaneView::OpenLimit) {
        *why = FilePaneView::tr("“%1” is %2: too large to show as text.")
                   .arg(title, QLocale().formattedDataSize(st.st_size));
        return false;
    }
    // Not mapped: another program cutting the file short while it is read
    // here would end the app.
    NSData *data = [opened readDataUpToLength:NSUInteger(st.st_size) error:&error];
    if (!data) {
        *why = FilePaneView::tr("“%1” cannot be read: %2")
                   .arg(title, QString::fromNSString(error.localizedDescription ?: @""));
        return false;
    }
    NSStringEncoding encoding = NSUTF8StringEncoding;
    bool bom = false;
    NSString *text = data.length ? decodeText(data, &encoding, &bom) : @"";
    if (!text) {
        *why = FilePaneView::tr("“%1” is not text, and macOS has no preview of its kind.").arg(title);
        return false;
    }
    // Its line endings: the first found, kept for the save; LF while edited.
    QString ending = QStringLiteral("\n");
    const NSRange firstBreak = [text rangeOfCharacterFromSet:[NSCharacterSet characterSetWithCharactersInString:@"\r\n"]];
    if (firstBreak.location != NSNotFound && [text characterAtIndex:firstBreak.location] == '\r') {
        const bool crlf = firstBreak.location + 1 < text.length && [text characterAtIndex:firstBreak.location + 1] == '\n';
        ending = crlf ? QStringLiteral("\r\n") : QStringLiteral("\r");
    }
    if ([text rangeOfString:@"\r"].location != NSNotFound) {
        text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
        text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
    }
    file->text = text;
    file->encoding = encoding;
    file->bom = bom;
    file->ending = ending;
    file->size = qint64(data.length);
    file->disk = versionOf(st);
    file->digest = digestOf(data);
    file->cuts = longLineCuts(text, font);
    return true;
}

// The text of the file at m_path in the editor, its lines in parts when they
// are too long (longLineCuts): read-only then, as the parts are not the
// file's. False, with `why`, when it is not text or is too large.
bool FilePaneView::loadText(bool keepPlace, QString *why)
{
    FileText file;
    if (!readFileText(m_realPath, title(), makeFont(m_fontFamily, m_fontSource, m_fontSize), &file, why))
        return false;
    NSString *text = file.text;
    m_inParts = !file.cuts.empty();
    if (m_inParts) {
        NSMutableString *parts = [NSMutableString stringWithCapacity:text.length + file.cuts.size()];
        NSUInteger from = 0;
        for (NSUInteger at : file.cuts) {
            [parts appendString:[text substringWithRange:NSMakeRange(from, at - from)]];
            [parts appendString:PartSeparator];
            from = at;
        }
        [parts appendString:[text substringFromIndex:from]];
        text = parts;
    }
    m_encoding = file.encoding;
    m_bom = file.bom;
    m_lineEnding = file.ending;
    m_textDisk = file.disk;
    m_textDigest = file.digest;

    CRTFilePaneHost *h = m_host;
    [h makeText];
    [h endFlash];
    if (!m_wordWrapSet)
        m_wordWrap = m_language == QLatin1String("plain") || m_language == QLatin1String("markdown");
    NSTextView *tv = h->textView;
    const bool samePlace = keepPlace && m_textLoadedFor == m_path;
    const TextPlace place = samePlace ? textPlace(tv) : TextPlace();
    const QScopedValueRollback acted(h->personActed);   // nor is the caret moved by the person
    NSTextStorage *storage = h->storage;
    [storage beginEditing];
    [storage replaceCharactersInRange:NSMakeRange(0, storage.length) withString:text];
    if (tv.typingAttributes)
        [storage setAttributes:tv.typingAttributes range:NSMakeRange(0, storage.length)];
    [storage endEditing];
    [h->undo removeAllActions];
    m_changeCount = m_savedCount = 0;
    setModified(false);
    m_textLoadedFor = m_path;
    m_textRead.start();
    // One read again as it grows, read-only before too: the person may have
    // closed the notice.
    const bool knownReadOnly = samePlace && !tv.editable;
    m_readOnly = file.size > EditableLimit || m_inParts;
    tv.editable = !m_readOnly;
    detectIndent();
    [h showContent:h->textScroll];
    applyAppearance();
    if (samePlace) {
        const NSUInteger length = storage.length;
        const NSUInteger at = std::min(place.selection.location, length);
        tv.selectedRange = NSMakeRange(at, std::min(place.selection.length, length - at));
        // Away, without layOutAwayThrough: the text loaded again in its place
        // is the one too large to edit (reloadText does the others), and
        // that held the app up for seconds (measured: one at the middle of
        // 12 MB, 19 near the end of 90) to put right a line or two.
        scrollBack(tv, place, place.topChar);
    } else {
        tv.selectedRange = NSMakeRange(0, 0);
        [tv scrollPoint:NSMakePoint(leftmostX(tv), 0)];
        if (m_pendingLine > 0)
            goToLineNumber(m_pendingLine);
    }
    m_pendingLine = 0;
    const QString reordered = reorderedText();
    QStringList said;
    if (!reordered.isEmpty())
        said << reordered;
    if (m_readOnly && !knownReadOnly)
        said << (m_inParts ? tr("Opened read-only: its lines are too long to show whole, so they are shown in parts.")
                           : tr("Opened read-only: the file is over %1.")
                                 .arg(QLocale().formattedDataSize(EditableLimit)));
    if (!said.isEmpty())
        showNotice(reordered.isEmpty() ? Notice::ReadOnly : Notice::Reordered, said.join(QLatin1Char(' ')), samePlace);
    else if (knownReadOnly && !m_readOnly)
        clearNotice();   // the one that said it is read-only
    return true;
}

QString FilePaneView::reorderedText() const
{
    // The bidirectional embeddings, overrides and isolates, and their ends.
    NSMutableCharacterSet *marks = [NSMutableCharacterSet characterSetWithRange:NSMakeRange(0x202A, 5)];
    [marks addCharactersInRange:NSMakeRange(0x2066, 4)];
    const NSUInteger first = [m_host->storage.string rangeOfCharacterFromSet:marks].location;
    if (first == NSNotFound)
        return QString();
    return tr("Hidden characters can show parts of this text out of order, first on line %1: a program may read it "
              "differently.").arg(QLocale().toString(qulonglong(m_host->lines->lineOf(first) + 1)));
}

void FilePaneView::togglePreview()
{
    if (!m_canPreview || m_tearingDown)
        return;
    @autoreleasepool {
        crossFade(m_host);
    }
    setPreviewShown(!m_previewShown);
}

void FilePaneView::setPreviewShown(bool on)
{
    if (!m_canPreview || on == m_previewShown)
        return;
    // The page is read by its path, which may lead to another file by now: not
    // shown then, only said.
    if (on && !followPath(false).isEmpty()) {
        checkDisk();
        return;
    }
    m_previewShown = on;
    @autoreleasepool {
        if (on) {
            [m_host showWeb:[NSURL fileURLWithPath:m_path.toNSString()]];
            m_kind = QStringLiteral("web");
            applyAppearance(false);   // the theme is the text's alone (resolveColors)
            if (m_modified)
                showNotice(Notice::Message, tr("The page shows the file as saved, not the edits."));
        } else if (m_textLoadedFor == m_path && m_host->textScroll) {
            keepingPlace(m_host->textView, ^{
                [m_host showContent:m_host->textScroll];
                m_kind = QStringLiteral("text");
                applyAppearance();
            });
        } else {
            QString why;
            m_kind = QStringLiteral("text");   // for its colors
            if (!loadText(false, &why)) {
                m_kind = QStringLiteral("web");
                m_previewShown = true;
                showNotice(Notice::Error, why);
            }
        }
        if (m_kind != QLatin1String("text"))
            nativeScrolled();
        updateStatus();
        countSoon();
    }
    emit kindChanged();
    scheduleKeyboardSync();
}

void FilePaneView::setModified(bool on)
{
    if (m_modified == on)
        return;
    m_modified = on;
    emit modifiedChanged();
}

// What the view shows, in the status bar (StatusView), and `label` for
// VoiceOver, else the text itself: set there as it changes, as a PDF's page
// does while it scrolls, and by updateStatus.
void FilePaneView::setInfo(const QString &info, const QString &label)
{
    const QString said = label.isEmpty() ? QString(info).replace(QStringLiteral(" · "), QStringLiteral(", ")) : label;
    if (m_info == info && m_infoLabel == said)
        return;
    m_info = info;
    m_infoLabel = said;
    if (m_tearingDown || m_kind == QLatin1String("text") || m_host->statusBar.hidden)
        return;
    @autoreleasepool {
        [m_host setStatus:StatusView text:info.toNSString() brief:nil label:said.toNSString() menu:NO];
        [m_host layoutStatus];
    }
}

// ---- what the native views tell -------------------------------------------------

void FilePaneView::nativeTextChanged()
{
    if (m_tearingDown)
        return;
    highlightSoon();
    ++m_textGeneration;
    if (!m_infoPending) {
        m_infoPending = true;
        QMetaObject::invokeMethod(this, [this] {
            m_infoPending = false;
            countSoon();
            updateCaretStatus();
            @autoreleasepool {
                if (m_host->ruler) {
                    [m_host->ruler fitThickness];
                    m_host->ruler.needsDisplay = YES;
                }
            }
        }, Qt::QueuedConnection);
    }
}

void FilePaneView::nativeEditRefused()
{
    showNotice(Notice::Message, tr("The text was not changed: its lines would be too long to show whole."));
}

void FilePaneView::nativeUndoStep(int delta)
{
    if (m_tearingDown)
        return;
    m_changeCount += delta;
    setModified(m_changeCount != m_savedCount);
}

void FilePaneView::nativeScrolled()
{
    if (m_tearingDown)
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (m_kind == QLatin1String("text")) {
            highlightSoon();
            if (h->ruler)
                h->ruler.needsDisplay = YES;
        } else if (m_kind == QLatin1String("pdf") && h->pdfView.document) {
            PDFDocument *doc = h->pdfView.document;
            const NSInteger page = h->pdfView.currentPage ? [doc indexForPage:h->pdfView.currentPage] + 1 : 1;
            const int zoom = qRound(h->pdfView.scaleFactor * 100);
            setInfo(tr("Page %1 of %2 · %3%").arg(page).arg(doc.pageCount).arg(zoom),
                    tr("Page %1 of %2, zoom %3%").arg(page).arg(doc.pageCount).arg(zoom));
        } else if (m_kind == QLatin1String("image")) {
            updateImageInfo();
        } else if (m_kind == QLatin1String("web")) {
            setInfo(QFileInfo(m_path).suffix().toLower() == QLatin1String("svg") ? tr("SVG, as drawn")
                                                                                 : tr("HTML, as shown"));
        } else if (m_kind == QLatin1String("quicklook")) {
            setInfo(m_quickLookType.isEmpty() ? tr("Quick Look") : tr("%1 · Quick Look").arg(m_quickLookType));
        } else {
            setInfo(QString());
        }
    }
}

void FilePaneView::nativeImageZoomed()
{
    if (!m_tearingDown && m_kind == QLatin1String("image"))
        updateImageInfo();
}

void FilePaneView::updateImageInfo()
{
    const int zoom = qRound(m_host->imageScroll.magnification * 100);
    QString info = tr("%1%").arg(zoom);
    QString label = tr("Zoom: %1%").arg(zoom);
    if (m_host->imageFrames > 1) {
        info += tr(" · %1 frames").arg(m_host->imageFrames);
        label += tr(", %1 frames").arg(m_host->imageFrames);
    }
    setInfo(info, label);
}

// ---- the status bar --------------------------------------------------------------

void FilePaneView::updateStatus()
{
    if (m_tearingDown)
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        const bool text = m_kind == QLatin1String("text") && h->textView;
        const bool show = text || (!m_path.isEmpty() && !m_kind.isEmpty());
        if (m_path.isEmpty()) {
            [h setStatusPath:tr("Untitled").toNSString() tip:nil label:tr("File: Untitled, not saved").toNSString()];
        } else {
            [h setStatusPath:shownPath(m_path).toNSString()
                         tip:tr("%1\nDouble-click to show it in Finder.").arg(m_path).toNSString()
                       label:tr("File path: %1").arg(m_path).toNSString()];
        }
        for (int i = 0; i < StatusItemCount; ++i)
            [h setStatus:StatusItem(i) text:nil brief:nil label:nil menu:NO];
        if (text) {
            const QString language = languageName(m_language);
            [h setStatus:StatusLanguage text:language.toNSString() brief:nil
                   label:tr("Language: %1").arg(language).toNSString() menu:YES];
            const QString themeId = themeChoice();
            const QString theme = themeId == QLatin1String("profile") ? tr("Profile Colors")
                                                                      : tr(colorTheme(themeId).name);
            [h setStatus:StatusTheme text:theme.toNSString() brief:nil
                   label:tr("Colors: %1").arg(theme).toNSString() menu:YES];
            const QString encoding = encodingName(m_encoding ? m_encoding : NSUTF8StringEncoding, m_bom);
            [h setStatus:StatusEncoding text:encoding.toNSString() brief:nil
                   label:tr("Encoding: %1").arg(encoding).toNSString() menu:!m_readOnly];
            const QString ending = endingName(m_lineEnding);
            [h setStatus:StatusEnding text:ending.toNSString() brief:nil
                   label:tr("Line endings: %1").arg(ending).toNSString() menu:!m_readOnly];
            const QString indent = m_indentSpaces ? tr("Spaces: %1").arg(m_indentWidth)
                                                  : tr("Tab Size: %1").arg(m_indentWidth);
            const QString indentLabel = m_indentSpaces ? tr("Indentation: %1 spaces").arg(m_indentWidth)
                                                       : tr("Indentation: tabs, %1 wide").arg(m_indentWidth);
            [h setStatus:StatusIndent text:indent.toNSString() brief:nil label:indentLabel.toNSString() menu:YES];
            if (m_readOnly) {
                [h setStatus:StatusReadOnly text:tr("Read-only").toNSString() brief:nil
                       label:(m_inParts ? tr("Read-only: its lines are too long to show whole")
                                        : tr("Read-only: the file is over %1")
                                              .arg(QLocale().formattedDataSize(EditableLimit))).toNSString()
                        menu:NO];
            }
        } else if (show && m_kind != QLatin1String("missing")) {
            QStringList parts;
            const QFileInfo file(m_path);
            if (file.exists()) {
                parts << QString::fromNSString([NSByteCountFormatter
                    stringFromByteCount:file.size() countStyle:NSByteCountFormatterCountStyleFile]);
            }
            // A PDF's pages are counted in its page item (StatusView).
            if (m_kind == QLatin1String("image") && h->imagePixels.width > 0)
                parts << tr("%1 × %2 px").arg(qlonglong(h->imagePixels.width)).arg(qlonglong(h->imagePixels.height));
            if (!parts.isEmpty()) {
                const QString size = parts.join(QStringLiteral(" · "));
                [h setStatus:StatusSize text:size.toNSString() brief:parts.first().toNSString()
                       label:tr("File size: %1").arg(parts.join(QStringLiteral(", "))).toNSString() menu:NO];
            }
            if (!m_info.isEmpty())
                [h setStatus:StatusView text:m_info.toNSString() brief:nil label:m_infoLabel.toNSString() menu:NO];
        }
        const bool wasShown = !h->statusBar.hidden;
        h->statusBar.hidden = !show;
        if (text)
            updateCaretStatus();   // lays the bar out
        if (wasShown != show)
            [h layoutViews];
        else if (show && !text)
            [h layoutStatus];
    }
}

// The caret's line and column, and the counts: the selection's of the
// text's when there is one.
void FilePaneView::updateCaretStatus()
{
    m_caretPending = false;
    if (m_tearingDown || m_kind != QLatin1String("text"))
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        NSTextView *tv = h->textView;
        if (!tv || h->statusBar.hidden)
            return;
        NSString *string = h->storage.string;
        const NSUInteger length = string.length;
        const LineIndex &lines = *h->lines;
        const NSUInteger at = std::min(tv.selectedRange.location, length);
        const NSUInteger line = lines.lineOf(at);
        const NSUInteger column = displayColumn(string, lines.startOf(line), at, m_indentWidth) + 1;
        const QLocale locale;
        [h setStatus:StatusCaret
                text:tr("Ln %1, Col %2").arg(locale.toString(qulonglong(line + 1)), locale.toString(qulonglong(column)))
                         .toNSString()
               brief:nil
               label:tr("Line %1, column %2").arg(line + 1).arg(column).toNSString()
                menu:NO];

        // The selection: every range of it, as an Option-drag makes several.
        qint64 selectedUnits = 0;
        qint64 selectedLines = 0;
        for (NSValue *value in tv.selectedRanges) {
            const NSRange r = NSIntersectionRange(value.rangeValue, NSMakeRange(0, length));
            if (!r.length)
                continue;
            selectedUnits += qint64(r.length);
            selectedLines += qint64(lines.lineOf(NSMaxRange(r) - 1) - lines.lineOf(r.location) + 1);
        }
        const qint64 totalLines = qint64(lines.count());
        const bool counted = m_characters >= 0;
        const auto number = [&](qint64 n) { return locale.toString(n); };
        QString full, brief, label;
        if (!selectedUnits) {
            const QString lineText = totalLines == 1 ? tr("1 line") : tr("%1 lines").arg(number(totalLines));
            full = counted ? tr("%1 characters, %2 words, %3").arg(number(m_characters), number(m_words), lineText)
                           : lineText;
            brief = lineText;
            label = full;
        } else {
            qint64 characters = selectedUnits, words = -1;
            if (NSUInteger(selectedUnits) <= CountNowLimit) {
                TextCounts sum;
                for (NSValue *value in tv.selectedRanges) {
                    const NSRange r = NSIntersectionRange(value.rangeValue, NSMakeRange(0, length));
                    if (!r.length)
                        continue;
                    const TextCounts c = countText(string, r, m_inParts);
                    sum.characters += c.characters;
                    sum.words += c.words;
                }
                characters = sum.characters;
                words = sum.words;
            }
            // Longer, its UTF-16 units stand for its characters (an emoji
            // is two), and its words are not counted: no wait at each
            // change of a long selection.
            const QString of = counted ? tr("%1 of %2 characters").arg(number(characters), number(m_characters))
                                       : tr("%1 characters").arg(number(characters));
            QStringList parts{of};
            if (words >= 0) {
                parts << (counted ? tr("%1 of %2 words").arg(number(words), number(m_words))
                                  : tr("%1 words").arg(number(words)));
            }
            parts << tr("%1 of %2 lines").arg(number(selectedLines), number(totalLines));
            full = parts.join(QStringLiteral(", "));
            brief = of;
            label = tr("Selected: %1").arg(full);
        }
        [h setStatus:StatusCounts text:full.toNSString() brief:brief.toNSString() label:label.toNSString() menu:NO];
        [h layoutStatus];
    }
}

// The text's characters and words: at once for a short text; else off the
// main thread on a copy, once the edits have paused, so that typing in a
// long file never waits on a count. A count of a text since edited is
// dropped.
void FilePaneView::countSoon()
{
    if (m_tearingDown || m_kind != QLatin1String("text") || !m_host->textView)
        return;
    if (m_characters >= 0 && m_countedGeneration == m_textGeneration)
        return;
    @autoreleasepool {
        NSString *string = m_host->storage.string;
        if (string.length <= CountNowLimit) {
            m_countTimer->stop();
            const TextCounts counts = countText(string, NSMakeRange(0, string.length), m_inParts);
            m_characters = counts.characters;
            m_words = counts.words;
            m_countedGeneration = m_textGeneration;
            return;
        }
    }
    m_countTimer->start(CountPause);
}

void FilePaneView::showCounts()
{
    if (m_tearingDown || m_kind != QLatin1String("text") || !m_host->textView)
        return;
    @autoreleasepool {
        NSString *copy = [[m_host->storage.string copy] autorelease];
        const quint64 generation = m_textGeneration;
        const bool inParts = m_inParts;
        QPointer<FilePaneView> self(this);
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            const TextCounts counts = countText(copy, NSMakeRange(0, copy.length), inParts);
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!self || self->m_tearingDown || self->m_textGeneration != generation)
                    return;
                self->m_characters = counts.characters;
                self->m_words = counts.words;
                self->m_countedGeneration = generation;
                self->updateCaretStatus();
            });
        });
    }
}

// How the text is indented, found from its first lines; tabs, 4 wide, when
// no line is.
void FilePaneView::detectIndent()
{
    @autoreleasepool {
        const Indentation found = detectIndentation(m_host->storage.string);
        m_indentSpaces = found.found && found.spaces;
        m_indentWidth = m_indentSpaces ? found.width : 4;
    }
}

void FilePaneView::nativeSelectionChanged()
{
    if (m_tearingDown || m_caretPending)
        return;
    m_caretPending = true;
    QMetaObject::invokeMethod(this, [this] { updateCaretStatus(); }, Qt::QueuedConnection);
}

QList<FilePaneView::StatusChoice> FilePaneView::statusChoices(int item) const
{
    QList<StatusChoice> out;
    const auto add = [&](const QString &title, const QString &value, bool checked) {
        StatusChoice c;
        c.title = title;
        c.value = value;
        c.checked = checked;
        out << c;
    };
    const auto separator = [&] {
        StatusChoice c;
        c.kind = StatusChoice::Separator;
        out << c;
    };
    const auto header = [&](const QString &title) {
        StatusChoice c;
        c.kind = StatusChoice::Header;
        c.title = title;
        out << c;
    };
    if (item == StatusLanguage) {
        const auto &names = languageNames();
        for (qsizetype i = 0; i < names.size(); ++i) {
            add(names[i].second, names[i].first, names[i].first == m_language);
            if (i == 0)
                separator();
        }
    } else if (item == StatusEncoding) {
        header(tr("Save With Encoding"));
        const unsigned long current = m_encoding ? m_encoding : NSUTF8StringEncoding;
        for (const EncodingChoice &e : encodingChoices) {
            const bool utf32 = e.encoding == NSUTF32LittleEndianStringEncoding
                || e.encoding == NSUTF32BigEndianStringEncoding;
            if (utf32 && e.encoding != current)
                continue;   // offered only to a file that has it
            const bool isCurrent = e.encoding == current && (e.encoding != NSUTF8StringEncoding || e.bom == m_bom);
            add(encodingName(e.encoding, e.bom), QString::fromLatin1(e.value), isCurrent);
        }
    } else if (item == StatusEnding) {
        header(tr("Save With Line Endings"));
        add(tr("LF (macOS, Linux)"), QStringLiteral("lf"), m_lineEnding == QLatin1String("\n"));
        add(tr("CRLF (Windows)"), QStringLiteral("crlf"), m_lineEnding == QLatin1String("\r\n"));
        add(tr("CR (classic Mac OS)"), QStringLiteral("cr"), m_lineEnding == QLatin1String("\r"));
    } else if (item == StatusTheme) {
        // This file's, while the app runs; its group's are Settings > Editor's.
        header(tr("Colors for This File"));
        const QString current = themeChoice();
        for (const ColorTheme &t : colorThemes())
            add(tr(t.name), QLatin1String(t.id), current == QLatin1String(t.id));
        separator();
        add(tr("As in Settings › Editor"), QStringLiteral("group"), false);
        out.last().enabled = !m_fileTheme.isEmpty();
    } else if (item == StatusIndent) {
        add(tr("Indent Using Spaces"), QStringLiteral("spaces"), m_indentSpaces);
        add(tr("Indent Using Tabs"), QStringLiteral("tabs"), !m_indentSpaces);
        separator();
        header(m_indentSpaces ? tr("Indent Width") : tr("Tab Width"));
        for (int width : {2, 3, 4, 8})
            add(QString::number(width), QString::number(width), width == m_indentWidth);
    }
    return out;
}

void FilePaneView::nativeStatusChoice(int item, const QString &value)
{
    if (m_tearingDown || m_kind != QLatin1String("text") || !m_host->textView)
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (item == StatusLanguage) {
            if (value == m_language)
                return;
            m_language = value;
            m_languageChosen = true;
            if (!m_path.isEmpty())
                chosenLanguages().insert(m_path, value);
            // The old language's colors go everywhere, not only where
            // they are about to be drawn again.
            [h->textView.layoutManager removeTemporaryAttribute:NSForegroundColorAttributeName
                                              forCharacterRange:NSMakeRange(0, h->storage.length)];
            emit kindChanged();
            applyAppearance();   // its group's colors
            updateStatus();
            emit appearanceChanged();
        } else if (item == StatusTheme) {
            const QString theme = value == QLatin1String("group") ? QString() : value;
            if (theme == m_fileTheme)
                return;
            m_fileTheme = theme;
            keepChosenColors();
            applyAppearance();
            updateStatus();
            emit appearanceChanged();
        } else if (item == StatusEncoding || item == StatusEnding) {
            if (m_readOnly)
                return;
            unsigned long encoding = m_encoding ? m_encoding : NSUTF8StringEncoding;
            bool bom = m_bom;
            QString ending = m_lineEnding;
            if (item == StatusEnding) {
                ending = value == QLatin1String("crlf") ? QStringLiteral("\r\n")
                    : value == QLatin1String("cr")      ? QStringLiteral("\r")
                                                        : QStringLiteral("\n");
            } else {
                for (const EncodingChoice &e : encodingChoices) {
                    if (value != QLatin1String(e.value))
                        continue;
                    // UTF-16 or -32 chosen again keeps its mark, or its lack.
                    bom = e.encoding == encoding && e.encoding != NSUTF8StringEncoding ? m_bom : e.bom;
                    encoding = e.encoding;
                }
                if (![h->storage.string canBeConvertedToEncoding:NSStringEncoding(encoding)]) {
                    showNotice(Notice::Message, tr("%1 cannot hold some of the text's characters: the encoding is "
                                                   "unchanged.").arg(encodingName(encoding, bom)));
                    return;
                }
            }
            setTextFormat(encoding, bom, ending);
        } else if (item == StatusIndent) {
            if (value == QLatin1String("spaces") || value == QLatin1String("tabs")) {
                m_indentSpaces = value == QLatin1String("spaces");
            } else {
                m_indentWidth = std::clamp(value.toInt(), 1, 16);
                applyAppearance();   // the tab stops
            }
            updateStatus();
        }
    }
}

// The encoding and line endings the text is saved with: an edit, undone
// as one, that marks the text changed until it is saved with them.
void FilePaneView::setTextFormat(unsigned long encoding, bool bom, const QString &ending)
{
    if (encoding == m_encoding && bom == m_bom && ending == m_lineEnding)
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        const unsigned long oldEncoding = m_encoding;
        const bool oldBom = m_bom;
        const QString oldEnding = m_lineEnding;
        // Not retained by the block (MRC, __block): the host owns the undo
        // manager that holds the block.
        __block CRTFilePaneHost *host = h;
        [h->textView breakUndoCoalescing];   // its own step, not the typing's before it
        [h->undo registerUndoWithTarget:h handler:^(id) {
            if (host->owner)
                host->owner->setTextFormat(oldEncoding, oldBom, oldEnding);
        }];
        [h->undo setActionName:ending != oldEnding ? @"Line Endings" : @"Encoding"];
        m_encoding = encoding;
        m_bom = bom;
        m_lineEnding = ending;
    }
    updateStatus();
}

// ---- syntax colors ------------------------------------------------------------

void FilePaneView::highlightSoon()
{
    if (m_highlightPending || m_tearingDown)
        return;
    m_highlightPending = true;
    QMetaObject::invokeMethod(this, [this] {
        m_highlightPending = false;
        highlightVisible();
    }, Qt::QueuedConnection);
}

// A glyph of `line`, a line fragment, at most some letters from x: its place
// guessed from where the glyphs either side are, every other time the one
// halfway. NSLayoutManager's own glyphIndexForPoint goes through all of them
// (measured: 0.35 s in a line of 3 million).
static NSUInteger glyphNear(NSLayoutManager *layout, NSRange line, CGFloat x)
{
    NSUInteger low = line.location, high = NSMaxRange(line) - 1;
    CGFloat lowX = [layout locationForGlyphAtIndex:low].x, highX = [layout locationForGlyphAtIndex:high].x;
    for (bool guess = true; high - low > 10; guess = !guess) {
        const double part = guess && highX != lowX ? std::clamp((x - lowX) / (highX - lowX), 0.0, 1.0) : 0.5;
        const NSUInteger at = low + 1 + NSUInteger(part * (high - low - 2));
        const CGFloat atX = [layout locationForGlyphAtIndex:at].x;
        if (std::abs(atX - x) < 100)
            return at;
        const bool before = (atX < x) == (lowX < highX);   // a right-to-left line's go down
        (before ? low : high) = at;
        (before ? lowX : highX) = atX;
    }
    return low;
}

void FilePaneView::highlightVisible()
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        NSTextView *tv = h->textView;
        if (m_kind != QLatin1String("text") || !tv || h.hidden)
            return;
        NSString *string = h->storage.string;
        const NSUInteger length = string.length;
        auto layout = static_cast<CRTFileLayoutManager *>(tv.layoutManager);
        if (!length)
            return;
        const NSPoint origin = tv.textContainerOrigin;
        const NSRect visible = NSOffsetRect(tv.visibleRect, -origin.x, -origin.y);
        const NSRange glyphs = [layout glyphRangeForBoundingRect:visible inTextContainer:tv.textContainer];
        const NSRange chars = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:nullptr];
        const NSRange whole = [string lineRangeForRange:chars];
        const NSUInteger from = std::max(whole.location, chars.location > LineCap ? chars.location - LineCap : 0);
        const NSUInteger to = std::min(NSMaxRange(whole), NSMaxRange(chars) + LineCap);
        if (to <= from)
            return;
        const NSRange range = NSMakeRange(from, to - from);
        [layout removeTemporaryAttribute:NSForegroundColorAttributeName forCharacterRange:range];
        const Syntax *syntax = syntaxFor(m_language);
        const bool xml = m_language == QLatin1String("xml") || m_language == QLatin1String("html");
        const bool markdown = m_language == QLatin1String("markdown");
        if (!syntax && !xml && !markdown)
            return;
        std::vector<unichar> buffer(range.length);
        [string getCharacters:buffer.data() range:range];
        // Whether the range begins inside what opened above it.
        const NSRange before = NSMakeRange(from > LookBack ? from - LookBack : 0, from > LookBack ? LookBack : from);
        const auto lastBefore = [&](NSString *s, NSStringCompareOptions options = 0) {
            return before.length ? [string rangeOfString:s options:NSBackwardsSearch | options range:before].location
                                 : NSNotFound;
        };
        const auto after = [](NSUInteger a, NSUInteger b) {
            return a != NSNotFound && (b == NSNotFound || a > b);
        };
        std::vector<Span> spans;
        if (xml) {
            int state = 0;
            bool inBlock = false;
            // The last <script>, <style> or PHP above that did not close.
            NSUInteger embed = NSNotFound;
            int embedState = 0;
            const NSUInteger script = lastBefore(@"<script", NSCaseInsensitiveSearch);
            if (after(script, lastBefore(@"</script", NSCaseInsensitiveSearch))) {
                embed = script;
                embedState = 3;
            }
            const NSUInteger style = lastBefore(@"<style", NSCaseInsensitiveSearch);
            if (after(style, lastBefore(@"</style", NSCaseInsensitiveSearch)) && after(style, embed)) {
                embed = style;
                NSString *tag = [string substringWithRange:NSMakeRange(style, std::min<NSUInteger>(200, length - style))];
                const NSUInteger close = [tag rangeOfString:@">"].location;
                tag = [(close == NSNotFound ? tag : [tag substringToIndex:close]) lowercaseString];
                const bool sass = [tag containsString:@"scss"] || [tag containsString:@"sass"] || [tag containsString:@"less"];
                embedState = sass ? 5 : 4;
            }
            NSUInteger php = lastBefore(@"<?php", NSCaseInsensitiveSearch);
            if (const NSUInteger echo = lastBefore(@"<?="); after(echo, php))
                php = echo;
            if (after(php, lastBefore(@"?>")) && after(php, embed)) {
                embed = php;
                embedState = 6;
            }
            const NSUInteger comment = lastBefore(@"<!--");
            const bool inComment = after(comment, lastBefore(@"-->"));
            if (embed != NSNotFound && !(inComment && comment > embed)) {
                // In the code, once its tag has closed; PHP's has no tag.
                if (embedState == 6 || after(lastBefore(@">"), embed)) {
                    state = embedState;
                    const NSUInteger open = lastBefore(@"/*");
                    inBlock = after(open, lastBefore(@"*/")) && open > embed;
                } else {
                    state = 2;
                }
            } else if (inComment) {
                state = 1;
            } else {
                const NSUInteger open = lastBefore(@"<");
                if (after(open, lastBefore(@">")) && open + 1 < length) {
                    const unichar next = [string characterAtIndex:open + 1];
                    state = next == '!' || next == '?' ? 0 : 2;
                }
            }
            scanXml(buffer.data(), range.length, state, inBlock, spans);
        } else if (markdown) {
            bool inFence = false;
            if (before.length) {
                NSUInteger at = before.location;
                while (true) {
                    const NSRange found = [string rangeOfString:@"\n```" options:0
                                                          range:NSMakeRange(at, NSMaxRange(before) - at)];
                    if (found.location == NSNotFound)
                        break;
                    inFence = !inFence;
                    at = NSMaxRange(found);
                }
            }
            scanMarkdown(buffer.data(), range.length, inFence, spans);
        } else {
            // The block comment above that opened last and did not close. One
            // that opens and closes alike (Smalltalk's "...") is told only by
            // counting, which is not done; a nested one counts as one deep.
            int inBlock = 0;
            NSUInteger openedAt = NSNotFound;
            for (size_t k = 0; k < syntax->blocks.size(); ++k) {
                const BlockComment &bl = syntax->blocks[k];
                if (bl.open == bl.close)
                    continue;
                const QString prefix = bl.lineStart ? QStringLiteral("\n") : QString();
                NSUInteger open = lastBefore((prefix + bl.open).toNSString());
                if (open == NSNotFound && bl.lineStart && before.length && before.location == 0
                    && [string hasPrefix:bl.open.toNSString()])
                    open = 0;   // the file's first line, with no "\n" before it
                if (after(open, lastBefore((prefix + bl.close).toNSString())) && after(open, openedAt)) {
                    openedAt = open;
                    inBlock = int(k) + 1;
                }
            }
            scanCode(*syntax, buffer.data(), range.length, inBlock, spans);
        }
        NSColor *colors[StyleCount];
        for (int s = 0; s < StyleCount; ++s)
            colors[s] = s < m_styleColors.size() && m_styleColors[s].isValid() ? nsColor(m_styleColors[s]) : nil;
        std::vector<NSRange> shown;   // what gets its colors, line by line
        std::vector<NSRange> *lines = &shown;
        [layout enumerateLineFragmentsForGlyphRange:glyphs
                                         usingBlock:^(NSRect rect, NSRect, NSTextContainer *, NSRange line, BOOL *) {
            if (line.length > 2 * ColorCap) {
                const NSUInteger middle = glyphNear(layout, line, NSMidX(visible) - NSMinX(rect));
                line = NSIntersectionRange(line, NSMakeRange(middle > ColorCap ? middle - ColorCap : 0, 2 * ColorCap));
            }
            lines->push_back([layout characterRangeForGlyphRange:line actualGlyphRange:nullptr]);
        }];
        layout->coloring = YES;
        for (const Span &span : spans) {
            const NSRange place = NSMakeRange(from + span.at, span.length);
            const auto line = std::partition_point(shown.begin(), shown.end(), [&](const NSRange &r) {
                return NSMaxRange(r) <= place.location;
            });
            NSColor *color = colors[span.style];
            if (color && line != shown.end() && NSMaxRange(place) > line->location)
                [layout addTemporaryAttribute:NSForegroundColorAttributeName value:color forCharacterRange:place];
        }
        layout->coloring = NO;
        [layout invalidateDisplayForCharacterRange:range];
    }
}

// ---- saving -------------------------------------------------------------------

// The answer to `alert`, a question of a pane's; while one is up already, any
// pane's, it is not shown, and taken as cancelled. The alert runs an event
// loop, in which another save, a close or a quit can come to ask as well, and
// the pane itself can go.
static NSModalResponse runQuestion(NSAlert *alert)
{
    static bool up = false;
    if (up)
        return NSModalResponseCancel;   // no button's: they count from 1000
    const QScopedValueRollback shown(up, true);
    return [alert runModal];
}

// Not m_kind alone: an HTML or SVG file's text stays in the editor, edits and
// all, while its preview shows, unless it was never shown.
bool FilePaneView::holdsText() const
{
    return m_host->textView
        && (m_kind == QLatin1String("text") || (m_kind == QLatin1String("web") && m_textLoadedFor == m_path));
}

bool FilePaneView::save()
{
    if (!holdsText())
        return false;
    if (m_readOnly) {
        showNotice(Notice::Error, m_inParts ? tr("The file is open read-only: its lines are too long to show whole.")
                                            : tr("The file is open read-only: it is over %1.")
                                                  .arg(QLocale().formattedDataSize(EditableLimit)));
        return false;
    }
    if (m_path.isEmpty())
        return saveAs();
    return writeText(m_path);
}

bool FilePaneView::saveAs()
{
    if (!holdsText() || m_readOnly)
        return false;
    QString target;
    QPointer<FilePaneView> self(this);
    @autoreleasepool {
        NSSavePanel *panel = [NSSavePanel savePanel];
        panel.canCreateDirectories = YES;
        panel.showsTagField = NO;
        panel.extensionHidden = NO;
        panel.nameFieldStringValue = (m_path.isEmpty() ? tr("Untitled.txt") : QFileInfo(m_path).fileName()).toNSString();
        const QString folder = m_path.isEmpty() ? QDir::homePath() : QFileInfo(m_path).absolutePath();
        panel.directoryURL = [NSURL fileURLWithPath:folder.toNSString() isDirectory:YES];
        if ([panel runModal] != NSModalResponseOK || !panel.URL || !self)
            return false;   // or the pane went meanwhile
        target = QString::fromNSString(panel.URL.path);
    }
    return saveTo(target);
}

bool FilePaneView::saveTo(const QString &target, QString *why)
{
    if (!writeText(target, why, true))
        return false;
    if (target != m_path) {
        // An AI tool's is at the place the path says (writeText), whatever link
        // was put there since.
        const QString real = realPath(target);
        takePath(target, why && isLinked(target, real) ? target : real);
    }
    return true;
}

// Whether another program left the file shown, as it is on disk `now`, with
// something that writing `data` over it would lose. Looked at there, not
// taken from the notice bar, which comes once the file's events settle. Not
// one that is gone, nor one only touched or written again as it was: the
// bytes the text was read from or saved as still, or those of `data`. Another
// file its path leads to by now is always told.
bool FilePaneView::changedOnDisk(NSData *data, DiskVersion *now)
{
    const std::optional<DiskVersion> found = diskVersion(m_path);
    if (!found || *found == m_textDisk)
        return false;
    const QString real = realPath(m_path);
    if (!isElsewhere(real) && (found->size <= EditableLimit || found->size == qint64(data.length))) {
        struct stat st;
        NSData *there = [openedFile(real, &st, nullptr) readDataToEndOfFileAndReturnError:nil];
        if (there && ([there isEqualToData:data] || digestOf(there) == m_textDigest)) {
            m_textDisk = *found;
            return false;
        }
    }
    *now = *found;
    return true;
}

// The question before the text is written over `theirs`, the file as another
// program left it. True for Save Anyway: that version may be written over
// from then on, as after Keep Mine, and no later one. Reload reads the file
// again, and Cancel leaves all as it is. False too when the pane went while
// it was asked: nothing of it can be used then.
bool FilePaneView::askToReplace(const DiskVersion &theirs)
{
    QPointer<FilePaneView> self(this);
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        const QString real = realPath(m_path);
        if (isElsewhere(real)) {
            alert.messageText = tr("“%1” now leads to another file.").arg(title()).toNSString();
            alert.informativeText = tr("If you save anyway, your version replaces that file, “%1”. Reload shows it "
                                       "here in place of your edits, and Undo brings your edits back.")
                                        .arg(shownPath(real)).toNSString();
        } else {
            alert.messageText = tr("“%1” was changed elsewhere since you opened it.").arg(title()).toNSString();
            alert.informativeText = tr("Another program, or another pane, changed the file. If you save anyway, your "
                                       "version replaces those changes. Reload shows the changed file here in place "
                                       "of your edits, and Undo brings your edits back.").toNSString();
        }
        // Return is Reload, which Undo takes back: what Save Anyway writes
        // over is gone.
        [alert addButtonWithTitle:tr("Reload").toNSString()];
        [alert addButtonWithTitle:tr("Cancel").toNSString()];
        [alert addButtonWithTitle:tr("Save Anyway").toNSString()];
        const NSModalResponse response = runQuestion(alert);
        if (!self)
            return false;
        if (response == NSAlertThirdButtonReturn) {
            m_textDisk = theirs;
            return true;
        }
        if (response == NSAlertFirstButtonReturn) {
            if (diskVersion(m_path))
                reload();
            else
                checkDisk();   // deleted meanwhile: the edits are all there is of it
        }
    }
    return false;
}

bool FilePaneView::writeText(const QString &target, QString *why, bool replace)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        NSString *text = h->storage.string;
        // A paste may have brought other line endings: all are the file's.
        if ([text rangeOfString:@"\r"].location != NSNotFound) {
            text = [text stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
            text = [text stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        }
        if (m_lineEnding != QLatin1String("\n"))
            text = [text stringByReplacingOccurrencesOfString:@"\n" withString:m_lineEnding.toNSString()];
        NSStringEncoding encoding = m_encoding ? NSStringEncoding(m_encoding) : NSUTF8StringEncoding;
        const QString wanted = encodingName(encoding, m_bom);
        bool bom = m_bom;
        NSMutableData *data = [NSMutableData data];
        NSData *body = [text dataUsingEncoding:encoding allowLossyConversion:NO];
        bool fellBack = false;
        if (!body) {
            // Characters the file's encoding cannot hold: UTF-8 instead.
            encoding = NSUTF8StringEncoding;
            body = [text dataUsingEncoding:encoding];
            fellBack = true;
            bom = false;
        }
        if (bom) {
            static const unsigned char utf8[] = {0xEF, 0xBB, 0xBF}, le16[] = {0xFF, 0xFE}, be16[] = {0xFE, 0xFF},
                                       le32[] = {0xFF, 0xFE, 0, 0}, be32[] = {0, 0, 0xFE, 0xFF};
            if (encoding == NSUTF8StringEncoding)
                [data appendBytes:utf8 length:3];
            else if (encoding == NSUTF16LittleEndianStringEncoding)
                [data appendBytes:le16 length:2];
            else if (encoding == NSUTF16BigEndianStringEncoding)
                [data appendBytes:be16 length:2];
            else if (encoding == NSUTF32LittleEndianStringEncoding)
                [data appendBytes:le32 length:4];
            else if (encoding == NSUTF32BigEndianStringEncoding)
                [data appendBytes:be32 length:4];
        }
        [data appendData:body];

        DiskVersion theirs;
        if (target == m_path && !replace && changedOnDisk(data, &theirs)) {
            if (why) {
                *why = QStringLiteral("the file was changed on disk since the pane read or saved it, so it was not "
                                      "saved: file_pane_reload reads it again (with discard true, over the changes "
                                      "not saved), or give replace true to write over it");
                return false;
            }
            // Saved from the start once answered: while it was asked the
            // text can have changed, or the file have been reloaded, deleted
            // or changed again, which asks again.
            return askToReplace(theirs) && save();
        }

        // Written where a link leads, also when the file it leads to is gone,
        // but for an AI tool, whose save goes through none (agentSave); written
        // whole beside it and moved over it, so a failure leaves the file as it
        // was.
        const auto links = why ? FileSave::Links::Refuse : FileSave::Links::Follow;
        const QFileInfo info(target);
        const QString place = !why && info.isSymLink() && !info.exists() ? info.symLinkTarget() : target;
        if (info.exists() && !info.isWritable()) {
            const QString said = tr("“%1” cannot be written: you do not have permission. Save As… to keep "
                                    "the edits elsewhere.").arg(info.fileName());
            showNotice(Notice::Error, said);
            if (why)
                *why = said;
            return false;
        }
        FileSave file;
        std::string problem;
        if (!file.open(QFile::encodeName(place).toStdString(), true, problem, links)
            || !file.write(data.bytes, data.length, problem) || !file.close(problem) || !file.commit(problem)) {
            const QString said = tr("“%1” was not saved: %2").arg(info.fileName(), QString::fromStdString(problem));
            showNotice(Notice::Error, said);
            if (why)
                *why = said;
            return false;
        }
        m_encoding = encoding;
        m_bom = bom;
        m_textDisk = diskVersion(target).value_or(DiskVersion());
        m_textDigest = digestOf(data);
        [h->textView breakUndoCoalescing];
        m_savedCount = m_changeCount;
        setModified(false);
        if (target == m_path) {
            if (!why)
                followPath(true);
            rememberDiskState();
            watch();
            if (m_kind == QLatin1String("web"))
                reloadShown();   // the page is the file as saved now
        }
        if (fellBack)
            showNotice(Notice::Message, tr("Saved as UTF-8: the text has characters %1 cannot hold.").arg(wanted));
        else if (m_notice == Notice::Changed || m_notice == Notice::Deleted || m_notice == Notice::Error
                 || (m_notice == Notice::Message && m_kind == QLatin1String("web")))
            clearNotice();   // a preview's message: that it does not show the edits
        updateStatus();
        return true;
    }
}

int FilePaneView::askToSave()
{
    if (!m_modified || !holdsText())
        return 1;
    QPointer<FilePaneView> self(this);
    @autoreleasepool {
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.messageText = tr("Do you want to save the changes you made to “%1”?").arg(title()).toNSString();
        alert.informativeText = tr("Your changes will be lost if you don’t save them.").toNSString();
        [alert addButtonWithTitle:tr("Save").toNSString()];
        [alert addButtonWithTitle:tr("Cancel").toNSString()];
        NSButton *dontSave = [alert addButtonWithTitle:tr("Don’t Save").toNSString()];
        dontSave.keyEquivalent = @"d";
        dontSave.keyEquivalentModifierMask = NSEventModifierFlagCommand;
        const NSModalResponse response = runQuestion(alert);
        if (!self)
            return -1;   // the pane went meanwhile
        if (response == NSAlertFirstButtonReturn)
            return save() ? 1 : -1;
        if (response == NSAlertThirdButtonReturn)
            return 0;
        return -1;
    }
}

// ---- the file on disk ------------------------------------------------------------

void FilePaneView::rememberDiskState()
{
    const std::optional<DiskVersion> now = diskVersion(m_path);
    m_diskGone = !now && !m_path.isEmpty();
    if (now)
        m_disk = *now;
}

// A source on the main queue calling nativeFileEvent for `events` of the
// file or folder at `path`; null when it is neither, or cannot be opened.
static void *watchPath(const QByteArray &path, unsigned long events, FilePaneView *view)
{
    // A pipe or a device is not opened: that can wait for its other end
    // (measured), and a pipe's writer would write to no one.
    struct stat st;
    if (::stat(path.constData(), &st) != 0 || !(S_ISREG(st.st_mode) || S_ISDIR(st.st_mode)))
        return nullptr;
    const int fd = ::open(path.constData(), O_EVTONLY);
    if (fd < 0)
        return nullptr;
    dispatch_source_t source = dispatch_source_create(DISPATCH_SOURCE_TYPE_VNODE, uintptr_t(fd), events,
                                                      dispatch_get_main_queue());
    if (!source) {
        ::close(fd);
        return nullptr;
    }
    // The main queue is the GUI thread's; a handler queued before the source
    // is cancelled does not run after (unwatch, on the same thread).
    QPointer<FilePaneView> self(view);
    dispatch_source_set_event_handler(source, ^{
        if (self)
            self->nativeFileEvent();
    });
    dispatch_source_set_cancel_handler(source, ^{
        ::close(fd);
    });
    dispatch_resume(source);
    return (void *)source;
}

static void unwatchPath(void *&watched)
{
    if (!watched)
        return;
    dispatch_source_t source = (dispatch_source_t)watched;
    watched = nullptr;
    dispatch_source_cancel(source);
    dispatch_release(source);
}

// The file, and the folder it is in: a save that writes a new file and
// moves it over this one (most editors' and AI tools'), or deletes it and
// writes it again, changes the folder, and the path is what is looked at
// (checkDisk), not the file first opened.
void FilePaneView::watch()
{
    unwatch();
    if (m_path.isEmpty())
        return;
    const QByteArray path = QFile::encodeName(m_path);
    char resolved[PATH_MAX];
    const QByteArray real = ::realpath(path.constData(), resolved) ? QByteArray(resolved) : path;
    const qsizetype slash = real.lastIndexOf('/');
    if (slash >= 0)
        m_watchFolderSource = watchPath(slash ? real.left(slash) : QByteArray("/"),
                                        DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME
                                            | DISPATCH_VNODE_REVOKE, this);
    m_watchSource = watchPath(path,
                              DISPATCH_VNODE_WRITE | DISPATCH_VNODE_DELETE | DISPATCH_VNODE_RENAME
                                  | DISPATCH_VNODE_EXTEND | DISPATCH_VNODE_ATTRIB | DISPATCH_VNODE_LINK
                                  | DISPATCH_VNODE_REVOKE, this);
    if (!m_watchSource)
        m_diskTimer->start(2000);   // gone: looked for again, its folder may be too
}

void FilePaneView::unwatch()
{
    unwatchPath(m_watchSource);
    unwatchPath(m_watchFolderSource);
}

bool FilePaneView::isElsewhere(const QString &real) const
{
    return isLinked(m_realPath, real) && isLinked(m_path, real);
}

QString FilePaneView::followPath(bool byPerson)
{
    const QString real = realPath(m_path);
    if (real == m_realPath || !diskVersion(real))
        return {};   // the same, or gone, to come back where it was
    if (isElsewhere(real)) {
        if (!byPerson)
            return real;
        emit personOpenedFile();
    }
    m_realPath = real;
    emit pathChanged();
    return {};
}

QString FilePaneView::linkedTo() const
{
    return isLinked(m_path, m_realPath) ? m_realPath : QString();
}

void FilePaneView::nativeFileEvent()
{
    if (m_tearingDown)
        return;
    // Another program's save is often several events (a write, or a new file
    // moved over this one): checked once they settle, but within a second
    // of the first, in a folder something keeps writing in.
    const bool settling = m_diskTimer->isActive() && m_diskTimer->interval() == DiskSettle;
    if (!settling)
        m_diskBurst.start();
    if (!settling || m_diskBurst.elapsed() < 1000)
        m_diskTimer->start(DiskSettle);
}

void FilePaneView::checkDisk()
{
    if (m_path.isEmpty() || m_tearingDown)
        return;
    const std::optional<DiskVersion> now = diskVersion(m_path);
    const QString elsewhere = now ? followPath(false) : QString();
    if (!now || !elsewhere.isEmpty()) {
        // Said once for nothing there, and for each version of another file.
        const DiskVersion there = now.value_or(DiskVersion());
        if (!m_diskGone || !(there == m_diskNoticed)) {
            m_diskGone = true;
            m_diskNoticed = there;
            watch();   // the folder, for it to come back, and the other file
            if (now)
                showNotice(Notice::Changed, tr("“%1” now leads to another file, not opened: %2")
                                                .arg(title(), shownPath(elsewhere)));
            else
                showNotice(Notice::Deleted, tr("“%1” was deleted or moved away on disk.").arg(title()));
        }
        m_diskTimer->start(2000);
        return;
    }
    const bool wasGone = m_diskGone;
    m_diskGone = false;
    // A new file in its place, or the one gone back: watched again.
    if (wasGone || now->inode != m_disk.inode || !m_watchSource)
        watch();
    if (*now == m_disk) {
        if (wasGone && (m_notice == Notice::Changed || m_notice == Notice::Deleted))
            clearNotice();   // back as it was
        return;
    }
    if (m_modified && holdsText()) {
        // A preview over the edits shows the file as it is there now, loaded
        // once for each version of it.
        if (m_kind != QLatin1String("text") && !(*now == m_diskNoticed))
            reloadShown();
        m_diskNoticed = *now;
        showNotice(Notice::Changed, tr("“%1” changed on disk, and has edits here.").arg(title()));
        return;
    }
    // A text too large to edit is loaded anew, all of it, not only the lines
    // that changed (reloadText): one that keeps growing, such as a log, only
    // so often, as each time holds the app up.
    if (m_kind == QLatin1String("text") && m_readOnly) {
        const qint64 wait = LargeReload - m_textRead.elapsed();
        if (wait > 0) {
            m_diskTimer->start(int(wait));
            return;
        }
    }
    // Nothing here to lose: read again, the caret kept, and the scroll unless
    // what changed is out of view.
    reloadFromDisk();
}

// `text` cut after each line feed, the last piece what follows the last
// one: the pieces put together are the text.
static NSArray<NSString *> *linePieces(NSString *text)
{
    NSMutableArray<NSString *> *pieces = [NSMutableArray array];
    const NSUInteger length = text.length;
    NSUInteger at = 0;
    while (at < length) {
        const NSRange feed = [text rangeOfString:@"\n" options:NSLiteralSearch range:NSMakeRange(at, length - at)];
        const NSUInteger end = feed.location == NSNotFound ? length : NSMaxRange(feed);
        [pieces addObject:[text substringWithRange:NSMakeRange(at, end - at)]];
        at = end;
    }
    return pieces;
}

// `edit` as one step of the editor's undo, named `name`, in a group of its
// own that closes as it returns (counted then: undoClosedGroup), not in one
// of an event's: measured, an event's group opened outside an event (from a
// timer, or a socket) stays open until the next event comes, and one closed
// by hand throws when that event's end comes. Within a group still open,
// it closes with that one.
static void undoableStep(NSUndoManager *undo, NSString *name, void (^edit)(void))
{
    const BOOL byEvent = undo.groupsByEvent;
    undo.groupsByEvent = NO;
    [undo beginUndoGrouping];
    edit();
    [undo setActionName:name];
    [undo endUndoGrouping];
    undo.groupsByEvent = byEvent;
}

namespace {
// Lines [oldFrom, oldTo) of the text before, lines [newFrom, newTo) of it
// after.
struct LineHunk
{
    NSUInteger oldFrom, oldTo, newFrom, newTo;
};
} // namespace

// What changed from lines `before` to lines `after`, in order: the lines
// alike at both ends left out, the rest compared line by line
// (NSOrderedCollectionDifference) unless that is over a few thousand lines
// or comes to over a couple of hundred places, which are then one.
static std::vector<LineHunk> lineHunks(NSArray<NSString *> *before, NSArray<NSString *> *after)
{
    const NSUInteger n = before.count, m = after.count;
    NSUInteger head = 0;
    while (head < n && head < m && [before[head] isEqualToString:after[head]])
        ++head;
    NSUInteger tail = 0;
    while (tail < n - head && tail < m - head && [before[n - 1 - tail] isEqualToString:after[m - 1 - tail]])
        ++tail;
    const LineHunk whole{head, n - tail, head, m - tail};
    if (whole.oldFrom == whole.oldTo && whole.newFrom == whole.newTo)
        return {};
    if (whole.oldFrom == whole.oldTo || whole.newFrom == whole.newTo
        || (whole.oldTo - whole.oldFrom) + (whole.newTo - whole.newFrom) > 4000)
        return {whole};
    NSArray<NSString *> *a = [before subarrayWithRange:NSMakeRange(whole.oldFrom, whole.oldTo - whole.oldFrom)];
    NSArray<NSString *> *b = [after subarrayWithRange:NSMakeRange(whole.newFrom, whole.newTo - whole.newFrom)];
    NSOrderedCollectionDifference *difference = [b differenceFromArray:a];
    NSMutableIndexSet *removed = [NSMutableIndexSet indexSet], *inserted = [NSMutableIndexSet indexSet];
    for (NSOrderedCollectionChange *change in difference)
        [change.changeType == NSCollectionChangeRemove ? removed : inserted addIndex:change.index];
    std::vector<LineHunk> hunks;
    NSUInteger i = 0, j = 0;
    while (i < a.count || j < b.count) {
        if (i < a.count && j < b.count && ![removed containsIndex:i] && ![inserted containsIndex:j]) {
            ++i;
            ++j;
            continue;
        }
        const NSUInteger fromI = i, fromJ = j;
        while (i < a.count && [removed containsIndex:i])
            ++i;
        while (j < b.count && [inserted containsIndex:j])
            ++j;
        if (i == fromI && j == fromJ)
            return {whole};   // not a difference of these: never left unchanged
        hunks.push_back({whole.oldFrom + fromI, whole.oldFrom + i, whole.newFrom + fromJ, whole.newFrom + j});
        if (hunks.size() > 200)
            return {whole};
    }
    return hunks;
}

// Where `hunks` changed lines `before` to lines `after`, which begin at
// character `at` of the text: for each, the characters of it now from the
// first that differs through the last, none where some were only taken out.
// `appended` is set when all that changed is text added after the last of
// the `length` characters there were; text in an empty file is not.
static std::vector<NSRange> changedPlaces(const std::vector<LineHunk> &hunks, NSArray<NSString *> *before,
                                          NSArray<NSString *> *after, NSUInteger at, NSUInteger length, bool *appended)
{
    std::vector<NSRange> places;
    *appended = false;
    NSUInteger oldLine = 0, newLine = 0, oldAt = at, newAt = at;
    for (const LineHunk &hunk : hunks) {
        for (; oldLine < hunk.oldFrom; ++oldLine)
            oldAt += before[oldLine].length;
        for (; newLine < hunk.newFrom; ++newLine)
            newAt += after[newLine].length;
        const auto joined = [](NSArray<NSString *> *lines, NSUInteger from, NSUInteger to) {
            return [[lines subarrayWithRange:NSMakeRange(from, to - from)] componentsJoinedByString:@""];
        };
        NSString *a = joined(before, hunk.oldFrom, hunk.oldTo), *b = joined(after, hunk.newFrom, hunk.newTo);
        const NSUInteger n = a.length, m = b.length, most = std::min(n, m);
        NSUInteger head = 0, tail = 0;
        while (head < most && [a characterAtIndex:head] == [b characterAtIndex:head])
            ++head;
        while (tail < most - head && [a characterAtIndex:n - 1 - tail] == [b characterAtIndex:m - 1 - tail])
            ++tail;
        places.push_back(NSMakeRange(newAt + head, m - head - tail));
        *appended = hunks.size() == 1 && length && m > n && head == n && oldAt + n == length;
    }
    return places;
}

void FilePaneView::reloadFromDisk()
{
    if (m_tearingDown || m_path.isEmpty())
        return;
    @autoreleasepool {
        const bool text = m_kind == QLatin1String("text");
        if (!(text ? reloadText() : reloadShown())) {
            load(m_path, m_realPath, true);   // another kind of file now, or it cannot be read
            return;
        }
        // The one behind the preview too, which shows next: read anew then
        // when it cannot be changed in place, as one too large to edit.
        if (!text && holdsText() && !reloadText()) {
            m_textLoadedFor.clear();
            setModified(false);
        }
        if (m_notice == Notice::Changed || m_notice == Notice::Deleted || m_notice == Notice::Reordered)
            clearNotice();
        const QString reordered = holdsText() ? reorderedText() : QString();
        if (!reordered.isEmpty())
            showNotice(Notice::Reordered, reordered);
        m_diskGone = false;
        rememberDiskState();
        updateStatus();
    }
}

// The text as it is on disk now, as the lines that changed replaced in the
// editor: an edit of its own, which Undo takes back (to the edits a Reload
// let go, or to the text before another program changed it), the rest of
// the text, the caret and the selection left where they were, and the scroll
// too unless what changed is out of view (followChanges). The text
// cross-faded and the lines changed flashed. False when it is not
// the text of this file shown, editable, or the file is no longer text it
// can show: then loaded anew.
bool FilePaneView::reloadText()
{
    CRTFilePaneHost *h = m_host;
    NSTextView *tv = h->textView;
    if (!tv || m_textLoadedFor != m_path || m_readOnly || !tv.editable)
        return false;
    FileText file;
    QString why;
    if (!readFileText(m_realPath, title(), makeFont(m_fontFamily, m_fontSource, m_fontSize), &file, &why)
        || file.size > EditableLimit || !file.cuts.empty())
        return false;
    NSTextStorage *storage = h->storage;
    // A copy: the storage's string changes with it.
    NSString *before = [[storage.string copy] autorelease];
    NSArray<NSString *> *oldLines = linePieces(before), *newLines = linePieces(file.text);
    const std::vector<LineHunk> hunks = lineHunks(oldLines, newLines);
    m_encoding = file.encoding;
    m_bom = file.bom;
    m_lineEnding = file.ending;
    m_textDisk = file.disk;
    m_textDigest = file.digest;
    if (!hunks.empty()) {
        // Where each line starts, before and after.
        std::vector<NSUInteger> oldStart(oldLines.count + 1, 0), newStart(newLines.count + 1, 0);
        for (NSUInteger i = 0; i < oldLines.count; ++i)
            oldStart[i + 1] = oldStart[i] + oldLines[i].length;
        for (NSUInteger i = 0; i < newLines.count; ++i)
            newStart[i + 1] = newStart[i] + newLines[i].length;
        // A place in the text before, in the text after: moved by the
        // changes above it, kept within a change it was in.
        auto moved = [&](NSUInteger at) {
            NSInteger shift = 0;
            for (const LineHunk &hunk : hunks) {
                const NSUInteger from = oldStart[hunk.oldFrom], to = oldStart[hunk.oldTo];
                if (at < from)
                    break;
                if (at < to) {
                    const NSUInteger into = at - from;
                    return newStart[hunk.newFrom] + std::min(into, newStart[hunk.newTo] - newStart[hunk.newFrom]);
                }
                shift = NSInteger(newStart[hunk.newTo]) - NSInteger(to);
            }
            return NSUInteger(NSInteger(at) + shift);
        };

        const BOOL busy = [h personIsBusy];
        const QScopedValueRollback acted(h->personActed);   // the caret put back is not the person's
        const QScopedValueRollback reloading(h->reloading, YES);
        const TextPlace place = textPlace(tv);

        crossFade(h->textScroll);
        [h endFlash];
        // One step of its own, counted as one as it closes, the text then
        // as on disk: as saved.
        [tv breakUndoCoalescing];
        m_savedCount = m_changeCount + 1;
        undoableStep(h->undo, @"Reload", ^{
            for (auto hunk = hunks.rbegin(); hunk != hunks.rend(); ++hunk) {
                const NSRange range = NSMakeRange(oldStart[hunk->oldFrom], oldStart[hunk->oldTo] - oldStart[hunk->oldFrom]);
                NSString *lines = [[newLines subarrayWithRange:NSMakeRange(hunk->newFrom, hunk->newTo - hunk->newFrom)]
                    componentsJoinedByString:@""];
                if (![tv shouldChangeTextInRange:range replacementString:lines])
                    continue;
                [storage beginEditing];
                [storage replaceCharactersInRange:range withString:lines];
                if (lines.length && tv.typingAttributes)
                    [storage setAttributes:tv.typingAttributes range:NSMakeRange(range.location, lines.length)];
                [storage endEditing];
                [tv didChangeText];
            }
        });
        [tv breakUndoCoalescing];   // typing next, a step of its own

        const NSUInteger length = storage.length;
        const NSUInteger from = std::min(moved(place.selection.location), length);
        const NSUInteger to = std::min(std::max(from, moved(NSMaxRange(place.selection))), length);
        tv.selectedRange = NSMakeRange(from, to - from);
        const NSUInteger top = moved(place.topChar);
        layOutAwayThrough(tv, top);
        scrollBack(tv, place, top);
        NSMutableArray<NSValue *> *changed = [NSMutableArray array];
        for (const LineHunk &hunk : hunks) {
            if (hunk.newTo > hunk.newFrom)
                [changed addObject:[NSValue valueWithRange:NSMakeRange(newStart[hunk.newFrom],
                                                                       newStart[hunk.newTo] - newStart[hunk.newFrom])]];
        }
        [h flashRanges:changed color:nsColor(m_selectionColor)];
        if (!busy) {
            bool appended = false;
            const std::vector<NSRange> places = changedPlaces(hunks, oldLines, newLines, 0, before.length, &appended);
            followChanges(h, places, appended);
        }
        // Counted as saved with the step's close (or with the event's group
        // it went into, if one was open after all).
        return true;
    }
    // The text as on disk already: as saved, whatever was counted before.
    m_savedCount = m_changeCount;
    setModified(false);
    return true;
}

// A PDF, a picture, a page or a Quick Look preview shown again from the
// file as it is now, where it was in it: the same page and point, zoom and
// scroll. False when the file is no longer of the kind shown.
bool FilePaneView::reloadShown()
{
    CRTFilePaneHost *h = m_host;
    const Detected d = detect(m_path, m_realPath);
    NSURL *url = [NSURL fileURLWithPath:m_path.toNSString()];
    QString why;
    if (m_kind == QLatin1String("pdf") && d.kind == QLatin1String("pdf") && h->pdfView.document) {
        // The page shown most and where the view's top left is on it (its
        // currentDestination, measured, can be the page before, at a point
        // in the gap between them).
        PDFView *pdf = h->pdfView;
        PDFPage *current = pdf.currentPage;
        const NSUInteger page = current ? [pdf.document indexForPage:current] : 0;
        const NSPoint point = current ? [pdf convertPoint:NSMakePoint(0, pdf.isFlipped ? 0 : NSHeight(pdf.bounds))
                                                   toPage:current]
                                      : NSZeroPoint;
        const BOOL autoScales = pdf.autoScales;
        const CGFloat scale = pdf.scaleFactor;
        crossFade(h->pdfBox);
        if (![h showPdf:url why:&why])
            return false;
        if (!autoScales) {
            pdf.autoScales = NO;
            pdf.scaleFactor = scale;
        }
        PDFDocument *document = pdf.document;
        if (document.pageCount) {
            [pdf layoutDocumentView];
            PDFPage *target = [document pageAtIndex:std::min<NSUInteger>(page, document.pageCount - 1)];
            [pdf goToDestination:[[[PDFDestination alloc] initWithPage:target atPoint:point] autorelease]];
        }
        nativeScrolled();
        return true;
    }
    if (m_kind == QLatin1String("image") && d.kind == QLatin1String("image") && h->imageView.image) {
        const BOOL fitted = h->imageFit;
        const CGFloat magnification = [h imageMagnificationAhead];
        const NSPoint scrolled = h->imageScroll.contentView.bounds.origin;
        crossFade(h->imageScroll);
        if (![h showImage:url why:&why])
            return false;
        if (!why.isEmpty())
            showNotice(Notice::Message, why);
        h->imageFit = fitted;
        if (fitted) {
            [h fitImage];
        } else {
            [h setImageMagnification:magnification];
            [h->imageScroll.contentView scrollToPoint:scrolled];
            [h->imageScroll reflectScrolledClipView:h->imageScroll.contentView];
        }
        updateImageInfo();
        return true;
    }
    if (m_kind == QLatin1String("web") && d.kind == QLatin1String("web") && h->shown == h->webView) {
        [h->webView reload];   // where the page was scrolled, as a browser's reload
        return true;
    }
    if (m_kind == QLatin1String("quicklook") && d.kind == QLatin1String("quicklook") && h->quickLook) {
        [h->quickLook refreshPreviewItem];
        return true;
    }
    return false;
}

void FilePaneView::nativeNoticeAction(int which)
{
    if (m_tearingDown)
        return;
    const Notice notice = m_notice;
    // From the event loop: not inside the button's action.
    QMetaObject::invokeMethod(this, [this, notice, which] {
        if (notice == Notice::Changed) {
            if (which == 1) {
                reload();   // the edits there to undo back to
            } else {
                // Keep Mine (or the bar closed): the version of the file it
                // was about is known, no later one, and the edits stay. One of
                // another file (checkDisk) a save asks about all the same.
                if (!m_diskGone)
                    m_disk = m_textDisk = m_diskNoticed;
                clearNotice();
            }
        } else if (notice == Notice::Deleted && which == 1) {
            save();
        } else {
            clearNotice();
        }
    }, Qt::QueuedConnection);
}

void FilePaneView::showNotice(Notice notice, const QString &text, bool animated)
{
    m_notice = notice;
    const quint64 generation = ++m_noticeGeneration;
    @autoreleasepool {
        NSString *first = nil, *second = nil;
        if (notice == Notice::Changed) {
            first = tr("Reload").toNSString();
            second = tr("Keep Mine").toNSString();
        } else if (notice == Notice::Deleted && holdsText()) {
            first = tr("Save").toNSString();
        }
        [m_host showNotice:text.toNSString() first:first second:second animated:animated];
    }
    // A message goes by itself.
    if (notice == Notice::Message) {
        QPointer<FilePaneView> self(this);
        QTimer::singleShot(5000, this, [self, generation] {
            if (self && self->m_noticeGeneration == generation)
                self->clearNotice();
        });
    }
}

void FilePaneView::clearNotice(bool animated)
{
    m_notice = Notice::None;
    ++m_noticeGeneration;
    @autoreleasepool {
        [m_host hideNoticeAnimated:animated];
    }
}

// ---- find, lines, format, zoom ----------------------------------------------------

void FilePaneView::showFind(bool replace)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (m_kind == QLatin1String("text") && h->textView) {
            [h.window makeFirstResponder:h->textView];
            [h textFinderAction:replace && !m_readOnly ? NSTextFinderActionShowReplaceInterface
                                                       : NSTextFinderActionShowFindInterface];
        } else if (m_kind == QLatin1String("pdf") || m_kind == QLatin1String("web")) {
            [h showSearch];
        }
    }
}

void FilePaneView::goToLine()
{
    if (m_kind != QLatin1String("text") || !m_host->textView)
        return;
    QPointer<FilePaneView> self(this);
    @autoreleasepool {
        const NSUInteger count = m_host->lines->count();
        NSAlert *alert = [[[NSAlert alloc] init] autorelease];
        alert.messageText = tr("Go to Line").toNSString();
        alert.informativeText = tr("A line from 1 to %1:").arg(QLocale().toString(qlonglong(count))).toNSString();
        [alert addButtonWithTitle:tr("Go").toNSString()];
        [alert addButtonWithTitle:tr("Cancel").toNSString()];
        NSTextField *field = [[[NSTextField alloc] initWithFrame:NSMakeRect(0, 0, 200, 24)] autorelease];
        const NSUInteger current = m_host->lines->lineOf(m_host->textView.selectedRange.location) + 1;
        field.stringValue = [NSString stringWithFormat:@"%lu", static_cast<unsigned long>(current)];
        alert.accessoryView = field;
        alert.window.initialFirstResponder = field;
        if (runQuestion(alert) != NSAlertFirstButtonReturn || !self)
            return;   // or the pane went meanwhile
        const int line = field.intValue;
        if (line > 0)
            goToLineNumber(line);
    }
    scheduleKeyboardSync();
}

void FilePaneView::showLine(int line)
{
    if (m_kind == QLatin1String("text") && line > 0)
        goToLineNumber(line);
}

bool FilePaneView::placeCaretAt(QPointF scenePos)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        NSTextView *tv = h ? h->textView : nil;
        NSView *qtView = h.superview;
        if (m_kind != QLatin1String("text") || !tv || !qtView || !tv.window || tv.hiddenOrHasHiddenAncestor)
            return false;
        // Qt's view's coordinates are the scene's.
        const NSPoint inQt = NSMakePoint(scenePos.x(), qtView.flipped ? scenePos.y() : qtView.bounds.size.height - scenePos.y());
        const NSPoint inText = [tv convertPoint:inQt fromView:qtView];
        if (!NSPointInRect(inText, tv.visibleRect))
            return false;
        NSLayoutManager *layout = tv.layoutManager;
        NSTextContainer *container = tv.textContainer;
        if (!layout || !container)
            return false;
        const NSPoint origin = tv.textContainerOrigin;
        CGFloat fraction = 0;
        NSUInteger index = [layout characterIndexForPoint:NSMakePoint(inText.x - origin.x, inText.y - origin.y)
                                          inTextContainer:container fractionOfDistanceBetweenInsertionPoints:&fraction];
        // Past the middle of a character, the caret goes after it, as a click
        // puts it; past a line's end, before its line break.
        if (fraction > 0.5 && index < h->storage.length && [h->storage.string characterAtIndex:index] != '\n')
            index++;
        tv.selectedRange = NSMakeRange(std::min<NSUInteger>(index, h->storage.length), 0);
        return true;
    }
}

void FilePaneView::goToLineNumber(int line)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        NSTextView *tv = h->textView;
        if (!tv || line < 1)
            return;
        const NSUInteger index = std::min<NSUInteger>(h->lines->startOf(NSUInteger(line - 1)), h->storage.length);
        tv.selectedRange = NSMakeRange(index, 0);
        scrollToLineOf(tv, index, 1);
        const NSRange lineRange = [h->storage.string lineRangeForRange:NSMakeRange(index, 0)];
        if (lineRange.length > 0)
            [tv showFindIndicatorForRange:NSMakeRange(lineRange.location,
                                                      std::max<NSUInteger>(1, lineRange.length - 1))];
    }
}

namespace {
// JSON indented two spaces a level, its tokens as they were, in their order.
// Null once it is over what the editor edits: the spaces before each line grow
// with its level, and a small file of deep ones is gigabytes of them.
QString indentedJson(const QString &text)
{
    QString out;
    out.reserve(text.size() + text.size() / 4);
    int depth = 0;
    bool inString = false, escaped = false;
    const auto newline = [&] {
        out += QLatin1Char('\n');
        out += QString(depth * 2, QLatin1Char(' '));
    };
    for (qsizetype i = 0; i < text.size() && out.size() <= FilePaneView::EditableLimit; ++i) {
        const QChar c = text.at(i);
        if (inString) {
            out += c;
            if (escaped)
                escaped = false;
            else if (c == QLatin1Char('\\'))
                escaped = true;
            else if (c == QLatin1Char('"'))
                inString = false;
            continue;
        }
        switch (c.unicode()) {
        case '"':
            inString = true;
            out += c;
            break;
        case '{':
        case '[': {
            const QChar close = c == QLatin1Char('{') ? QLatin1Char('}') : QLatin1Char(']');
            qsizetype j = i + 1;
            while (j < text.size() && text.at(j).isSpace())
                ++j;
            if (j < text.size() && text.at(j) == close) {
                out += c;
                out += close;
                i = j;
                break;
            }
            out += c;
            ++depth;
            newline();
            break;
        }
        case '}':
        case ']':
            --depth;
            newline();
            out += c;
            break;
        case ',':
            out += c;
            newline();
            break;
        case ':':
            out += QStringLiteral(": ");
            break;
        case ' ':
        case '\t':
        case '\n':
        case '\r':
            break;
        default:
            out += c;
            break;
        }
    }
    return out.size() <= FilePaneView::EditableLimit ? out : QString();
}

// The place in `text` past the next `end` from `from` on, or past all of it.
qsizetype pastNext(const QString &text, QLatin1String end, qsizetype from)
{
    const qsizetype at = text.indexOf(end, from);
    return at < 0 ? text.size() : at + end.size();
}

// Where the tag or DOCTYPE at `start` ends, past its '>': one in a quoted
// string, or in what a DOCTYPE holds between its brackets, is not it.
qsizetype tagEnd(const QString &text, qsizetype start)
{
    int nested = 0;
    qsizetype i = start + 1;
    while (i < text.size()) {
        const QChar c = text.at(i);
        const QStringView rest = QStringView(text).mid(i);
        if (c == QLatin1Char('"') || c == QLatin1Char('\'')) {
            const qsizetype close = text.indexOf(c, i + 1);
            i = close < 0 ? text.size() : close + 1;
        } else if (rest.startsWith(QLatin1String("<!--"))) {
            i = pastNext(text, QLatin1String("-->"), i);
        } else if (rest.startsWith(QLatin1String("<?"))) {
            i = pastNext(text, QLatin1String("?>"), i);
        } else {
            ++i;
            if (c == QLatin1Char('<'))
                ++nested;
            else if (c == QLatin1Char('>') && nested-- == 0)
                return i;
        }
    }
    return i;
}

// The XML that macOS's parser is given to check `text`: without its XML
// declaration, its DOCTYPE and the comments around them, and with a DOCTYPE,
// its references to entities as plain text. The parser expands the entities a
// DOCTYPE declares, and has no limit: a few hundred bytes of them, each made of
// others, are gigabytes (NSXMLNodePreserveEntities spares only those in text,
// not in attributes: measured); and it reads the text in the encoding that the
// declaration names. Lines keep their numbers.
QString xmlToCheck(const QString &text)
{
    static const QRegularExpression reference(QStringLiteral("&([^\\s&;#<>\"']+);"));
    QString checked;
    bool declares = false;
    qsizetype i = 0;
    for (qsizetype at; (at = text.indexOf(QLatin1Char('<'), i)) >= 0;) {
        const QStringView rest = QStringView(text).mid(at);
        qsizetype end;
        if (rest.startsWith(QLatin1String("<!--"))) {
            end = pastNext(text, QLatin1String("-->"), at);
        } else if (rest.startsWith(QLatin1String("<?"))) {
            end = pastNext(text, QLatin1String("?>"), at);
        } else if (rest.startsWith(QLatin1String("<!DOCTYPE"))) {
            end = tagEnd(text, at);
            declares = true;
        } else {
            break;
        }
        checked += QStringView(text).mid(i, at - i);
        checked += QString(rest.left(end - at).count(QLatin1Char('\n')), QLatin1Char('\n'));
        i = end;
    }
    checked += QStringView(text).mid(i);
    if (declares)
        checked.replace(reference, QStringLiteral("\\1"));
    return checked;
}

// Well-formed XML indented four spaces a level. Only the blank text between
// tags changes: the rest is copied, as NSXMLDocument's own output loses or
// repeats character references and drops the end of a DOCTYPE. An element that
// holds text, or says xml:space="preserve", is copied whole, since blanks
// count there. Null once it is over what the editor edits, as indentedJson.
QString indentedXml(const QString &text)
{
    enum class Kind { Open, Close, Empty, Text, Blank, Comment, Other };
    struct Token {
        Kind kind;
        qsizetype start, end;
        // An opening tag's: whether its content is indented, and its closing tag.
        bool indented = false;
        size_t close = 0;
    };
    static const QRegularExpression preserve(QStringLiteral("\\sxml:space\\s*=\\s*[\"']preserve[\"']"));
    const QStringView all(text);
    std::vector<Token> tokens;
    struct Element { size_t open; bool hasMarkup, keep; };
    std::vector<Element> elements;

    for (qsizetype i = 0; i < text.size();) {
        const QStringView rest = all.mid(i);
        Token token{Kind::Other, i, i};
        if (!rest.startsWith(QLatin1Char('<'))) {
            const qsizetype tag = text.indexOf(QLatin1Char('<'), i);
            token.end = tag < 0 ? text.size() : tag;
            // XML's blanks only: a no-break space is text.
            const QStringView run = all.mid(i, token.end - i);
            const bool blank = std::all_of(run.begin(), run.end(), [](QChar c) {
                return isBlank(c.unicode()) || c == QLatin1Char('\n');
            });
            token.kind = blank ? Kind::Blank : Kind::Text;
        } else if (rest.startsWith(QLatin1String("<!--"))) {
            token.kind = Kind::Comment;
            token.end = pastNext(text, QLatin1String("-->"), i);
        } else if (rest.startsWith(QLatin1String("<![CDATA["))) {
            token.kind = Kind::Text;
            token.end = pastNext(text, QLatin1String("]]>"), i);
        } else if (rest.startsWith(QLatin1String("<?"))) {
            token.end = pastNext(text, QLatin1String("?>"), i);
        } else {
            token.end = tagEnd(text, i);
            if (rest.startsWith(QLatin1String("</")))
                token.kind = Kind::Close;
            else if (!rest.startsWith(QLatin1String("<!")))
                token.kind = text.at(token.end - 2) == QLatin1Char('/') ? Kind::Empty : Kind::Open;
        }

        if (token.kind == Kind::Close) {
            if (!elements.empty()) {
                const Element element = elements.back();
                elements.pop_back();
                tokens[element.open].indented = element.hasMarkup && !element.keep;
                tokens[element.open].close = tokens.size();
            }
        } else if (!elements.empty()) {
            if (token.kind == Kind::Text)
                elements.back().keep = true;
            else if (token.kind != Kind::Blank)
                elements.back().hasMarkup = true;
        }
        if (token.kind == Kind::Open) {
            // Its own end until its closing tag is found: 0 would send the loop
            // below back to the first token.
            token.close = tokens.size();
            elements.push_back({tokens.size(), false, preserve.matchView(all.mid(i, token.end - i)).hasMatch()});
        }
        i = token.end;
        tokens.push_back(token);
    }

    QString out;
    out.reserve(text.size() + text.size() / 4);
    int depth = 0;
    QStringView blank;
    for (size_t i = 0; i < tokens.size() && out.size() <= FilePaneView::EditableLimit; ++i) {
        const Token &token = tokens[i];
        if (token.kind == Kind::Blank) {
            blank = all.mid(token.start, token.end - token.start);
            continue;
        }
        if (token.kind == Kind::Close)
            --depth;
        if (token.kind == Kind::Comment && !blank.contains(QLatin1Char('\n'))) {
            // Beside what it follows, as it was.
            out += blank;
        } else if (!out.isEmpty()) {
            out += QLatin1Char('\n');
            out += QString(depth * 4, QLatin1Char(' '));
        }
        blank = {};
        qsizetype end = token.end;
        if (token.kind == Kind::Open) {
            if (token.indented) {
                ++depth;
            } else {
                i = token.close;
                end = tokens[i].end;
            }
        }
        out += all.mid(token.start, end - token.start);
    }
    return out.size() <= FilePaneView::EditableLimit ? out + QLatin1Char('\n') : QString();
}

// Where the JSON parser stopped, from its offset in the UTF-8 bytes: the line
// and the column, both from 1.
QPair<int, int> jsonErrorPlace(const QByteArray &utf8, int offset)
{
    int line = 1, column = 1;
    for (int i = 0; i < offset && i < utf8.size(); ++i) {
        const auto byte = static_cast<unsigned char>(utf8.at(i));
        if (byte == '\n') {
            ++line;
            column = 1;
        } else if ((byte & 0xC0) != 0x80) {
            ++column;
        }
    }
    return {line, column};
}
} // namespace

// The text in place of all of it, as one change of the editor's that Undo
// takes back.
static void replaceAllUndoably(NSTextView *tv, NSString *text)
{
    const NSRange all = NSMakeRange(0, tv.textStorage.length);
    if (![tv shouldChangeTextInRange:all replacementString:text])
        return;
    [tv.textStorage replaceCharactersInRange:all withString:text];
    [tv.textStorage setAttributes:tv.typingAttributes range:NSMakeRange(0, tv.textStorage.length)];
    [tv didChangeText];
    tv.selectedRange = NSMakeRange(0, 0);
    [tv scrollPoint:NSMakePoint(leftmostX(tv), 0)];
}

void FilePaneView::formatText()
{
    if (m_kind != QLatin1String("text") || !m_host->textView || m_readOnly)
        return;
    @autoreleasepool {
        const QString source = QString::fromNSString(m_host->storage.string);
        QString formatted;
        if (m_language == QLatin1String("json")) {
            const QByteArray utf8 = source.toUtf8();
            QJsonParseError error;
            QJsonDocument::fromJson(utf8, &error);
            if (error.error != QJsonParseError::NoError) {
                const auto place = jsonErrorPlace(utf8, error.offset);
                showNotice(Notice::Error, tr("Not formatted: the JSON is not valid at line %1, column %2: %3.")
                                              .arg(place.first).arg(place.second).arg(error.errorString()));
                goToLineNumber(place.first);
                return;
            }
            formatted = indentedJson(source);
            if (!formatted.isNull() && source.endsWith(QLatin1Char('\n')))
                formatted += QLatin1Char('\n');
        } else if (m_language == QLatin1String("xml")) {
            NSError *error = nil;
            // Only to check it: indentedXml works on the text itself.
            NSXMLDocument *document = [[[NSXMLDocument alloc] initWithXMLString:xmlToCheck(source).toNSString()
                options:NSXMLNodeLoadExternalEntitiesNever error:&error] autorelease];
            if (!document) {
                showNotice(Notice::Error, tr("Not formatted: the XML is not valid: %1")
                                              .arg(QString::fromNSString(error.localizedDescription ?: @"")));
                return;
            }
            formatted = indentedXml(source);
        } else {
            return;
        }
        if (formatted.isNull()) {
            showNotice(Notice::Error, tr("Not formatted: indented, the text would be over %1.")
                                          .arg(QLocale().formattedDataSize(EditableLimit)));
            return;
        }
        replaceAllUndoably(m_host->textView, formatted.toNSString());
    }
}

void FilePaneView::validateJson()
{
    if (m_kind != QLatin1String("text") || !m_host->textView)
        return;
    @autoreleasepool {
        const QByteArray utf8 = QString::fromNSString(m_host->storage.string).toUtf8();
        QJsonParseError error;
        QJsonDocument::fromJson(utf8, &error);
        if (error.error == QJsonParseError::NoError) {
            showNotice(Notice::Message, tr("Valid JSON."));
            return;
        }
        const auto place = jsonErrorPlace(utf8, error.offset);
        showNotice(Notice::Error, tr("Not valid JSON at line %1, column %2: %3.")
                                      .arg(place.first).arg(place.second).arg(error.errorString()));
        goToLineNumber(place.first);
    }
}

void FilePaneView::zoomBy(int step)
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        // The person's: a picture's zoom eased, the others cross-faded,
        // since easing them would lay the text or the page out afresh at
        // each frame.
        if (m_kind == QLatin1String("text")) {
            setTextZoom(sharedTextZoom() + (step > 0 ? 1 : -1), true);
        } else if (m_kind == QLatin1String("image")) {
            h->imageFit = NO;
            [h setImageMagnification:[h imageMagnificationAhead] * (step > 0 ? 1.25 : 0.8) animated:YES];
        } else if (m_kind == QLatin1String("pdf")) {
            // Not fitted any more, as a pinch leaves it (the header does
            // not say zoomIn: turns autoScales off).
            crossFade(h->shown);
            h->pdfView.autoScales = NO;
            step > 0 ? [h->pdfView zoomIn:nil] : [h->pdfView zoomOut:nil];
        } else if (m_kind == QLatin1String("web")) {
            crossFade(h->shown);
            h->webView.pageZoom = qBound(0.3, h->webView.pageZoom * (step > 0 ? 1.1 : 1 / 1.1), 4.0);
        }
        rememberZoom();
    }
}

void FilePaneView::zoomToFit()
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (m_kind == QLatin1String("text")) {
            setTextZoom(0, true);
        } else if (m_kind == QLatin1String("image")) {
            h->imageFit = YES;
            [h fitImageAnimated:YES];
        } else if (m_kind == QLatin1String("pdf")) {
            crossFade(h->shown);
            h->pdfView.autoScales = YES;
        } else if (m_kind == QLatin1String("web")) {
            crossFade(h->shown);
            h->webView.pageZoom = 1;
        }
        rememberZoom();
    }
}

void FilePaneView::actualSize()
{
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (m_kind == QLatin1String("text")) {
            setTextZoom(0, true);
        } else if (m_kind == QLatin1String("image")) {
            h->imageFit = NO;
            [h setImageMagnification:1 animated:YES];
        } else if (m_kind == QLatin1String("pdf")) {
            crossFade(h->shown);
            h->pdfView.autoScales = NO;
            h->pdfView.scaleFactor = 1;
        } else if (m_kind == QLatin1String("web")) {
            crossFade(h->shown);
            h->webView.pageZoom = 1;
            h->webView.magnification = 1;
        }
        rememberZoom();
    }
}

// The zoom kept for the PDF or picture shown (keptZoom), or the one it
// opens with: a PDF fitted to the pane's width, a picture as showImage left
// it. A text's is every text's (sharedTextZoom), which applyAppearance
// gives it.
void FilePaneView::restoreZoom()
{
    m_zoomTimer->stop();
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        if (m_kind == QLatin1String("text"))
            return;
        const std::optional<double> kept = keptZoom(m_path, m_kind);
        if (!kept) {
            return;
        } else if (m_kind == QLatin1String("pdf") && h->pdfView.document) {
            h->pdfView.autoScales = NO;
            h->pdfView.scaleFactor = CGFloat(*kept);   // clamped by PDFView
        } else if (m_kind == QLatin1String("image") && h->imageView.image) {
            h->imageFit = *kept <= 0;
            if (h->imageFit)
                [h fitImage];
            else
                [h setImageMagnification:CGFloat(*kept)];
        }
    }
}

// The PDF's or picture's zoom kept for when it opens again (keepZoom); none
// kept when it is the zoom the file opens with anyway (restoreZoom), so
// Zoom to Fit takes it back out. One at 100% that would not open so is kept.
// A text's is kept as it changes (setTextZoom).
void FilePaneView::rememberZoom()
{
    m_zoomTimer->stop();
    if (m_tearingDown || m_path.isEmpty())
        return;
    @autoreleasepool {
        CRTFilePaneHost *h = m_host;
        std::optional<double> zoom;
        if (m_kind == QLatin1String("pdf") && h->pdfView.document) {
            // Fitted, unless a pinch left autoScales on at another scale
            // (PDFView's header does not say whether it turns it off).
            PDFView *pdf = h->pdfView;
            const bool fitted = pdf.autoScales && std::abs(pdf.scaleFactor - pdf.scaleFactorForSizeToFit) < 1e-3;
            if (!fitted)
                zoom = double(pdf.scaleFactor);
        } else if (m_kind == QLatin1String("image") && h->imageView.image) {
            const bool fitted = h->imageFit;
            const double magnification = [h imageMagnificationAhead];   // where an eased one goes
            const bool asOpened = fitted == bool([h imageOpensFitted])
                                  && (fitted || std::abs(magnification - 1) < 1e-4);
            if (!asOpened)
                zoom = fitted ? 0.0 : magnification;
        } else {
            return;
        }
        keepZoom(m_path, m_kind, zoom);
    }
}

void FilePaneView::nativeZoomedByHand()
{
    if (!m_tearingDown && !m_path.isEmpty())
        m_zoomTimer->start();
}

// The editor's zoom, `steps` (clamped), kept, and given at once to every
// pane's text, the source an SVG or HTML file's page keeps too.
void FilePaneView::setTextZoom(int steps, bool animated)
{
    steps = qBound(TextZoomMin, steps, TextZoomMax);
    if (sharedTextZoom() == steps)
        return;
    sharedTextZoom() = steps;
    QSettings().setValue(QLatin1String(TextZoomSetting), steps);
    for (FilePaneView *view : std::as_const(filePaneViews()))
        if (!view->m_tearingDown && view->m_host && view->m_host->textView) {
            if (animated && view->m_kind == QLatin1String("text"))
                crossFade(view->m_host->shown);
            view->applyAppearance();
        }
}

void FilePaneView::reload()
{
    if (m_path.isEmpty())
        return;
    if (m_modified && holdsText() && !diskVersion(m_path)) {
        checkDisk();   // deleted: the edits are all there is of it
        return;
    }
    followPath(true);
    reloadFromDisk();
    watch();   // another file may be in its place, its event not here yet
}

void FilePaneView::revealInFinder()
{
    @autoreleasepool {
        if (m_path.isEmpty())
            return;
        NSString *path = m_path.toNSString();
        if ([[NSFileManager defaultManager] fileExistsAtPath:path])
            [[NSWorkspace sharedWorkspace] activateFileViewerSelectingURLs:@[[NSURL fileURLWithPath:path]]];
        else
            [[NSWorkspace sharedWorkspace] openURL:[NSURL fileURLWithPath:path.stringByDeletingLastPathComponent]];
    }
}

// ---- for AI tools (FileTools.js) ----------------------------------------------------
// What these say goes to an AI tool, after a colon in its own words
// (describe_file_status): English, not translated, starting in lower case.

namespace {
// The Unicode code points of `text` in [from, to): a surrogate pair is one.
NSUInteger codePoints(NSString *text, NSUInteger from, NSUInteger to)
{
    NSUInteger n = 0;
    unichar buf[1024];
    for (NSUInteger at = from; at < to;) {
        const NSUInteger len = std::min<NSUInteger>(1024, to - at);
        [text getCharacters:buf range:NSMakeRange(at, len)];
        for (NSUInteger i = 0; i < len; ++i) {
            if (!CFStringIsSurrogateLowCharacter(buf[i]))
                ++n;
        }
        at += len;
    }
    return n;
}

// The character before which column `column` (from 1) of the line
// [lineStart, lineEnd) is: the line's end for one past it.
NSUInteger indexOfColumn(NSString *text, NSUInteger lineStart, NSUInteger lineEnd, NSUInteger column)
{
    NSUInteger at = lineStart;
    for (NSUInteger n = 1; at < lineEnd && n < column; ++n)
        at += CFStringIsSurrogateHighCharacter([text characterAtIndex:at]) && at + 1 < lineEnd ? 2 : 1;
    return at;
}

// Line and column (from 1) of character `at`, as AI tools are told them.
QVariantMap placeOf(NSString *text, const LineIndex &lines, NSUInteger at)
{
    const NSUInteger line = lines.lineOf(at);
    return {{QStringLiteral("line"), qulonglong(line + 1)},
            {QStringLiteral("column"), qulonglong(codePoints(text, lines.startOf(line), at) + 1)}};
}
} // namespace

QString FilePaneView::notTextForAgent() const
{
    if (m_kind == QLatin1String("pdf"))
        return QStringLiteral("the pane shows a PDF, not text");
    if (m_kind == QLatin1String("image"))
        return QStringLiteral("the pane shows a picture, not text");
    if (m_kind == QLatin1String("web"))
        return QStringLiteral("the pane shows the file rendered, not its text: file_pane_set with preview false "
                              "shows its text");
    if (m_kind == QLatin1String("quicklook"))
        return QStringLiteral("the pane shows a Quick Look preview of the file, not text");
    if (m_kind == QLatin1String("binary"))
        return QStringLiteral("the pane cannot show that file as text");
    if (m_kind == QLatin1String("missing"))
        return QStringLiteral("the file the pane shows is not there");
    return QStringLiteral("the pane shows no text");
}

QVariantMap FilePaneView::agentState() const
{
    QVariantMap out{{QStringLiteral("path"), m_path},
                    {QStringLiteral("title"), title()},
                    {QStringLiteral("kind"), m_kind},
                    {QStringLiteral("dirty"), m_modified},
                    {QStringLiteral("explorer"), m_explorerShown},
                    {QStringLiteral("explorer_root"), m_explorerRoot}};
    if (m_kind == QLatin1String("text")) {
        out.insert(QStringLiteral("language"), m_language);
        out.insert(QStringLiteral("read_only"), m_readOnly);
    }
    if (m_canPreview)
        out.insert(QStringLiteral("preview"), m_previewShown);
    return out;
}

QVariantMap FilePaneView::agentRead(bool withText, int fromLine, int toLine, int maxChars) const
{
    QVariantMap out = agentState();
    CRTFilePaneHost *h = m_host;
    if (m_tearingDown || m_kind != QLatin1String("text") || !h->textView) {
        if (withText)
            return {{QStringLiteral("error"), notTextForAgent()}};
        return out;
    }
    @autoreleasepool {
        NSTextView *tv = h->textView;
        NSString *text = h->storage.string;
        const LineIndex &lines = *h->lines;
        const NSUInteger count = lines.count(), length = text.length;
        out.insert(QStringLiteral("lines"), qulonglong(count));
        out.insert(QStringLiteral("version"), double(m_textGeneration));
        const NSRange selected = NSIntersectionRange(tv.selectedRange, NSMakeRange(0, length));
        const NSUInteger caret = std::min(tv.selectedRange.location, length);
        out.insert(QStringLiteral("caret"), placeOf(text, lines, caret));
        if (selected.length) {
            out.insert(QStringLiteral("selection"),
                       QVariantMap{{QStringLiteral("from"), placeOf(text, lines, selected.location)},
                                   {QStringLiteral("to"), placeOf(text, lines, NSMaxRange(selected))}});
        }
        // The lines in view, whole or in part.
        NSLayoutManager *layout = tv.layoutManager;
        const NSPoint origin = tv.textContainerOrigin;
        const NSRange glyphs = [layout glyphRangeForBoundingRect:NSOffsetRect(laidOutShownRect(tv), -origin.x, -origin.y)
                                                 inTextContainer:tv.textContainer];
        const NSRange shown = [layout characterRangeForGlyphRange:glyphs actualGlyphRange:nullptr];
        const NSUInteger firstShown = std::min(shown.location, length);
        const NSUInteger lastShown = shown.length ? std::min(NSMaxRange(shown) - 1, length) : firstShown;
        out.insert(QStringLiteral("visible"),
                   QVariantMap{{QStringLiteral("first_line"), qulonglong(lines.lineOf(firstShown) + 1)},
                               {QStringLiteral("last_line"), qulonglong(lines.lineOf(lastShown) + 1)}});
        if (!withText)
            return out;
        const NSUInteger from = fromLine > 0 ? NSUInteger(fromLine) : 1;
        const NSUInteger to = toLine > 0 ? std::min<NSUInteger>(NSUInteger(toLine), count) : count;
        if (from > count)
            return {{QStringLiteral("error"),
                     QStringLiteral("from_line is past the last line, %1").arg(qulonglong(count))}};
        if (to < from)
            return {{QStringLiteral("error"), QStringLiteral("to_line comes before from_line")}};
        const NSUInteger start = lines.startOf(from - 1);
        const NSUInteger end = to < count ? lines.startOf(to) : length;
        NSUInteger cut = end;
        const bool truncated = maxChars > 0 && end - start > NSUInteger(maxChars);
        if (truncated) {
            cut = start + NSUInteger(maxChars);
            // Never half a surrogate pair.
            if (cut > start && CFStringIsSurrogateHighCharacter([text characterAtIndex:cut - 1]))
                --cut;
        }
        QString read = QString::fromNSString([text substringWithRange:NSMakeRange(start, cut - start)]);
        if (m_inParts)
            read.remove(QString::fromNSString(PartSeparator));
        out.insert(QStringLiteral("text"), read);
        out.insert(QStringLiteral("text_from_line"), qulonglong(from));
        out.insert(QStringLiteral("text_to_line"), qulonglong(truncated && cut > start ? lines.lineOf(cut - 1) + 1 : to));
        out.insert(QStringLiteral("truncated"), truncated);
    }
    return out;
}

QString FilePaneView::agentShow(int line, int column, int endLine, int endColumn, int topLine)
{
    CRTFilePaneHost *h = m_host;
    if (m_tearingDown || m_kind != QLatin1String("text") || !h->textView)
        return notTextForAgent();
    @autoreleasepool {
        NSTextView *tv = h->textView;
        NSString *text = h->storage.string;
        const LineIndex &lines = *h->lines;
        const NSUInteger count = lines.count(), length = text.length;
        if (line <= 0 && topLine <= 0)
            return QStringLiteral("give line, or top_line");
        if (line <= 0 && (column > 0 || endLine > 0 || endColumn > 0))
            return QStringLiteral("column, end_line and end_column go with line");
        if (endLine <= 0 && endColumn > 0)
            return QStringLiteral("end_column goes with end_line");
        const std::pair<const char *, int> given[] = {{"line", line}, {"end_line", endLine}, {"top_line", topLine}};
        for (const auto &[name, value] : given) {
            if (value > 0 && NSUInteger(value) > count)
                return QStringLiteral("%1 must be 1 to %2, the lines there are").arg(QLatin1String(name)).arg(qulonglong(count));
        }
        const auto indexAt = [&](int l, int c) {
            const NSUInteger at = NSUInteger(l - 1);
            return indexOfColumn(text, lines.startOf(at), lines.endOf(at, length), c > 0 ? NSUInteger(c) : 1);
        };
        const QScopedValueRollback acted(h->personActed);   // the caret moved by the AI, not the person
        NSRange selection = NSMakeRange(NSNotFound, 0);
        if (line > 0) {
            const NSUInteger start = indexAt(line, column);
            const NSUInteger end = endLine > 0 ? indexAt(endLine, endColumn) : start;
            if (end < start)
                return QStringLiteral("the end (end_line, end_column) comes before the start (line, column)");
            selection = NSMakeRange(start, end - start);
            tv.selectedRange = selection;
        }
        if (topLine > 0) {
            [h stopFollowing];   // which a caret moved has done, when there is one
            scrollToLineOf(tv, lines.startOf(NSUInteger(topLine - 1)), 0);
        } else if (selection.location != NSNotFound) {
            scrollToLineOf(tv, selection.location, 1);
            // Marked as Go to Line marks its line: the selection, else the
            // caret's line.
            NSRange mark = selection;
            if (!mark.length) {
                const NSUInteger at = lines.lineOf(selection.location);
                mark = NSMakeRange(lines.startOf(at), lines.endOf(at, length) - lines.startOf(at));
            }
            if (mark.length)
                [tv showFindIndicatorForRange:mark];
        }
    }
    return {};
}

QString FilePaneView::readOnlyReason() const
{
    return m_inParts ? QStringLiteral("its lines are too long to show whole")
                     : QStringLiteral("it is over %1").arg(QLocale::c().formattedDataSize(EditableLimit));
}

QVariantMap FilePaneView::agentEdit(const QString &text, int fromLine, int toLine, double version)
{
    const auto fail = [](const QString &why) { return QVariantMap{{QStringLiteral("error"), why}}; };
    CRTFilePaneHost *h = m_host;
    NSTextView *tv = h->textView;
    if (m_tearingDown || m_kind != QLatin1String("text") || !tv)
        return fail(notTextForAgent());
    if (m_readOnly)
        return fail(QStringLiteral("the file is open read-only: ") + readOnlyReason());
    if (!tv.editable)
        return fail(QStringLiteral("the text cannot be edited now"));
    if (version >= 0 && version != double(m_textGeneration))
        return fail(QStringLiteral("the text has changed since that version: it is version %1 now, so read it again")
                        .arg(m_textGeneration));
    @autoreleasepool {
        NSTextStorage *storage = h->storage;
        NSString *old = storage.string;
        const LineIndex &lines = *h->lines;
        const NSUInteger count = lines.count(), length = old.length;
        // The line endings the editor keeps (loadText's).
        NSString *given = text.toNSString();
        if ([given rangeOfString:@"\r"].location != NSNotFound) {
            given = [given stringByReplacingOccurrencesOfString:@"\r\n" withString:@"\n"];
            given = [given stringByReplacingOccurrencesOfString:@"\r" withString:@"\n"];
        }
        // Lines as LineIndex has them: split at each newline, the last line
        // never ending in one (a text ending in a newline has an empty last
        // line). The text goes in as given, with a newline after it when
        // lines follow and it has none, or before it after the last line;
        // none at all ("") takes the lines out, the newline before them too
        // when they are the last.
        NSRange range = NSMakeRange(0, length);
        NSString *replacement = given;
        NSUInteger prefix = 0;   // the newline put before the text, if one is
        NSUInteger firstLine = 1;
        if (fromLine != 0 || toLine != 0) {
            if (fromLine < 1 || NSUInteger(fromLine) > count + 1)
                return fail(QStringLiteral("from_line must be 1 to %1: the text's lines, or one past them to add after "
                                           "the last").arg(qulonglong(count + 1)));
            if (toLine < fromLine - 1 || NSUInteger(toLine) > count)
                return fail(QStringLiteral("to_line must be %1 to put the text before line %2, or %2 to %3 to replace "
                                           "lines").arg(fromLine - 1).arg(fromLine).arg(qulonglong(count)));
            const NSUInteger from = NSUInteger(fromLine), to = NSUInteger(toLine);
            firstLine = from;
            if (from == count + 1) {
                range = NSMakeRange(length, 0);
                if (given.length) {
                    replacement = [@"\n" stringByAppendingString:given];
                    prefix = 1;
                }
            } else if (to < count) {
                const NSUInteger start = lines.startOf(from - 1);
                range = NSMakeRange(start, (to < from ? start : lines.startOf(to)) - start);
                if (given.length && ![given hasSuffix:@"\n"])
                    replacement = [given stringByAppendingString:@"\n"];
            } else {
                NSUInteger start = lines.startOf(from - 1);
                if (!given.length && start > 0)
                    --start;
                range = NSMakeRange(start, length - start);
            }
        }
        const bool changed = ![[old substringWithRange:range] isEqualToString:replacement];
        if (changed && ![h linesFit:@[replacement] in:@[[NSValue valueWithRange:range]]])
            return fail(QStringLiteral("the text was not changed: its lines would be too long to show whole"));
        if (changed) {
            // A place after the change moves with its text, one in it goes
            // to its end.
            const NSInteger delta = NSInteger(replacement.length) - NSInteger(range.length);
            const auto moved = [&](NSUInteger at) {
                if (at <= range.location)
                    return at;
                if (at >= NSMaxRange(range))
                    return NSUInteger(NSInteger(at) + delta);
                return range.location + replacement.length;
            };
            const BOOL busy = [h personIsBusy];
            const QScopedValueRollback acted(h->personActed);   // as in reloadText
            const TextPlace place = textPlace(tv);

            // What it changes, line by line: lines given as they were are not
            // a change.
            NSArray<NSString *> *oldLines = linePieces([old substringWithRange:range]), *newLines = linePieces(replacement);
            [h endFlash];
            // One step of its own, named in Edit > Undo; not the person's
            // typing's before or after it.
            [tv breakUndoCoalescing];
            undoableStep(h->undo, @"AI Edit", ^{
                if (![tv shouldChangeTextInRange:range replacementString:replacement])
                    return;
                [storage beginEditing];
                [storage replaceCharactersInRange:range withString:replacement];
                if (replacement.length && tv.typingAttributes)
                    [storage setAttributes:tv.typingAttributes range:NSMakeRange(range.location, replacement.length)];
                [storage endEditing];
                [tv didChangeText];
            });
            [tv breakUndoCoalescing];

            const NSUInteger now = storage.length;
            const NSUInteger from = std::min(moved(place.selection.location), now);
            tv.selectedRange =
                NSMakeRange(from, std::min(std::max(from, moved(NSMaxRange(place.selection))), now) - from);
            const NSUInteger top = moved(place.topChar);
            layOutAwayThrough(tv, top);
            scrollBack(tv, place, top);
            // Shown as a reload shows the lines it changed.
            if (replacement.length > prefix)
                [h flashRanges:@[[NSValue valueWithRange:NSMakeRange(range.location + prefix, replacement.length - prefix)]]
                        color:nsColor(m_selectionColor)];
            if (!busy) {
                bool appended = false;
                const std::vector<NSRange> places =
                    changedPlaces(lineHunks(oldLines, newLines), oldLines, newLines, range.location, length, &appended);
                followChanges(h, places, appended);
            }
        }
        // The lines the text is on now: none, after line firstLine - 1, when
        // it was "".
        const LineIndex &after = *h->lines;
        QVariantMap out{{QStringLiteral("changed"), changed},
                        {QStringLiteral("lines"), qulonglong(after.count())},
                        {QStringLiteral("version"), double(m_textGeneration)}};
        if (replacement.length > prefix) {
            const NSUInteger start = range.location + prefix;
            NSUInteger end = range.location + replacement.length;   // past its last character
            if ([replacement hasSuffix:@"\n"])
                --end;   // that newline ends the text's last line
            out.insert(QStringLiteral("from_line"), qulonglong(after.lineOf(start) + 1));
            out.insert(QStringLiteral("to_line"), qulonglong(after.lineOf(std::max(start, end)) + 1));
        } else {
            out.insert(QStringLiteral("from_line"), qulonglong(firstLine));
            out.insert(QStringLiteral("to_line"), qulonglong(firstLine - 1));
        }
        return out;
    }
}

QString FilePaneView::agentSave(const QString &path, bool replace)
{
    if (m_tearingDown || m_kind != QLatin1String("text") || !m_host->textView)
        return notTextForAgent();
    if (m_readOnly)
        return QStringLiteral("the file is open read-only: %1, so the pane does not save it").arg(readOnlyReason());
    if (path.isEmpty() && m_path.isEmpty())
        return QStringLiteral("it is a new file, not saved anywhere yet: give path");
    // Not through a link: the person allows the call by the path in it.
    const QString target = QDir::cleanPath(path.isEmpty() ? m_path : path);
    const bool own = target == QDir::cleanPath(m_path);
    std::string problem;
    if (!FileSave::check(QFile::encodeName(target).toStdString(), replace || own, problem))
        return QString::fromStdString(problem);
    QString why;
    return (own ? writeText(m_path, &why, replace) : saveTo(target, &why)) ? QString() : why;
}

QString FilePaneView::agentReload()
{
    if (m_tearingDown)
        return QStringLiteral("the pane is closing");
    if (m_path.isEmpty())
        return QStringLiteral("it is a new file, with nothing on disk to read");
    const QString elsewhere = followPath(false);
    if (!elsewhere.isEmpty())
        return QStringLiteral("a symbolic link now leads its path to another file, \"%1\", which was not read")
            .arg(elsewhere);
    reloadFromDisk();
    return {};
}

QString FilePaneView::agentSet(const QVariantMap &settings)
{
    if (m_tearingDown)
        return QStringLiteral("the pane is closing");
    const bool text = m_kind == QLatin1String("text") && m_host->textView;
    const auto string = [&](const char *key) { return settings.value(QLatin1String(key)).toString(); };
    const auto has = [&](const char *key) { return settings.contains(QLatin1String(key)); };
    const auto isBool = [&](const char *key) { return settings.value(QLatin1String(key)).typeId() == QMetaType::Bool; };
    // All checked before any is set.
    if ((has("language") || has("theme") || has("background") || has("custom_background")) && !text)
        return notTextForAgent() + QStringLiteral(": language, theme and background are the text's");
    if (has("language")) {
        QStringList ids;
        for (const auto &name : languageNames())
            ids << name.first;
        if (!ids.contains(string("language")))
            return QStringLiteral("language must be one of %1").arg(ids.join(QStringLiteral(", ")));
    }
    if (has("theme")) {
        QStringList ids;
        for (const ColorTheme &t : ::colorThemes())
            ids << QLatin1String(t.id);
        ids << QStringLiteral("group");
        if (!ids.contains(string("theme")))
            return QStringLiteral("theme must be one of %1").arg(ids.join(QStringLiteral(", ")));
    }
    if (has("background") && !isBackgroundChoice(string("background")) && string("background") != QLatin1String("group"))
        return QStringLiteral("background must be profile, dark, light, auto, custom or group");
    QColor custom;
    if (has("custom_background")) {
        custom = QColor(string("custom_background"));
        if (!string("custom_background").startsWith(QLatin1Char('#')) || !custom.isValid())
            return QStringLiteral("custom_background must be a color such as #1e1e1e");
        if (has("background") && string("background") != QLatin1String("custom"))
            return QStringLiteral("custom_background goes with background custom, or alone");
    }
    if (has("zoom") && !QStringList{QStringLiteral("in"), QStringLiteral("out"), QStringLiteral("fit"),
                                     QStringLiteral("actual")}.contains(string("zoom")))
        return QStringLiteral("zoom must be in, out, fit or actual");
    if (has("preview")) {
        if (!isBool("preview"))
            return QStringLiteral("preview must be true or false");
        if (!m_canPreview)
            return QStringLiteral("only an SVG or HTML file can show rendered: preview is theirs");
    }
    if (has("explorer") && !isBool("explorer"))
        return QStringLiteral("explorer must be true or false");
    const QString root = QDir::cleanPath(string("explorer_root"));
    if (has("explorer_root") && (!string("explorer_root").startsWith(QLatin1Char('/')) || !QFileInfo(root).isDir()))
        return QStringLiteral("explorer_root must be the absolute path of a folder that is there");

    if (has("language"))
        nativeStatusChoice(StatusLanguage, string("language"));
    if (has("theme"))
        nativeStatusChoice(StatusTheme, string("theme"));
    if (custom.isValid()) {
        setCustomBackground(custom);
    } else if (string("background") == QLatin1String("group")) {
        // Its group's (Settings > Editor), as a file never set has.
        if (!m_fileBackground.isEmpty() || m_fileCustomBackground.isValid()) {
            m_fileBackground.clear();
            m_fileCustomBackground = QColor();
            keepChosenColors();
            applyAppearance();
            emit appearanceChanged();
        }
    } else if (has("background")) {
        setBackgroundChoice(string("background"));
    }
    if (has("preview") && settings.value(QStringLiteral("preview")).toBool() != m_previewShown)
        togglePreview();
    if (has("zoom")) {
        const QString zoom = string("zoom");
        if (zoom == QLatin1String("in") || zoom == QLatin1String("out"))
            zoomBy(zoom == QLatin1String("in") ? 1 : -1);
        else if (zoom == QLatin1String("fit"))
            zoomToFit();
        else
            actualSize();
    }
    // The folder first: the explorer then shows there.
    if (has("explorer_root"))
        setExplorerRoot(root);
    if (has("explorer"))
        showExplorer(settings.value(QStringLiteral("explorer")).toBool(), true);
    return {};
}

// ---- FilePanes ----------------------------------------------------------------------

QString FilePanes::chooseFile(const QString &folder)
{
    @autoreleasepool {
        NSOpenPanel *panel = [NSOpenPanel openPanel];
        panel.canChooseFiles = YES;
        panel.canChooseDirectories = NO;
        panel.allowsMultipleSelection = NO;
        panel.resolvesAliases = YES;
        const QString start = folder.isEmpty() ? QString() : expandedPath(folder);
        if (!start.isEmpty() && QFileInfo(start).isDir())
            panel.directoryURL = [NSURL fileURLWithPath:start.toNSString() isDirectory:YES];
        if ([panel runModal] != NSModalResponseOK || !panel.URL)
            return QString();
        return QString::fromNSString(panel.URL.path);
    }
}

bool FilePanes::reducesMotion() const
{
    return ::reducesMotion();
}

bool FilePanes::isFile(const QString &path)
{
    const QString full = expandedPath(path);
    return !full.isEmpty() && QFileInfo(full).isFile();
}

// ---- Default apps (Settings > Editor) -------------------------------------------------

namespace {

// A kind of file Settings > Editor can make CRT Plus the default app for: the
// content types it sets. Only those DocumentTypes.plist declares are set
// (declaredTypes): Launch Services would take any, and CRT Plus would then be
// the default for files it does not say it opens. Each language is a type of
// its own, as a tick for public.source-code would reach only the files of no
// language macOS knows: a group names all of its languages' types, the ones
// macOS has (public.c-source) and the ones the plist imports
// (org.rust-lang.rust-source), and a type this Mac does not know is skipped.
struct DefaultAppGroup {
    const char *key;
    const char *name;         // the box's
    const char *extensions;   // the files it means, beside the name
    const char *noun;         // in what the page says once it is done
    std::vector<const char *> types;
    const char *note = "";    // a line under the box, of what it leaves out
};

const std::vector<DefaultAppGroup> &defaultAppGroupList()
{
    static const std::vector<DefaultAppGroup> groups = {
        { "json", "JSON", ".json", "JSON files", { "public.json" } },
        { "markdown", "Markdown", ".md", "Markdown files", { "net.daringfireball.markdown" } },
        { "yaml", "YAML", ".yaml, .yml", "YAML files", { "public.yaml" } },
        { "xml", "XML", ".xml", "XML files", { "public.xml" } },
        { "text", "Plain text", ".txt, .log", "Text files", { "public.plain-text", "public.log" } },
        // Without public.html: macOS takes its default app for the default
        // web browser, and asks to make CRT Plus that (measured on macOS
        // 26). An HTML file opens in a file pane from Open With.
        { "web", "Web", ".css, .js, .jsx, .tsx, .vue, .svelte, .php, .svg", "Web files",
          { "public.css", "com.sass-lang.scss", "com.sass-lang.sass", "org.lesscss.less",
            "com.netscape.javascript-source", "org.nodejs.commonjs-source", "dev.react.jsx",
            "com.microsoft.typescript", "org.vuejs.vue", "dev.svelte.svelte", "public.php-script",
            "public.svg-image" },
          "HTML is left to your browser." },
        { "apple", "Apple code", "Swift, Objective-C", "Swift and Objective-C files",
          { "public.swift-source", "public.objective-c-source", "public.objective-c-plus-plus-source" } },
        { "c", "C family", ".c, .h, .cpp, .hpp, .cc", "C and C++ files",
          { "public.c-source", "public.c-header", "public.c-plus-plus-source", "public.c-plus-plus-header" } },
        { "dotnet", ".NET", "C#, F#, Visual Basic, projects", ".NET files",
          { "com.microsoft.csharp-source", "com.microsoft.fsharp-source", "com.microsoft.visual-basic-source",
            "com.microsoft.vbscript", "com.microsoft.msbuild-project", "com.microsoft.visual-studio.solution" } },
        { "scripts", "Scripts", "Python, shell, Ruby, Perl, Lua, PowerShell, Tcl", "Scripts",
          { "public.python-script", "public.shell-script", "public.bash-script", "public.zsh-script",
            "public.ruby-script", "public.perl-script", "org.lua.lua-source", "com.microsoft.powershell-script",
            "com.microsoft.windows-command-script", "org.tcl.tcl-script", "org.gnu.awk-script" } },
        { "languages", "Other languages", "Java, Kotlin, Go, Rust, Haskell, Lisp, SQL and more",
          "These source files",
          { "com.sun.java-source", "org.kotlinlang.kotlin-source", "org.golang.go-source",
            "org.rust-lang.rust-source", "dev.dart.dart-source", "org.scala-lang.scala-source",
            "org.apache.groovy-source", "org.haskell.haskell-source", "org.erlang.erlang-source",
            "org.elixir-lang.elixir-source", "org.clojure.clojure-source", "org.lisp-lang.lisp-source",
            "org.gnu.emacs-lisp-source", "org.scheme-reports.scheme-source", "org.racket-lang.racket-source",
            "org.julialang.julia-source", "org.nim-lang.nim-source", "org.ziglang.zig-source", "org.iso.sql",
            "org.ieee.verilog-source", "org.ieee.systemverilog-source", "org.ieee.vhdl-source" } },
        { "old", "Old languages", "assembly, BASIC, COBOL, Fortran, Pascal, Ada", "These source files",
          { "public.assembly-source", "org.nasm.assembly-source", "public.nasm-assembly-source",
            "com.microsoft.basic-source", "org.iso.cobol-source", "public.fortran-source",
            "public.fortran-77-source", "public.fortran-90-source", "public.fortran-95-source",
            "org.iso.fortran-2003-source", "public.pascal-source", "com.embarcadero.delphi-project",
            "public.ada-source" } },
        { "build", "Build and config", ".mk, .cmake, .toml, .ini", "Build and config files",
          { "public.make-source", "org.cmake.cmake-script", "public.toml", "com.microsoft.ini" } },
        { "pdf", "PDF", ".pdf", "PDFs", { "com.adobe.pdf" } },
        { "images", "Images", "PNG, JPEG, GIF, HEIC, WebP", "Images",
          { "public.png", "public.jpeg", "com.compuserve.gif", "public.heic", "org.webmproject.webp" } },
    };
    return groups;
}

// The content types the bundle's CFBundleDocumentTypes names.
NSSet<NSString *> *declaredTypes()
{
    NSMutableSet<NSString *> *out = [NSMutableSet set];
    id docs = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleDocumentTypes"];
    if (![docs isKindOfClass:NSArray.class]) return out;
    for (id doc in docs) {
        id types = [doc isKindOfClass:NSDictionary.class] ? doc[@"LSItemContentTypes"] : nil;
        if ([types isKindOfClass:NSArray.class]) [out addObjectsFromArray:types];
    }
    return out;
}

// The group's types that can be set: declared, and known to this Mac.
NSArray<UTType *> *settableTypes(const DefaultAppGroup &group, NSSet<NSString *> *declared)
{
    NSMutableArray<UTType *> *out = [NSMutableArray array];
    for (const char *identifier : group.types) {
        NSString *name = @(identifier);
        UTType *type = [declared containsObject:name] ? [UTType typeWithIdentifier:name] : nil;
        if (type) [out addObject:type];
    }
    return out;
}

NSString *bundleIdOf(NSURL *app)
{
    return app ? [NSBundle bundleWithURL:app].bundleIdentifier : nil;
}

// Whether `app` is CRT Plus: by its bundle id, as Launch Services may have
// another copy of it than the one running.
bool isThisApp(NSURL *app)
{
    NSString *mine = NSBundle.mainBundle.bundleIdentifier;
    return mine && [bundleIdOf(app) isEqualToString:mine];
}

// The app's name as Finder shows it, without ".app".
QString appName(NSURL *app)
{
    NSString *name = nil;
    [app getResourceValue:&name forKey:NSURLLocalizedNameKey error:nil];
    if (!name.length) name = app.lastPathComponent;
    if ([name.pathExtension caseInsensitiveCompare:@"app"] == NSOrderedSame)
        name = name.stringByDeletingPathExtension;
    return QString::fromNSString(name);
}

// Where the app a type opened with before CRT Plus was made its default is
// kept (QSettings, by bundle id), to give the type back to it.
QString previousAppKey(UTType *type)
{
    return QStringLiteral("fileDefaults/previous_")
           + QString::fromNSString(type.identifier).replace(QLatin1Char('.'), QLatin1Char('_'));
}

// The app a type CRT Plus is the default for is given back to: the one it
// had (previousAppKey), or, that one gone or never known, the first other
// app that opens it, in Launch Services' order. Nil for none: no other app
// opens it.
NSURL *appToGiveBack(UTType *type, NSWorkspace *workspace, const QSettings &settings)
{
    const QString previous = settings.value(previousAppKey(type)).toString();
    NSURL *kept = previous.isEmpty() ? nil
        : [workspace URLForApplicationWithBundleIdentifier:previous.toNSString()];
    if (kept && !isThisApp(kept))
        return kept;
    for (NSURL *app in [workspace URLsForApplicationsToOpenContentType:type])
        if (!isThisApp(app))
            return app;
    return nil;
}

} // namespace

QVariantList FilePanes::defaultAppGroups()
{
    QVariantList out;
    @autoreleasepool {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        NSSet<NSString *> *declared = declaredTypes();
        for (const DefaultAppGroup &group : defaultAppGroupList()) {
            NSArray<UTType *> *types = settableTypes(group, declared);
            if (types.count == 0) continue;
            int mine = 0;
            QStringList others;
            for (UTType *type in types) {
                NSURL *app = [workspace URLForApplicationToOpenContentType:type];
                if (isThisApp(app)) {
                    ++mine;
                    continue;
                }
                const QString name = app ? appName(app) : tr("no app");
                if (!others.contains(name)) others << name;
            }
            out << QVariantMap{
                { QStringLiteral("key"), QString::fromLatin1(group.key) },
                { QStringLiteral("name"), QString::fromLatin1(group.name) },
                { QStringLiteral("extensions"), QString::fromLatin1(group.extensions) },
                { QStringLiteral("isDefault"), mine == int(types.count) },
                { QStringLiteral("partly"), mine > 0 && mine < int(types.count) },
                { QStringLiteral("others"), others.join(QStringLiteral(", ")) },
                { QStringLiteral("note"), QString::fromUtf8(group.note) },
            };
        }
    }
    return out;
}

QVariantList FilePanes::colorThemes()
{
    QVariantList out;
    for (const ColorTheme &t : ::colorThemes())
        out << QVariantMap{{QStringLiteral("id"), QString::fromLatin1(t.id)},
                           {QStringLiteral("name"), FilePaneView::tr(t.name)}};
    return out;
}

QVariantList FilePanes::colorGroups()
{
    QVariantList out;
    for (const DefaultAppGroup &group : defaultAppGroupList()) {
        bool colored = false;
        for (const auto &g : colorGroupLanguages())
            colored = colored || qstrcmp(g.first, group.key) == 0;
        if (!colored)
            continue;
        out << QVariantMap{{QStringLiteral("key"), QString::fromLatin1(group.key)},
                           {QStringLiteral("name"), QString::fromLatin1(group.name)},
                           {QStringLiteral("extensions"), QString::fromLatin1(group.extensions)}};
    }
    return out;
}

// One setDefaultApp: the kind's types macOS is asked about one at a time,
// the next once the one before has its answer (askNextDefaultApp), as each
// puts a question on screen (CoreServicesUIAgent's, macOS 26.4 on) and two
// asked at once are two on screen.
struct FilePanes::DefaultAppRun {
    QString key;
    bool on = false;
    QString noun;
    QStringList types;      // to change, by identifier, as they were found
    int next = 0;           // the index in `types` of the next to ask about
    quint64 step = 0;       // the question awaited (m_defaultStep), 0 for none
    QString waitingType;    // its type
    QString waitingTarget;  // the bundle id of the app it asks for
    QSet<QString> keptMine; // given back (!on), but no other app opens them
    QStringList errors;
    int unanswered = 0;     // questions given up on (defaultAppAnswered)
    bool cancelled = false;
    QMetaObject::Connection activation;
};

void FilePanes::setDefaultApp(const QString &key, bool on)
{
    const DefaultAppGroup *group = nullptr;
    for (const DefaultAppGroup &g : defaultAppGroupList())
        if (key == QLatin1String(g.key)) group = &g;
    if (!group) {
        emit defaultAppChanged(key, tr("Not a kind of file CRT Plus opens."), true);
        return;
    }
    // Settings > Editor lets one kind change at a time (its other boxes
    // wait), so no two questions are on screen; this is not reached.
    if (m_defaultRun) {
        qWarning("FilePanes: %s asked for while %s is changing", qPrintable(key),
                 qPrintable(m_defaultRun->key));
        return;
    }
    auto run = std::make_shared<DefaultAppRun>();
    run->key = key;
    run->on = on;
    run->noun = QString::fromLatin1(group->noun);
    @autoreleasepool {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        QSettings settings;
        // Those CRT Plus is not the default for yet (on), or those it is
        // (!on): a type it is not the default for is left as it is, and one
        // no other app opens stays CRT Plus's, unasked about.
        for (UTType *type in settableTypes(*group, declaredTypes())) {
            if (isThisApp([workspace URLForApplicationToOpenContentType:type]) == on)
                continue;
            const QString identifier = QString::fromNSString(type.identifier);
            if (!on && !appToGiveBack(type, workspace, settings))
                run->keptMine.insert(identifier);
            else
                run->types << identifier;
        }
    }
    m_defaultRun = run;
    // Back from the question, with the type changed: the next one, without
    // waiting for the answer (defaultAppActivated).
    run->activation = connect(qGuiApp, &QGuiApplication::applicationStateChanged, this,
                              [this](Qt::ApplicationState state) {
                                  if (state == Qt::ApplicationActive) defaultAppActivated();
                              });
    askNextDefaultApp();
}

void FilePanes::cancelDefaultApp()
{
    if (!m_defaultRun)
        return;
    m_defaultRun->cancelled = true;
    // The question on screen now stays until it is answered: the run ends
    // then (askNextDefaultApp), the type it asks about as the person chose.
    if (!m_defaultRun->step)
        finishDefaultApp();
}

// macOS asked about the run's next type, or, none left (or stopped), the
// run ended (finishDefaultApp). Each type as it is now: the person may have
// changed it in Finder since the run began.
void FilePanes::askNextDefaultApp()
{
    std::shared_ptr<DefaultAppRun> run = m_defaultRun;
    if (!run)
        return;
    @autoreleasepool {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        QSettings settings;
        while (!run->cancelled && run->next < run->types.size()) {
            const QString identifier = run->types.at(run->next++);
            UTType *type = [UTType typeWithIdentifier:identifier.toNSString()];
            if (!type)
                continue;
            NSURL *current = [workspace URLForApplicationToOpenContentType:type];
            NSURL *target = nil;
            if (run->on) {
                if (isThisApp(current))
                    continue;
                if (NSString *previous = bundleIdOf(current))
                    settings.setValue(previousAppKey(type), QString::fromNSString(previous));
                target = NSBundle.mainBundle.bundleURL;
            } else {
                if (!isThisApp(current))
                    continue;
                target = appToGiveBack(type, workspace, settings);
                if (!target) {
                    run->keptMine.insert(identifier);
                    continue;
                }
            }
            const quint64 step = ++m_defaultStep;
            run->step = step;
            run->waitingType = identifier;
            run->waitingTarget = QString::fromNSString(bundleIdOf(target));
            emit defaultAppAsking(run->key, run->next, int(run->types.size()));
            QPointer<FilePanes> panes = this;
            [workspace setDefaultApplicationAtURL:target toOpenContentType:type completionHandler:^(NSError *error) {
                // On a queue of macOS's: the answer is taken on the main one.
                NSString *problem = [error.localizedDescription copy];
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (panes) panes->defaultAppAnswered(step, QString::fromNSString(problem), false);
                    [problem release];
                });
            }];
            // No answer in a minute: the type as it is then, and the next.
            QTimer::singleShot(60000, this, [this, step] { defaultAppAnswered(step, QString(), true); });
            return;
        }
    }
    finishDefaultApp();
}

// The answer to question `step`: macOS's (its error, if it gave one), or,
// `timedOut`, none in time. An answer to a question no longer awaited (given
// up on, or answered already by defaultAppActivated) is not taken.
void FilePanes::defaultAppAnswered(quint64 step, const QString &problem, bool timedOut)
{
    if (!m_defaultRun || !step || m_defaultRun->step != step)
        return;
    m_defaultRun->step = 0;
    if (!problem.isEmpty())
        m_defaultRun->errors << problem;
    if (timedOut)
        ++m_defaultRun->unanswered;
    askNextDefaultApp();
}

// CRT Plus came back to the front, as once the person has answered the
// question on screen: the type it asks about already opens with the app
// asked for is taken as answered. One still as it was may be one the person
// kept, or one not answered yet (CRT Plus clicked meanwhile): its answer is
// waited for, so no second question comes on screen beside it.
void FilePanes::defaultAppActivated()
{
    if (!m_defaultRun || !m_defaultRun->step || m_defaultRun->waitingTarget.isEmpty())
        return;
    @autoreleasepool {
        UTType *type = [UTType typeWithIdentifier:m_defaultRun->waitingType.toNSString()];
        NSURL *current = type ? [NSWorkspace.sharedWorkspace URLForApplicationToOpenContentType:type] : nil;
        if (QString::fromNSString(bundleIdOf(current)) == m_defaultRun->waitingTarget)
            defaultAppAnswered(m_defaultRun->step, QString(), false);
    }
}

// The run's end: what it says, from each of its types as Launch Services has
// it now, whatever the answers were.
void FilePanes::finishDefaultApp()
{
    std::shared_ptr<DefaultAppRun> run = std::move(m_defaultRun);
    m_defaultRun.reset();
    if (!run)
        return;
    disconnect(run->activation);
    int done = 0, count = 0;
    QStringList apps; // those the types given back open with now (!on)
    @autoreleasepool {
        NSWorkspace *workspace = NSWorkspace.sharedWorkspace;
        for (const QString &identifier : run->types) {
            if (run->keptMine.contains(identifier))
                continue;
            UTType *type = [UTType typeWithIdentifier:identifier.toNSString()];
            if (!type)
                continue;
            ++count;
            NSURL *current = [workspace URLForApplicationToOpenContentType:type];
            if (isThisApp(current) != run->on)
                continue;
            ++done;
            if (!run->on && current) {
                const QString name = appName(current);
                if (!apps.contains(name)) apps << name;
            }
        }
    }
    QString message;
    bool failed = false;
    if (done == count) {
        if (run->on)
            message = tr("%1 open with CRT Plus when you open them in Finder.").arg(run->noun);
        else if (!apps.isEmpty())
            message = tr("%1 open with %2 again.").arg(run->noun, apps.join(tr(" and ")));
    } else if (done == 0) {
        failed = !run->cancelled;
        message = run->cancelled ? tr("Stopped: nothing was changed.")
                  : !run->errors.isEmpty() ? tr("macOS did not change them: %1").arg(run->errors.first())
                  : run->unanswered ? tr("macOS did not answer, so nothing was changed.")
                  : tr("Nothing was changed.");
    } else {
        message = run->on ? tr("%1 of these %2 kinds of file open with CRT Plus now; the others were left as they were.")
                                .arg(done).arg(count)
                          : tr("%1 of these %2 kinds of file open with %3 again; CRT Plus still opens the others.")
                                .arg(done).arg(count).arg(apps.join(tr(" and ")));
        if (run->cancelled)
            message.prepend(tr("Stopped. "));
    }
    if (!run->keptMine.isEmpty())
        message += (message.isEmpty() ? QString() : QStringLiteral(" "))
                   + tr("No other app opens some of them, so CRT Plus stays their default.");
    emit defaultAppChanged(run->key, message, failed);
}
