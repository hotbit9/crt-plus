// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef MERMAIDRENDERER_H
#define MERMAIDRENDERER_H

#include <QColor>
#include <QHash>
#include <QList>
#include <QObject>
#include <QSet>
#include <QSizeF>
#include <QString>
#include <QTimer>
#include <QImage>
#include <QVariant>
#include <QVariantMap>

#include <memory>

Q_FORWARD_DECLARE_OBJC_CLASS(CRTMermaidDelegate);
Q_FORWARD_DECLARE_OBJC_CLASS(NSImage);
Q_FORWARD_DECLARE_OBJC_CLASS(NSWindow);
Q_FORWARD_DECLARE_OBJC_CLASS(WKContentRuleList);
Q_FORWARD_DECLARE_OBJC_CLASS(WKWebView);

class QQuickImageProvider;
class MermaidPictures;

/// Mermaid diagrams in a Chat View's card (RepliesView's DiagramPart): a
/// ```mermaid block drawn by mermaid.js (:/mermaid/mermaid.min.js) as a
/// picture in the card's colors, shown through the "mermaid" image provider;
/// the app's one, `diagrams` in QML.
///
/// Not a web view in each card: a native view floats over the whole scene, past
/// what clips a card in the feed (NativeWebView). One offscreen WKWebView in a
/// window never shown draws them, one at a time in the order asked, made as the
/// first is asked for and let go a minute after the last: its WebContent
/// process takes 30 to 60 MB. Its page loads nothing and runs no script of its
/// own: a data store in memory, the page's script off, every navigation but its
/// own blank page refused, a content policy that allows no load and content
/// rules that block every load, a fetch from mermaid's world too. mermaid runs
/// in a script world of its own, with its strict security level (its labels'
/// HTML cleaned, no links, no clicks) and SVG labels, never HTML ones. A block
/// mermaid cannot read fails, for the app's run: the card keeps it as code.
/// One whose drawing goes wrong otherwise is drawn again later: over 5 s, its
/// WebContent process ending or its picture not taken, which the block may
/// cause, fail it the third time; its page not made (its rules, its load
/// within 10 s, mermaid's script), which the block has no part in, never
/// does. All wait meanwhile: 2 s after the first such, twice as long after
/// each next, up to a minute, 2 s again once one is drawn.
class MermaidRenderer : public QObject
{
    Q_OBJECT
    /// Changes as a drawing ends, drawn or failed: what drawing() and sizeOf()
    /// say may have changed.
    Q_PROPERTY(int revision READ revision NOTIFY changed)

public:
    explicit MermaidRenderer(QObject *parent = nullptr);
    ~MermaidRenderer() override;

    int revision() const { return m_revision; }

    /// `source` drawn with its text and lines in `text` on `back`, its labels
    /// `fontSize` px, its shapes in the colors of the pane's terminal where
    /// it draws ANSI colors of several hues (`terminalColors`, as
    /// CodeHighlighter's), else in tones between `back` and `text`: { status }
    /// "drawn", with { picture (an image:// address), width, height (its size
    /// in px), pixelWidth }; "waiting", asked for now if it was not, in the
    /// place of one of `source` still waiting; "failed"; or "tooLong", over
    /// 20,000 characters, never drawn. A picture is kept while it is among the
    /// last 32 drawn, and 48 MB of them; one gone is "waiting" again.
    Q_INVOKABLE QVariantMap drawing(const QString &source, const QColor &text, const QColor &back, qreal fontSize,
                                    const QVariantMap &terminalColors = {});
    /// Whether drawing() with `terminalColors` draws the shapes in the
    /// terminal's colors, as it does where they are of several hues, rather
    /// than in tones between the text and the panel.
    Q_INVOKABLE bool drawsInColor(const QVariantMap &terminalColors) const;
    /// Those colors (CodeHighlighter::terminalPalette), for what is drawn in
    /// them beside a diagram; empty where drawsInColor() is false.
    Q_INVOKABLE QVariantList palette(const QVariantMap &terminalColors) const;
    /// The size `source` draws at with `fontSize` px labels, { width, height },
    /// its colors aside; from its size at another font size where it has not
    /// been drawn at this one; undefined where it never was drawn, or failed.
    Q_INVOKABLE QVariant sizeOf(const QString &source, qreal fontSize) const;
    /// The picture at `picture` (an address drawing() gives) on the clipboard
    /// as PNG and TIFF, as it is shown: its pixels as drawn for the screens'
    /// scale, its panel round it, its size in points the size it is shown
    /// at; false where it is no longer kept. In the colors of `profile`
    /// ({ font, back, chroma }, as CodeHighlighter::throughScreen), where the
    /// terminal's shaders give the picture shown its own.
    Q_INVOKABLE bool copyPicture(const QString &picture, const QVariantMap &profile = {}) const;
    /// `image`, of an item grabbed (Item.grabToImage), `width` points wide, on
    /// the clipboard as copyPicture() puts a diagram's; false for an empty one.
    Q_INVOKABLE bool copyImage(QImage image, qreal width, const QVariantMap &profile = {}) const;

