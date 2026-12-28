// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

// Manual reference counting and autorelease pools as in nativewebview.mm.

#include "mermaidrenderer.h"

#include "codehighlighter.h"
#include "nativewebview.h"

#include <QCryptographicHash>
#include <QImage>
#include <QJsonDocument>
#include <QJsonObject>
#include <QMutex>
#include <QMutexLocker>
#include <QQuickImageProvider>
#include <QRegularExpression>
#include <QtMath>

#include <algorithm>
#include <cmath>

#import <AppKit/AppKit.h>
#import <WebKit/WebKit.h>

namespace {
const int MaxSource = 20000;          // characters; mermaid's own limit is 50,000
const int MaxPictures = 32;
const qint64 MaxBytes = 48ll << 20;
const qreal MaxWidth = 2400, MaxHeight = 4000;   // px; a larger one is drawn smaller
const qreal MaxPixels = 8e6;          // a picture's, 32 MB: a large one is drawn at less than the screens' scale
const int LoadLimit = 10000, DrawLimit = 5000, IdleLimit = 60000;   // ms
const int RetryFirst = 2000, RetryMost = 60000;   // ms
const int MaxTries = 3;               // a drawing's, where it goes wrong as it is drawn
const int Pies = 12;                  // mermaid's pie1 to pie12, and the most series of a chart colored apart
const int MaxSizes = 4096;            // drawings' sizes kept, past which they are all let go

// The page mermaid draws in. Its policy allows no load: its own style and
// what mermaid puts in the page, nothing from anywhere; a diagram's image
// node (A@{ img: … }) is fetched without it (measured).
NSString *const Page =
    @"<!doctype html><html><head><meta charset=\"utf-8\">"
     "<meta http-equiv=\"Content-Security-Policy\" content=\"default-src 'none'; style-src 'unsafe-inline'; img-src data:; font-src data:\">"
     "<style>html,body{margin:0;padding:0;overflow:hidden}#out{width:2400px}#out svg{display:block}</style>"
     "</head><body><div id=\"out\"></div></body></html>";

// The page's content rules: every load blocked. The page's policy does not
// hold a fetch from mermaid's world, which goes out (measured); these do.
// The blank page itself still loads (measured).
NSString *const Rules = @"[{\"trigger\":{\"url-filter\":\".*\"},\"action\":{\"type\":\"block\"}}]";

// One drawing: `src` in mermaid's settings `config`, on `back`. Its size from
// the SVG's own box (useMaxWidth has it fill its parent's width), made its
// size in px, within the most a picture is drawn at. Where mermaid cannot
// read `src`, "unreadable", and what it leaves in the page goes; any other
// error is not the source's (MermaidRenderer::fail).
NSString *const Draw =
    @"const out = document.getElementById('out');"
     "out.textContent = '';"
     "document.body.style.background = back;"
     "mermaid.initialize(JSON.parse(config));"
     "const id = 'crtmermaid' + n;"
     "let drawn;"
     "try { drawn = await mermaid.render(id, src); }"
     "catch (e) { return 'unreadable'; }"
     "finally { const left = document.getElementById('d' + id); if (left) left.remove(); }"
     "out.innerHTML = drawn.svg;"
     "const svg = out.querySelector('svg');"
     "const box = svg.viewBox && svg.viewBox.baseVal && svg.viewBox.baseVal.width > 0 ? svg.viewBox.baseVal : svg.getBoundingClientRect();"
     "const k = Math.min(1, maxWidth / box.width, maxHeight / box.height);"
     "const w = Math.max(1, Math.ceil(box.width * k)), h = Math.max(1, Math.ceil(box.height * k));"
     "svg.style.maxWidth = 'none';"
     "svg.setAttribute('width', w); svg.setAttribute('height', h);"
     "svg.style.width = w + 'px'; svg.style.height = h + 'px';"
     "return [w, h];";

// The world mermaid runs in, held for the app's life: WebKit forgets a world
// no one has, and the same name then gives a new one without mermaid in it
// (measured).
WKContentWorld *mermaidWorld()
{
    static WKContentWorld *const world = [[WKContentWorld worldWithName:@"CRTPlusMermaid"] retain];
    return world;
}

QString hex(const QColor &c) { return c.name(QColor::HexRgb); }

// `count` tones of `text` on `back`, the brightest first, each the one before
// over the same ratio of contrast on `back`: from a little past `text`
// (CodeHighlighter::keywordTone) down to `least` where that is over 1, else
// a step short of `back` itself. One is `text` alone.
QList<QColor> spreadTones(const QColor &text, const QColor &back, int count, qreal least)
{
    if (count <= 1)
        return {text};
    const QColor top = CodeHighlighter::keywordTone(text, back);
    // Along back -> text -> top, further from `back` all the way.
    const auto at = [&](qreal u) { return u <= 1 ? CodeHighlighter::mix(back, text, u) : CodeHighlighter::mix(text, top, u - 1); };
    const qreal most = CodeHighlighter::contrast(top, back), from = qBound<qreal>(1, least, most);
    QList<QColor> tones;
    for (int k = 0; k < count; k++) {
        const qreal steps = least > 1 ? count - 1 : count, step = least > 1 ? count - 1 - k : count - k;
        const qreal want = from * std::pow(most / from, step / steps);
        qreal lo = 0, hi = 2;
        for (int i = 0; i < 30; i++) {
            const qreal mid = (lo + hi) / 2;
            (CodeHighlighter::contrast(at(mid), back) < want ? lo : hi) = mid;
        }
        tones << at(hi);
    }
    return tones;
}

// mermaid's settings for a drawing: its "base" theme in the card's colors,
// its lines and text in `text` on `back`, the system's font: a look's may be
// the app's own, which the WebContent process cannot see. Its shapes in the
// terminal's colors where it has them (`palette`,
// CodeHighlighter::terminalPalette()): nodes, actors, clusters and notes
// filled with a little of its blue, magenta, cyan, yellow and green, edged in
// them, their text read at 4.5:1; a pie's slices and a chart's series each
// in one of its six, the two beside each other far apart in hue. Else in
// tones between `back` and `text`, as a screen of one phosphor would draw
// them; a pie's slices in as many as `source` has of them, each read at
// 3:1 on `back`, which its label is in, those beside each other far apart;
// a chart's series too, its lines in the brightest, over its bars
// (spreadTones()). Drawn whole, not at mermaid's pieOpacity of 0.7, which
// left the slices not their legend's color, and tones apart run together
// (measured).
QByteArray configOf(const QColor &text, const QColor &back, qreal fontSize, const QList<QColor> &palette,
                    const QString &source)
{
    auto tone = [&](qreal t) { return hex(CodeHighlighter::mix(back, text, t)); };
    QJsonObject vars {
        {"background", hex(back)}, {"textColor", hex(text)}, {"titleColor", hex(text)},
        {"primaryColor", tone(0.14)}, {"primaryTextColor", hex(text)}, {"primaryBorderColor", tone(0.6)},
        {"secondaryColor", tone(0.24)}, {"secondaryTextColor", hex(text)}, {"secondaryBorderColor", tone(0.6)},
        {"tertiaryColor", tone(0.07)}, {"tertiaryTextColor", hex(text)}, {"tertiaryBorderColor", tone(0.5)},
        {"mainBkg", tone(0.14)}, {"nodeBorder", tone(0.6)}, {"lineColor", hex(text)},
        {"clusterBkg", tone(0.07)}, {"clusterBorder", tone(0.45)}, {"edgeLabelBackground", hex(back)},
        {"noteBkgColor", tone(0.2)}, {"noteTextColor", hex(text)}, {"noteBorderColor", tone(0.5)},
        {"actorBkg", tone(0.14)}, {"actorBorder", tone(0.6)}, {"actorTextColor", hex(text)}, {"actorLineColor", tone(0.6)},
        {"signalColor", hex(text)}, {"signalTextColor", hex(text)}, {"labelBoxBkgColor", tone(0.14)},
        {"labelBoxBorderColor", tone(0.6)}, {"labelTextColor", hex(text)}, {"loopTextColor", hex(text)},
        {"activationBkgColor", tone(0.24)}, {"activationBorderColor", tone(0.6)}, {"sequenceNumberColor", hex(back)},
        {"pieTitleTextColor", hex(text)}, {"pieSectionTextColor", hex(back)}, {"pieLegendTextColor", hex(text)},
        {"pieStrokeColor", hex(back)}, {"pieOuterStrokeColor", hex(text)}, {"pieOpacity", "1"},
        {"fontFamily", "-apple-system, BlinkMacSystemFont, 'Helvetica Neue', sans-serif"},
        {"fontSize", QString::number(fontSize) + QStringLiteral("px")},
    };
    QStringList slices, series;
    if (palette.size() >= 9) {
        const auto readable = [&](const QColor &c) { return CodeHighlighter::readable(c, text, back); };
        // `color` `t` of the way from `back`, less where `text` would read
        // on it at under 4.5:1.
        const auto fill = [&](const QColor &color, qreal t) {
            QColor c = CodeHighlighter::mix(back, color, t);
            while (t > 0 && CodeHighlighter::contrast(text, c) < 4.5) {
                t = qMax<qreal>(0, t - 0.02);
                c = CodeHighlighter::mix(back, color, t);
            }
            return hex(c);
        };
        const QColor red = readable(palette.at(1)), green = readable(palette.at(2)), yellow = readable(palette.at(3)),
                     blue = readable(palette.at(4)), magenta = readable(palette.at(5)), cyan = readable(palette.at(6));
        for (const char *name : {"primaryColor", "mainBkg", "actorBkg", "labelBoxBkgColor"})
            vars[QLatin1String(name)] = fill(blue, 0.3);
        for (const char *name : {"primaryBorderColor", "nodeBorder", "actorBorder", "labelBoxBorderColor"})
            vars[QLatin1String(name)] = hex(blue);
        vars["secondaryColor"] = fill(magenta, 0.3);
        vars["secondaryBorderColor"] = hex(magenta);
        vars["tertiaryColor"] = fill(cyan, 0.15);
        vars["clusterBkg"] = fill(cyan, 0.15);
        vars["tertiaryBorderColor"] = hex(cyan);
        vars["clusterBorder"] = hex(cyan);
        vars["noteBkgColor"] = fill(yellow, 0.25);
        vars["noteBorderColor"] = hex(yellow);
        vars["activationBkgColor"] = fill(green, 0.3);
        vars["activationBorderColor"] = hex(green);
        // Each far in hue from the one before, as terminals draw them (blue
        // and cyan, green and cyan, red and yellow, red and magenta are near
        // in some); of up to five, the last from the first too, which a pie
        // has beside it. Past six, the same lighter, toward `text`.
        const QColor hues[] = {blue, yellow, magenta, green, red, cyan};
        for (int i = 0; i < Pies; ++i)
            slices << hex(i < 6 ? hues[i] : readable(CodeHighlighter::mix(hues[i - 6], text, 0.5)));
        series = slices;
    } else {
        static const QRegularExpression slice(QStringLiteral("^\\s*\"[^\"\\n]*\"\\s*:\\s*[-+]?[0-9.]"),
                                              QRegularExpression::MultilineOption);
        static const QRegularExpression plot(QStringLiteral("^\\s*(bar|line)\\b"), QRegularExpression::MultilineOption);
        int count = 0;
        for (auto i = slice.globalMatch(source); i.hasNext(); i.next())
            count++;
        count = count > 0 ? qMin(count, Pies) : Pies;
        // Two tones apart or more beside each other, the last and the first
        // too, from five slices on: of five, 0, 3, 1, 4, 2.
        const QList<QColor> pie = spreadTones(text, back, count, 3.0);
        for (int j = 0; j < Pies; ++j) {
            const int k = j % count;
            slices << hex(pie.at(k % 2 == 0 ? k / 2 : k / 2 + (count + 1) / 2));
        }
        QStringList kinds;
        for (auto i = plot.globalMatch(source); i.hasNext() && kinds.size() < Pies;)
            kinds << i.next().captured(1);
        const QList<QColor> plotTones = spreadTones(text, back, int(kinds.size()), 1.0);
        int nextLine = 0, nextBar = int(kinds.count(QStringLiteral("line")));
        for (const QString &kind : std::as_const(kinds))
            series << hex(plotTones.at(kind == QLatin1String("line") ? nextLine++ : nextBar++));
        if (series.isEmpty())
            series << hex(text);
    }
    for (int i = 0; i < slices.size(); ++i)
        vars.insert(QStringLiteral("pie%1").arg(i + 1), slices.at(i));
    vars.insert("xyChart", QJsonObject {
        {"backgroundColor", hex(back)}, {"titleColor", hex(text)},
        {"xAxisLabelColor", hex(text)}, {"xAxisTitleColor", hex(text)}, {"xAxisTickColor", hex(text)}, {"xAxisLineColor", hex(text)},
        {"yAxisLabelColor", hex(text)}, {"yAxisTitleColor", hex(text)}, {"yAxisTickColor", hex(text)}, {"yAxisLineColor", hex(text)},
        {"plotColorPalette", series.join(QLatin1Char(','))},
    });
    const QJsonObject config {
        {"startOnLoad", false}, {"securityLevel", "strict"}, {"suppressErrorRendering", true},
        {"maxTextSize", MaxSource}, {"htmlLabels", false}, {"flowchart", QJsonObject {{"htmlLabels", false}}},
        {"theme", "base"}, {"darkMode", back.lightnessF() < 0.5}, {"fontSize", fontSize},
        {"themeVariables", vars},
    };
    return QJsonDocument(config).toJson(QJsonDocument::Compact);
}

// The highest backing scale of the screens: a picture sharp on any of them.
qreal screensScale()
{
    qreal scale = 1;
    for (NSScreen *screen in NSScreen.screens)
        scale = qMax(scale, qreal(screen.backingScaleFactor));
    return scale;
}

// `image` drawn into a picture `width` x `height` pixels.
QImage imageOf(NSImage *image, int width, int height)
{
    QImage out(width, height, QImage::Format_ARGB32_Premultiplied);
    out.fill(Qt::transparent);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef context = CGBitmapContextCreate(out.bits(), width, height, 8, out.bytesPerLine(), space,
                                                 kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (!context)
        return {};
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:context flipped:NO];
    [image drawInRect:NSMakeRect(0, 0, width, height) fromRect:NSZeroRect operation:NSCompositingOperationCopy fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    CGContextRelease(context);
    return out;
}
// `image` on the clipboard as PNG and TIFF, in the colors of `profile`
// (copyPicture()).
bool putOnClipboard(QImage image, const QVariantMap &profile)
{
    // Drawn on its panel, so whole; with no alpha an app pasting it has none
    // to show through.
    image = image.convertToFormat(QImage::Format_RGB32);
    if (!profile.isEmpty()) {
        // A picture has few colors: each is worked out once.
        QHash<QRgb, QRgb> drawn;
        for (int y = 0; y < image.height(); y++) {
            QRgb *line = reinterpret_cast<QRgb *>(image.scanLine(y));
            for (int x = 0; x < image.width(); x++) {
                auto it = drawn.constFind(line[x]);
                if (it == drawn.constEnd())
                    it = drawn.insert(line[x], CodeHighlighter::throughScreen(QColor(line[x]), profile).rgb());
                line[x] = *it;
            }
        }
    }
    @autoreleasepool {
        CGImageRef cgImage = image.toCGImage();
        if (!cgImage)
            return false;
        NSBitmapImageRep *rep = [[[NSBitmapImageRep alloc] initWithCGImage:cgImage] autorelease];
        CGImageRelease(cgImage);
        rep.size = NSMakeSize(image.width() / image.devicePixelRatio(), image.height() / image.devicePixelRatio());
        NSData *png = [rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}];
        NSData *tiff = [rep TIFFRepresentation];
        if (!png || !tiff)
            return false;
        // PNG for most apps, TIFF for those that take only that.
        NSPasteboard *board = NSPasteboard.generalPasteboard;
        [board clearContents];
        [board declareTypes:@[NSPasteboardTypePNG, NSPasteboardTypeTIFF] owner:nil];
        [board setData:png forType:NSPasteboardTypePNG];
        [board setData:tiff forType:NSPasteboardTypeTIFF];
    }
    return true;
}

} // namespace

