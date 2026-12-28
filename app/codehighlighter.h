// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

#ifndef CODEHIGHLIGHTER_H
#define CODEHIGHLIGHTER_H

#include <QColor>
#include <QList>
#include <QObject>
#include <QPointer>
#include <QQuickTextDocument>
#include <QString>
#include <QSyntaxHighlighter>
#include <QVariantList>
#include <QVariantMap>

/// A code block's colors in a Chat View's card (RepliesView's CodePart): its
/// keywords, strings, numbers and comments in tones of the one color its text
/// has, as a screen of one phosphor would draw them, for a language its fence
/// names that this knows (active); any other, or none, left as it is. In the
/// colors of the pane's terminal instead where it draws ANSI colors of
/// several hues (terminalColors, palette). Set on the block's TextEdit's
/// textDocument; QML's CodeHighlighter.
class CodeHighlighter : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QQuickTextDocument *document READ document WRITE setDocument NOTIFY documentChanged)
    /// The first word of the fence's info string, as written.
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)
    Q_PROPERTY(QColor textColor READ textColor WRITE setTextColor NOTIFY textColorChanged)
    /// What the text is drawn on: the tones go from the text towards it, or
    /// away from it.
    Q_PROPERTY(QColor backColor READ backColor WRITE setBackColor NOTIFY backColorChanged)
    /// Whether the font has a bold and an italic: not a bitmap font, which
    /// has neither, and one made up smears its pixels.
    Q_PROPERTY(bool styled READ styled WRITE setStyled NOTIFY styledChanged)
    /// The pane's terminal's colors, in a Chat View Look of the profile's:
    /// { scheme, asIs, chroma, font, back }, its color scheme's name,
    /// whether its ANSI colors are drawn as they are (the profile's
    /// preserveAnsiColors), its chromaColor, and its text and background
    /// colors; empty for none, in CRT Plus's own look.
    Q_PROPERTY(QVariantMap terminalColors READ terminalColors WRITE setTerminalColors NOTIFY terminalColorsChanged)
    /// The ANSI colors 0 to 7 and bright black as that terminal draws them,
    /// the CRT's coloring applied, where red to cyan are of several hues
    /// (90 degrees apart or more): what the tokens are drawn in. Empty
    /// where it draws them in one hue, or none is set: the tones (for
    /// tests).
    Q_PROPERTY(QVariantList palette READ palette NOTIFY paletteChanged)
    /// Whether it colors the document: a language it knows, on one (for
    /// tests).
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)

public:
    explicit CodeHighlighter(QObject *parent = nullptr);
    ~CodeHighlighter() override;

    QQuickTextDocument *document() const { return m_document; }
    void setDocument(QQuickTextDocument *document);
    QString language() const { return m_language; }
    void setLanguage(const QString &language);
    QColor textColor() const { return m_textColor; }
    void setTextColor(const QColor &color);
    QColor backColor() const { return m_backColor; }
    void setBackColor(const QColor &color);
    bool styled() const { return m_styled; }
    void setStyled(bool styled);
    QVariantMap terminalColors() const { return m_terminalColors; }
    void setTerminalColors(const QVariantMap &colors);
    QVariantList palette() const;
    bool active() const { return m_highlighter; }

    /// The palette of `terminalColors` (as the property): ANSI 0 to 7 and
    /// bright black as its terminal draws them, where red to cyan are of
    /// several hues; empty otherwise. What a diagram is drawn in too
    /// (MermaidRenderer).
    static QList<QColor> terminalPalette(const QVariantMap &terminalColors);
    /// `color` of a terminal's picture as the CRT's shader draws it
    /// (terminal_dynamic.frag's convertWithChroma) in a profile's { font,
    /// back, chroma }: its text color from its background as far as `color`
    /// is bright, its hue brought back as far as the chroma goes.
    static QColor throughScreen(const QColor &color, const QVariantMap &profile);
    /// `color` brought toward `text` as little as it takes to read on `back`
    /// at 3:1, as the tokens are; WCAG's contrast ratio of two colors.
    static QColor readable(const QColor &color, const QColor &text, const QColor &back);
    static qreal contrast(const QColor &a, const QColor &b);
    /// `a` with `t` of `b` in it.
    static QColor mix(const QColor &a, const QColor &b, qreal t);
    /// A keyword's tone on a screen of one phosphor: `text` 0.35 of the way
    /// to white on a dark `back`, to black on a light one. The brightest of a
    /// diagram's tones there too.
    static QColor keywordTone(const QColor &text, const QColor &back);

signals:
    void documentChanged();
    void languageChanged();
    void textColorChanged();
    void backColorChanged();
    void styledChanged();
    void terminalColorsChanged();
    void paletteChanged();
    void activeChanged();
    /// Its blocks colored again in the tones of new colors: once for all
    /// those set at once, as a Chat View Look sets them (for tests).
    void recolored();

private:
    // Made again for a new document or language, colored again for new
    // colors.
    void rebuild();
    void recolor();
    void recolorBlocks();

    QPointer<QQuickTextDocument> m_document;
    QString m_language;
    QColor m_textColor = Qt::white;
    QColor m_backColor = Qt::black;
    bool m_styled = true;
    QVariantMap m_terminalColors;
    QList<QColor> m_palette;    // palette's
    bool m_recolorPending = false;
    QPointer<QSyntaxHighlighter> m_highlighter;
};

#endif // CODEHIGHLIGHTER_H