    /// For the engine: the pictures drawn, by the address drawing() gives.
    /// The engine owns it; it holds the pictures as long as it is there.
    QQuickImageProvider *imageProvider() const;

    /// The WebContent process drawing, 0 when there is none (for tests).
    int webProcess() const;
    /// The source being drawn in a page made, by mermaid or into its
    /// picture; "" for none (for tests).
    QString drawingSource() const { return m_busy && m_ready ? m_job.source : QString(); }

    // The page's delegate's: its page there; its load failed, or its
    // WebContent process ended.
    void pageLoaded(WKWebView *view);
    void pageEnded(WKWebView *view, bool processEnded);

signals:
    void changed();

private:
    struct Job {
        QString source;
        QString sourceKey;
        QString key;
        QColor text;
        QColor back;
        QList<QColor> palette;   // CodeHighlighter::terminalPalette()
        qreal fontSize = 0;
    };
    // Why a drawing failed (fail()).
    enum class Failure {
        Unreadable,   // mermaid cannot read its source
        Drawing,      // it went wrong as it was drawn, maybe its source's doing
        Page,         // the page to draw it in was not made: not its source's
    };
    static QString sourceKeyOf(const QString &source);
    static QString sizeKeyOf(const QString &sourceKey, qreal fontSize);
    void next();
    void compileRules();
    void makeView();
    void dropView();
    void draw();
    void drawn(quint64 generation, qreal width, qreal height);
    void snapped(quint64 generation, NSImage *image, qreal width, qreal height, qreal scale);
    void fail(quint64 generation, bool dropTheView, Failure why);
    void finish();

    std::shared_ptr<MermaidPictures> m_pictures;
    QList<Job> m_queue;
    QSet<QString> m_queued;
    Job m_job;
    bool m_busy = false;
    QHash<QString, QSizeF> m_sizes;           // by source and font size (sizeKeyOf)
    QHash<QString, QPair<qreal, QSizeF>> m_lastSize;   // by source: the last font size and size
    QSet<QString> m_failed;                   // by source
    QHash<QString, int> m_tries;              // by source: its drawings that went wrong (Failure::Drawing)
    int m_revision = 0;
    // Each view, and each drawing in it: what comes back for one gone is let be.
    quint64 m_generation = 0;
    int m_drawings = 0;   // mermaid's ids for them
    CRTMermaidDelegate *m_delegate = nullptr;
    WKContentRuleList *m_rules = nullptr;   // compileRules
    bool m_compiling = false;
    WKWebView *m_view = nullptr;
    NSWindow *m_window = nullptr;
    bool m_ready = false;
    QTimer m_limit;
    QTimer m_idle;
    QTimer m_retry;      // the wait after a drawing that went wrong, all others waiting too
    int m_retryDelay;    // ms, the next such wait
};

#endif // MERMAIDRENDERER_H