// The pictures drawn, the last 32 and 48 MB of them, the oldest seen going
// first; the renderer's and the image provider's, which the engine owns and
// may keep after the renderer is gone.
class MermaidPictures
{
public:
    void put(const QString &key, const QImage &image, const QSizeF &size)
    {
        QMutexLocker lock(&m_mutex);
        remove(key);
        m_entries.insert(key, {image, size, ++m_tick});
        m_bytes += image.sizeInBytes();
        while (m_entries.size() > 1 && (m_entries.size() > MaxPictures || m_bytes > MaxBytes)) {
            auto oldest = m_entries.cend();
            for (auto i = m_entries.cbegin(); i != m_entries.cend(); ++i)
                if (oldest == m_entries.cend() || i->used < oldest->used)
                    oldest = i;
            remove(oldest.key());
        }
    }
    bool has(const QString &key, QSizeF *size, int *pixelWidth)
    {
        QMutexLocker lock(&m_mutex);
        auto i = m_entries.find(key);
        if (i == m_entries.end())
            return false;
        i->used = ++m_tick;
        *size = i->size;
        *pixelWidth = i->image.width();
        return true;
    }
    QImage image(const QString &key)
    {
        QMutexLocker lock(&m_mutex);
        auto i = m_entries.find(key);
        if (i == m_entries.end())
            return {};
        i->used = ++m_tick;
        return i->image;
    }

private:
    struct Entry {
        QImage image;
        QSizeF size;
        quint64 used;
    };
    void remove(const QString &key)
    {
        auto i = m_entries.find(key);
        if (i == m_entries.end())
            return;
        m_bytes -= i->image.sizeInBytes();
        m_entries.erase(i);
    }
    QMutex m_mutex;
    QHash<QString, Entry> m_entries;
    quint64 m_tick = 0;
    qint64 m_bytes = 0;
};

class MermaidImageProvider : public QQuickImageProvider
{
public:
    explicit MermaidImageProvider(std::shared_ptr<MermaidPictures> pictures)
        : QQuickImageProvider(QQuickImageProvider::Image), m_pictures(std::move(pictures))
    {
    }
    // Drawn at the size it is given (DiagramPart), whatever the size asked.
    QImage requestImage(const QString &id, QSize *size, const QSize &) override
    {
        const QImage image = m_pictures->image(id);
        if (size)
            *size = image.size();
        return image;
    }

private:
    std::shared_ptr<MermaidPictures> m_pictures;
};

// The page's navigation delegate: its own blank page once, nothing after it,
// and its WebContent process's end. The view does not retain it.
@interface CRTMermaidDelegate : NSObject <WKNavigationDelegate>
{
@public
    MermaidRenderer *owner;   // assign; cleared as the renderer goes
    BOOL mayLoad;             // the page's own load, which comes next
}
@end

@implementation CRTMermaidDelegate
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
    decisionHandler:(void (^)(WKNavigationActionPolicy))decisionHandler
{
    const BOOL own = mayLoad && action.navigationType == WKNavigationTypeOther && action.targetFrame.isMainFrame;
    mayLoad = NO;
    decisionHandler(own ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webView:(WKWebView *)view didFinishNavigation:(WKNavigation *)navigation
{
    if (owner)
        owner->pageLoaded(view);
}
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (owner)
        owner->pageEnded(view, false);
}
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)navigation withError:(NSError *)error
{
    if (owner)
        owner->pageEnded(view, false);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view
{
    if (owner)
        owner->pageEnded(view, true);
}
@end

MermaidRenderer::MermaidRenderer(QObject *parent)
    : QObject(parent), m_pictures(std::make_shared<MermaidPictures>())
{
    m_delegate = [[CRTMermaidDelegate alloc] init];
    m_delegate->owner = this;
    m_limit.setSingleShot(true);
    connect(&m_limit, &QTimer::timeout, this, [this] { fail(m_generation, true, m_ready ? Failure::Drawing : Failure::Page); });
    m_retry.setSingleShot(true);
    m_retryDelay = RetryFirst;
    connect(&m_retry, &QTimer::timeout, this, &MermaidRenderer::next);
    m_idle.setSingleShot(true);
    m_idle.setInterval(IdleLimit);
    connect(&m_idle, &QTimer::timeout, this, [this] {
        if (!m_busy)
            dropView();
    });
}

MermaidRenderer::~MermaidRenderer()
{
    @autoreleasepool {
        m_delegate->owner = nullptr;
        dropView();
        [m_rules release];
        [m_delegate release];
    }
}

QQuickImageProvider *MermaidRenderer::imageProvider() const
{
    return new MermaidImageProvider(m_pictures);
}

int MermaidRenderer::webProcess() const
{
    return m_view && [m_view respondsToSelector:NSSelectorFromString(@"_webProcessIdentifier")]
               ? [[m_view valueForKey:@"_webProcessIdentifier"] intValue] : 0;
}

QString MermaidRenderer::sourceKeyOf(const QString &source)
{
    return QString::fromLatin1(QCryptographicHash::hash(source.toUtf8(), QCryptographicHash::Sha256).toHex().left(32));
}

QString MermaidRenderer::sizeKeyOf(const QString &sourceKey, qreal fontSize)
{
    return sourceKey + QLatin1Char('@') + QString::number(qRound(fontSize * 10));
}

QVariantMap MermaidRenderer::drawing(const QString &source, const QColor &text, const QColor &back, qreal fontSize,
                                     const QVariantMap &terminalColors)
{
    if (source.size() > MaxSource)
        return {{"status", "tooLong"}};
    const QString sourceKey = sourceKeyOf(source);
    if (m_failed.contains(sourceKey))
        return {{"status", "failed"}};
    const QList<QColor> palette = CodeHighlighter::terminalPalette(terminalColors);
    QString key = sizeKeyOf(sourceKey, fontSize).replace(QLatin1Char('@'), QLatin1Char('-'))
                  + QLatin1Char('-') + hex(text).mid(1) + hex(back).mid(1);
    if (!palette.isEmpty()) {
        QByteArray names;
        for (const QColor &c : palette)
            names += hex(c).toLatin1();
        key += QLatin1Char('-') + QString::fromLatin1(QCryptographicHash::hash(names, QCryptographicHash::Sha256).toHex().left(8));
    }
    QSizeF size;
    int pixelWidth = 0;
    if (m_pictures->has(key, &size, &pixelWidth))
        return {{"status", "drawn"}, {"picture", QStringLiteral("image://mermaid/") + key},
                {"width", size.width()}, {"height", size.height()}, {"pixelWidth", pixelWidth}};
    if (!m_queued.contains(key) && !(m_busy && m_job.key == key)) {
        // It takes the place of one waiting for the same source at another
        // size, or in other colors: a diagram is asked for again at each
        // size the text passes through as a pinch zooms, and in each color a
        // profile loaded passes through on its way (measured: 3 to 11
        // drawings of each for one profile); each drawn in turn would keep
        // the last waiting behind all of them (measured: over a second for
        // three large ones in a pinch). A pane that still wants the other
        // asks for it again as this one ends (DiagramPart, while it waits).
        const Job job {source, sourceKey, key, text, back, palette, fontSize};
        const auto older = std::find_if(m_queue.begin(), m_queue.end(), [&](const Job &waiting) {
            return waiting.sourceKey == sourceKey;
        });
        if (older != m_queue.end()) {
            m_queued.remove(older->key);
            *older = job;
        } else {
            m_queue.append(job);
        }
        m_queued.insert(key);
        // Not from inside the binding or handler that asks.
        QMetaObject::invokeMethod(this, &MermaidRenderer::next, Qt::QueuedConnection);
    }
    return {{"status", "waiting"}};
}

bool MermaidRenderer::drawsInColor(const QVariantMap &terminalColors) const
{
    return !CodeHighlighter::terminalPalette(terminalColors).isEmpty();
}

QVariantList MermaidRenderer::palette(const QVariantMap &terminalColors) const
{
    const QList<QColor> colors = CodeHighlighter::terminalPalette(terminalColors);
    return QVariantList(colors.begin(), colors.end());
}

QVariant MermaidRenderer::sizeOf(const QString &source, qreal fontSize) const
{
    const QString sourceKey = sourceKeyOf(source);
    if (m_failed.contains(sourceKey))
        return {};
    QSizeF size = m_sizes.value(sizeKeyOf(sourceKey, fontSize));
    if (size.isEmpty()) {
        const auto last = m_lastSize.value(sourceKey);
        if (last.first <= 0)
            return {};
        size = last.second * (fontSize / last.first);
    }
    return QVariantMap {{"width", size.width()}, {"height", size.height()}};
}

bool MermaidRenderer::copyPicture(const QString &picture, const QVariantMap &profile) const
{
    static const QString scheme = QStringLiteral("image://mermaid/");
    if (!picture.startsWith(scheme))
        return false;
    const QImage image = m_pictures->image(picture.mid(scheme.size()));
    return !image.isNull() && putOnClipboard(image, profile);
}

bool MermaidRenderer::copyImage(QImage image, qreal width, const QVariantMap &profile) const
{
    if (image.isNull() || width <= 0)
        return false;
    image.setDevicePixelRatio(image.width() / width);
    return putOnClipboard(image, profile);
}

void MermaidRenderer::next()
{
    if (m_busy || m_retry.isActive())
        return;
    while (!m_queue.isEmpty()) {
        m_job = m_queue.takeFirst();
        m_queued.remove(m_job.key);
        QSizeF size;
        int pixelWidth;
        if (!m_failed.contains(m_job.sourceKey) && !m_pictures->has(m_job.key, &size, &pixelWidth))
            break;
        m_job = Job();
    }
    if (m_job.key.isEmpty()) {
        m_idle.start();
        return;
    }
    m_idle.stop();
    m_busy = true;
    if (!m_view)
        makeView();
    else if (m_ready)
        draw();
}

// The content rules, compiled once, as the first drawing is asked for; it
// waits for them, as no page is made without them. Where they do not compile,
// the drawing waiting is tried again later, and asks for them again.
void MermaidRenderer::compileRules()
{
    if (m_compiling)
        return;
    m_compiling = true;
    @autoreleasepool {
        CRTMermaidDelegate *delegate = m_delegate;
        [[WKContentRuleListStore defaultStore]
            compileContentRuleListForIdentifier:@"CRTPlusMermaid"
                         encodedContentRuleList:Rules
                              completionHandler:^(WKContentRuleList *list, NSError *error) {
            MermaidRenderer *renderer = delegate->owner;
            if (!renderer)
                return;
            renderer->m_compiling = false;
            if (list && !renderer->m_rules)
                renderer->m_rules = [list retain];
            if (!renderer->m_busy || renderer->m_view)
                return;
            if (renderer->m_rules) {
                renderer->makeView();
            } else {
                qWarning("MermaidRenderer: the rules for its page did not compile: %s",
                         error.localizedDescription.UTF8String);
                renderer->fail(renderer->m_generation, false, Failure::Page);
            }
        }];
    }
}

void MermaidRenderer::makeView()
{
    if (!m_rules) {
        compileRules();
        return;
    }
    @autoreleasepool {
        ++m_generation;
        m_ready = false;
        WKWebViewConfiguration *config = [[[WKWebViewConfiguration alloc] init] autorelease];
        [config.userContentController addContentRuleList:m_rules];
        config.websiteDataStore = [WKWebsiteDataStore nonPersistentDataStore];
        // The page's own script: it has none, and none that got into it would
        // run. mermaid, in its world, runs all the same.
        config.defaultWebpagePreferences.allowsContentJavaScript = NO;
        config.preferences.javaScriptCanOpenWindowsAutomatically = NO;
        m_view = [[WKWebView alloc] initWithFrame:NSMakeRect(0, 0, 400, 300) configuration:config];
        m_view.navigationDelegate = m_delegate;
        // A window to draw in, never shown: snapshots need one.
        m_window = [[NSWindow alloc] initWithContentRect:NSMakeRect(0, 0, 400, 300) styleMask:NSWindowStyleMaskBorderless
                                                 backing:NSBackingStoreBuffered defer:NO];
        m_window.releasedWhenClosed = NO;
        m_window.excludedFromWindowsMenu = YES;
        m_window.contentView = m_view;
        m_delegate->mayLoad = YES;
        [m_view loadHTMLString:Page baseURL:nil];
        m_limit.start(LoadLimit);
    }
}

void MermaidRenderer::pageLoaded(WKWebView *view)
{
    if (view != m_view || m_ready)
        return;
    @autoreleasepool {
        const QByteArray script = resourceBytes(QStringLiteral(":/mermaid/mermaid.min.js"));
        // A last line whose value WebKit can give back: mermaid's own is not.
        NSString *source = [[NSString stringWithUTF8String:script.constData()] stringByAppendingString:@"\n;typeof mermaid"];
        const quint64 generation = m_generation;
        CRTMermaidDelegate *delegate = m_delegate;
        [view evaluateJavaScript:source inFrame:nil inContentWorld:mermaidWorld() completionHandler:^(id value, NSError *error) {
            MermaidRenderer *renderer = delegate->owner;
            if (!renderer || generation != renderer->m_generation)
                return;
            if (error || ![value isKindOfClass:NSString.class] || ![value isEqualToString:@"object"]) {
                renderer->fail(generation, true, Failure::Page);
                return;
            }
            renderer->m_ready = true;
            renderer->m_limit.stop();
            if (renderer->m_busy)
                renderer->draw();
        }];
    }
}

void MermaidRenderer::pageEnded(WKWebView *view, bool processEnded)
{
    // A load refused once the page is there is not its end.
    if (view != m_view || (!processEnded && m_ready))
        return;
    if (m_busy)
        fail(m_generation, true, m_ready ? Failure::Drawing : Failure::Page);
    else
        dropView();
}

void MermaidRenderer::draw()
{
    @autoreleasepool {
        const quint64 generation = ++m_generation;
        m_limit.start(DrawLimit);
        NSDictionary *arguments = @{
            @"src": m_job.source.toNSString(),
            @"n": @(++m_drawings),
            @"config": QString::fromUtf8(configOf(m_job.text, m_job.back, m_job.fontSize, m_job.palette, m_job.source))
                           .toNSString(),
            @"back": hex(m_job.back).toNSString(),
            @"maxWidth": @(MaxWidth),
            @"maxHeight": @(MaxHeight),
        };
        CRTMermaidDelegate *delegate = m_delegate;
        [m_view callAsyncJavaScript:Draw arguments:arguments inFrame:nil inContentWorld:mermaidWorld()
                  completionHandler:^(id value, NSError *error) {
            MermaidRenderer *renderer = delegate->owner;
            if (!renderer || generation != renderer->m_generation)
                return;
            if ([value isKindOfClass:NSString.class] && [value isEqualToString:@"unreadable"]) {
                renderer->fail(generation, false, Failure::Unreadable);
                return;
            }
            NSArray *size = [value isKindOfClass:NSArray.class] ? value : nil;
            if (error || size.count != 2 || ![size[0] isKindOfClass:NSNumber.class] || ![size[1] isKindOfClass:NSNumber.class]) {
                renderer->fail(generation, false, Failure::Drawing);
                return;
            }
            renderer->drawn(generation, [size[0] doubleValue], [size[1] doubleValue]);
        }];
    }
}

void MermaidRenderer::drawn(quint64 generation, qreal width, qreal height)
{
    @autoreleasepool {
        const qreal scale = qMin(screensScale(), qSqrt(MaxPixels / (width * height)));
        const qreal windowScale = qMax<qreal>(1, m_window.backingScaleFactor);
        // The view the diagram's size: what is taken is the view's.
        [m_window setContentSize:NSMakeSize(width, height)];
        WKSnapshotConfiguration *snapshot = [[[WKSnapshotConfiguration alloc] init] autorelease];
        snapshot.rect = NSMakeRect(0, 0, width, height);
        snapshot.snapshotWidth = @(width * scale / windowScale);
        CRTMermaidDelegate *delegate = m_delegate;
        [m_view takeSnapshotWithConfiguration:snapshot completionHandler:^(NSImage *image, NSError *error) {
            MermaidRenderer *renderer = delegate->owner;
            if (!renderer || generation != renderer->m_generation)
                return;
            if (error || !image)
                renderer->fail(generation, true, Failure::Drawing);
            else
                renderer->snapped(generation, image, width, height, scale);
        }];
    }
}

void MermaidRenderer::snapped(quint64 generation, NSImage *image, qreal width, qreal height, qreal scale)
{
    QImage picture = imageOf(image, qCeil(width * scale), qCeil(height * scale));
    if (picture.isNull()) {
        fail(generation, false, Failure::Drawing);
        return;
    }
    m_limit.stop();
    m_tries.remove(m_job.sourceKey);
    m_retryDelay = RetryFirst;
    picture.setDevicePixelRatio(scale);
    const QSizeF size(width, height);
    m_pictures->put(m_job.key, picture, size);
    if (m_sizes.size() > MaxSizes)
        m_sizes.clear();
    m_sizes.insert(sizeKeyOf(m_job.sourceKey, m_job.fontSize), size);
    m_lastSize.insert(m_job.sourceKey, {m_job.fontSize, size});
    finish();
}

// Unreadable, or gone wrong as it was drawn the MaxTries-th time, it cannot be
// drawn, for the app's run: the card keeps it as code. Else it is first in
// line again, after a wait all others wait too: what went wrong, the Mac
// short of memory, say, may go on a while. Past a limit, or with its
// WebContent process gone, the view goes too, and the next is drawn in a new
// one.
void MermaidRenderer::fail(quint64 generation, bool dropTheView, Failure why)
{
    if (generation != m_generation || !m_busy)
        return;
    m_limit.stop();
    const QString sourceKey = m_job.sourceKey;
    if (why == Failure::Unreadable || (why == Failure::Drawing && ++m_tries[sourceKey] >= MaxTries)) {
        m_failed.insert(sourceKey);
        m_tries.remove(sourceKey);
        m_lastSize.remove(sourceKey);
    } else {
        // Not where the card asked for it again meanwhile, at another size
        // or in other colors (drawing()): that takes its place.
        const bool asked = std::any_of(m_queue.cbegin(), m_queue.cend(), [&](const Job &waiting) {
            return waiting.sourceKey == sourceKey;
        });
        if (!asked) {
            m_queue.prepend(m_job);
            m_queued.insert(m_job.key);
        }
        m_retry.start(m_retryDelay);
        m_retryDelay = qMin(m_retryDelay * 2, RetryMost);
    }
    if (dropTheView)
        dropView();
    finish();
}

void MermaidRenderer::finish()
{
    m_busy = false;
    m_job = Job();
    ++m_revision;
    emit changed();
    next();
}

void MermaidRenderer::dropView()
{
    ++m_generation;
    m_ready = false;
    m_limit.stop();
    if (!m_view)
        return;
    // The view and its window are let go on the run loop's next turn, not
    // here: a reply WebKit cancels as it shuts an ended WebContent process
    // down comes here from inside that shutdown, and WebKit resets the page
    // after it, its view still needed (measured: a crash in
    // WebPageProxy::resetStateAfterProcessTermination). What the view says
    // meanwhile is let be (m_generation, pageEnded's and pageLoaded's view).
    WKWebView *view = m_view;
    NSWindow *window = m_window;
    m_view = nil;
    m_window = nil;
    dispatch_async(dispatch_get_main_queue(), ^{
        @autoreleasepool {
            retireView(view);
            window.contentView = nil;
            [window close];
            [window release];
            [view release];
        }
    });
}
