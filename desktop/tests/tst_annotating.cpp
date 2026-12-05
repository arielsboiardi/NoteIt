// SPDX-License-Identifier: GPL-3.0-or-later
// Making and editing annotations in the real interface (offscreen): each tool with the
// mouse, the markup bar, notes, selecting, moving, resizing, joining, undo and saving.
// Works on a copy of the test PDF.

#include "FileThumbnailProvider.h"
#include "IconProvider.h"
#include "PageImageProvider.h"
#include "PdfDocument.h"
#include "Platform.h"
#include "TextSelection.h"
#include "Workspace.h"
#include "engine/MuDocument.h"

#include <QGuiApplication>
#include <functional>
#include <QQmlApplicationEngine>
#include <QQuickItem>
#include <QQuickStyle>
#include <QQuickWindow>
#include <QPointer>
#include <QSettings>
#include <QStyleHints>
#include <QTemporaryDir>
#include <QtQml/qqmlextensionplugin.h>
#include <QJSValue>
#include <QtTest>

Q_IMPORT_QML_PLUGIN(NoteItPlugin)

namespace {

const QString kText = QStringLiteral(NOTEIT_TEST_DATA "/text.pdf");
// In text.pdf, line L has its baseline (187 + 17 (L - 1)) points from the top and starts
// 72 points from the left.
constexpr qreal kLeft = 72;
qreal lineY(int line) { return 187 + 17 * (line - 1) - 4; }

/// The item called `name` under `root` in the visual tree (Repeater items aren't
/// QObject children, so findChild misses them).
QQuickItem *findItem(QQuickItem *root, const QString &name)
{
    if (!root)
        return nullptr;
    if (root->objectName() == name)
        return root;
    for (QQuickItem *child : root->childItems()) {
        if (QQuickItem *found = findItem(child, name))
            return found;
    }
    return nullptr;
}

} // namespace

class AnnotatingTest : public QObject
{
    Q_OBJECT

private slots:
    void initTestCase();
    void cleanupTestCase();

    void markupBarHighlightsSelection();
    void highlightToolMarksDraggedText();
    void penDraws();
    void areaToolDragsBox();
    void tinyAreaIsIgnored();
    void notePlacedAndTyped();
    void emptyNoteGoes();
    void undoAndRedoFromKeyboard();
    void selectToolSelects();
    void handSelectsAnnotations();
    void dragMovesDrawing();
    void gripResizesArea();
    void barRecolours();
    void markColourCarriesOpacity();
    void barStylesArea();
    void barColoursFill();
    void areaToolFills();
    void deleteKeyDeletes();
    void touchingHighlightsJoin();
    void rangeHandleChangesText();
    void noteOnMark();
    void penPlacesLine();
    void linePointsMoveAndBend();
    void lineCloses();
    void toolClickSelectsItsOwn();
    void penDrawsDashed();
    void savesToFile();
    void annotationsPanelLists();
    void overviewRotatesAndDeletes();
    void overviewMovesAndInsertsPages();
    void readsFileChangedOnDisk();
    void asksWhenBothChanged();
    void preferencesChangeSaving();
    // Closes the document: keep it last.
    void asksBeforeClosingUnsaved();

private:
    QPointF windowPoint(int page, qreal x, qreal y);
    void selectTool(const QString &tool);
    void drag(const QList<QPointF> &points);
    void click(QQuickItem *item);
    QVariantList annotations(int page) { return m_document->annotations(page); }
    QVariantMap annotation(int id);
    int selectedId();
    void clickAt(qreal x, qreal y);
    QList<QPointF> linePoints(int id);
    void setPenStroke(const QString &stroke);
    void waitBetweenClicks() { QTest::qWait(QGuiApplication::styleHints()->mouseDoubleClickInterval() + 50); }

    QTemporaryDir m_dir;
    QString m_path;
    std::unique_ptr<QQmlApplicationEngine> m_engine;
    QQuickWindow *m_window = nullptr;
    QQuickItem *m_pane = nullptr;
    QQuickItem *m_pages = nullptr;
    PdfDocument *m_document = nullptr;
    int m_line = 0;
};

void AnnotatingTest::initTestCase()
{
    QQuickStyle::setStyle(QStringLiteral("Basic"));
    QCoreApplication::setOrganizationName(QStringLiteral("NoteIt"));
    QCoreApplication::setOrganizationDomain(QStringLiteral("noteit.org"));
    QCoreApplication::setApplicationName(QStringLiteral("NoteItTests"));
    QVERIFY(m_dir.isValid());
    // Keep the tests' settings away from the app's own.
    QSettings::setDefaultFormat(QSettings::IniFormat);
    QSettings::setPath(QSettings::IniFormat, QSettings::UserScope, m_dir.filePath(QStringLiteral("settings")));

    // A copy: the fixture is never written.
    m_path = m_dir.filePath(QStringLiteral("text.pdf"));
    QVERIFY(QFile::copy(kText, m_path));
    QFile::setPermissions(m_path, QFile::ReadOwner | QFile::WriteOwner);

    // These tests expect changes to be saved and files read again on their own.
    QSettings().setValue(QStringLiteral("autosave"), true);
    QSettings().setValue(QStringLiteral("autoReload"), true);

    m_engine = std::make_unique<QQmlApplicationEngine>();
    m_engine->addImageProvider(QStringLiteral("pages"), new PageImageProvider);
    m_engine->addImageProvider(QStringLiteral("icon"), new IconProvider);
    m_engine->addImageProvider(QStringLiteral("filethumb"), new FileThumbnailProvider);
    m_engine->setInitialProperties({{QStringLiteral("initialFile"), QUrl::fromLocalFile(m_path)}});
    m_engine->loadFromModule("NoteIt", "Main");
    QVERIFY(!m_engine->rootObjects().isEmpty());
    m_window = qobject_cast<QQuickWindow *>(m_engine->rootObjects().constFirst());
    QVERIFY(m_window);
    QVERIFY(QTest::qWaitForWindowExposed(m_window));
    QTRY_VERIFY(m_window->property("currentPane").value<QQuickItem *>());
    m_pane = m_window->property("currentPane").value<QQuickItem *>();
    m_pages = m_pane->property("view").value<QQuickItem *>();
    m_document = m_pane->property("document").value<PdfDocument *>();
    QVERIFY(m_pages && m_document);
    QTRY_VERIFY(windowPoint(0, kLeft, lineY(1)).x() >= 0);
    QVERIFY(m_document->canAnnotate());
}

void AnnotatingTest::cleanupTestCase()
{
    m_engine.reset();
}

QPointF AnnotatingTest::windowPoint(int page, qreal x, qreal y)
{
    QVariant result;
    QMetaObject::invokeMethod(m_pages, "viewPoint", Q_RETURN_ARG(QVariant, result),
                              Q_ARG(QVariant, page), Q_ARG(QVariant, x), Q_ARG(QVariant, y));
    if (!result.isValid() || result.isNull())
        return QPointF(-1, -1);
    return m_pages->mapToScene(result.toPointF());
}

void AnnotatingTest::selectTool(const QString &tool)
{
    QMetaObject::invokeMethod(m_pane, "selectTool", Q_ARG(QVariant, tool));
    QCOMPARE(m_pane->property("tool").toString(), tool);
}

/// A drag through page-0 points.
void AnnotatingTest::drag(const QList<QPointF> &points)
{
    waitBetweenClicks();
    const QPoint first = windowPoint(0, points.first().x(), points.first().y()).toPoint();
    QTest::mousePress(m_window, Qt::LeftButton, {}, first);
    QPoint last = first;
    for (const QPointF &p : points.mid(1)) {
        last = windowPoint(0, p.x(), p.y()).toPoint();
        QTest::mouseMove(m_window, last);
    }
    QTest::mouseRelease(m_window, Qt::LeftButton, {}, last);
}

void AnnotatingTest::click(QQuickItem *item)
{
    QVERIFY(item);
    QVERIFY(item->isVisible());
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, item->mapToScene(QPointF(item->width() / 2, item->height() / 2)).toPoint());
}

QVariantMap AnnotatingTest::annotation(int id)
{
    for (const QVariant &a : annotations(0)) {
        if (a.toMap()["id"].toInt() == id)
            return a.toMap();
    }
    return {};
}

int AnnotatingTest::selectedId()
{
    const QJSValue selected = m_pages->property("selectedAnnotation").value<QJSValue>();
    return selected.isObject() ? selected.property("id").toInt() : 0;
}

/// A click at a page-0 point.
void AnnotatingTest::clickAt(qreal x, qreal y)
{
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, windowPoint(0, x, y).toPoint());
}

void AnnotatingTest::markupBarHighlightsSelection()
{
    selectTool(QStringLiteral("hand"));
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("markupBar"));
    QVERIFY(bar);
    QVERIFY(!bar->isVisible());

    drag({{kLeft + 1, lineY(1)}, {120, lineY(1)}, {200, lineY(1)}});
    auto *selection = m_pages->property("selection").value<TextSelection *>();
    QVERIFY(selection->hasSelection());
    QTRY_VERIFY(bar->isVisible());

    click(findItem(bar, QStringLiteral("markup-green")));
    const QVariantList list = annotations(0);
    QCOMPARE(list.size(), 1);
    const QVariantMap a = list[0].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("highlight"));
    QCOMPARE(a["lines"].toList().size(), 1);
    QCOMPARE(a["color"].value<QColor>().name(), QStringLiteral("#4dcc59"));
    QVERIFY(!selection->hasSelection());
    QVERIFY(!bar->isVisible());
}

void AnnotatingTest::highlightToolMarksDraggedText()
{
    selectTool(QStringLiteral("underline"));
    QCOMPARE(m_pane->property("mode").toString(), QStringLiteral("annotate"));
    // Two lines: one underline, a rectangle per line.
    drag({{kLeft + 1, lineY(3)}, {200, lineY(4)}, {250, lineY(4)}});
    const QVariantList list = annotations(0);
    QCOMPARE(list.size(), 2);
    const QVariantMap a = list[1].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("underline"));
    QCOMPARE(a["lines"].toList().size(), 2);
    // Lines meet without overlapping, so the colour is even.
    const QVariantMap first = a["lines"].toList()[0].toMap(), second = a["lines"].toList()[1].toMap();
    QVERIFY(first["y"].toReal() + first["height"].toReal() <= second["y"].toReal() + 0.01);
    QVERIFY(!m_pages->property("selection").value<TextSelection *>()->hasSelection());
    // The bar is for the reading tools.
    QVERIFY(!m_pages->findChild<QQuickItem *>(QStringLiteral("markupBar"))->isVisible());
}

void AnnotatingTest::penDraws()
{
    selectTool(QStringLiteral("ink"));
    // Over the text too: the pen draws, it doesn't select.
    drag({{100, lineY(6)}, {150, lineY(8)}, {200, lineY(6)}, {250, lineY(8)}});
    const QVariantList list = annotations(0);
    QCOMPARE(list.size(), 3);
    const QVariantMap a = list[2].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("ink"));
    QCOMPARE(a["strokes"].toList().size(), 1);
    QVERIFY(a["strokes"].toList()[0].toList().size() >= 4);
    QCOMPARE(a["lineWidth"].toReal(), 2.0);
    QVERIFY(!m_pages->property("selection").value<TextSelection *>()->hasSelection());
}

void AnnotatingTest::areaToolDragsBox()
{
    selectTool(QStringLiteral("area"));
    drag({{100, lineY(12)}, {200, lineY(14)}, {300, lineY(16)}});
    const QVariantList list = annotations(0);
    QCOMPARE(list.size(), 4);
    const QVariantMap a = list[3].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("area"));
    // The box plus half the line width each side; the mouse moves in whole pixels.
    QVERIFY(qAbs(a["width"].toReal() - 202) < 3);
    QVERIFY(qAbs(a["height"].toReal() - (lineY(16) - lineY(12) + 2)) < 3);
}

void AnnotatingTest::tinyAreaIsIgnored()
{
    drag({{400, lineY(20)}, {401, lineY(20)}});
    QCOMPARE(annotations(0).size(), 4);
}

void AnnotatingTest::notePlacedAndTyped()
{
    selectTool(QStringLiteral("note"));
    auto *card = m_pages->findChild<QQuickItem *>(QStringLiteral("noteCard"));
    QVERIFY(card);
    QVERIFY(!card->isVisible());
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, windowPoint(0, 560, lineY(18)).toPoint());
    QCOMPARE(annotations(0).size(), 5);
    QTRY_VERIFY(card->isVisible());
    QTRY_VERIFY(card->findChild<QQuickItem *>(QStringLiteral("noteText"))->hasActiveFocus());
    for (const QChar c : QStringLiteral("Read this")) {
        QKeyEvent press(QEvent::KeyPress, 0, Qt::NoModifier, QString(c));
        QKeyEvent release(QEvent::KeyRelease, 0, Qt::NoModifier, QString(c));
        QCoreApplication::sendEvent(m_window, &press);
        QCoreApplication::sendEvent(m_window, &release);
    }
    QTest::keyClick(m_window, Qt::Key_Escape);
    QVERIFY(!card->isVisible());
    const QVariantMap a = annotations(0)[4].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("note"));
    QCOMPARE(a["contents"].toString(), QStringLiteral("Read this"));
    QCOMPARE(m_document->undoName(), QStringLiteral("Edit Note"));
}

void AnnotatingTest::emptyNoteGoes()
{
    auto *card = m_pages->findChild<QQuickItem *>(QStringLiteral("noteCard"));
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, windowPoint(0, 560, lineY(10)).toPoint());
    QCOMPARE(annotations(0).size(), 6);
    QTRY_VERIFY(card->isVisible());
    QTest::keyClick(m_window, Qt::Key_Escape);
    QCOMPARE(annotations(0).size(), 5);
    // Taken back, not deleted: nothing to undo about it.
    QCOMPARE(m_document->undoName(), QStringLiteral("Edit Note"));
}

void AnnotatingTest::undoAndRedoFromKeyboard()
{
    selectTool(QStringLiteral("hand"));
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier); // the note's text
    QCOMPARE(annotations(0)[4].toMap()["contents"].toString(), QString());
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier); // the note
    QCOMPARE(annotations(0).size(), 4);
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier);
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier);
    QCOMPARE(annotations(0).size(), 5);
    QCOMPARE(annotations(0)[4].toMap()["contents"].toString(), QStringLiteral("Read this"));
}

void AnnotatingTest::selectToolSelects()
{
    selectTool(QStringLiteral("select"));
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QVERIFY(bar);
    QVERIFY(!bar->isVisible());

    // On the drawing's stroke (through (150, line 8)).
    clickAt(150, lineY(8));
    const int ink = annotations(0)[2].toMap()["id"].toInt();
    QCOMPARE(selectedId(), ink);
    QTRY_VERIFY(bar->isVisible());
    QVERIFY(findItem(bar, QStringLiteral("annotationLineStyle"))->isVisible());
    QVERIFY(!findItem(bar, QStringLiteral("annotationAreaStyle"))->isVisible());

    // Off it: nothing.
    clickAt(500, lineY(10));
    QCOMPARE(selectedId(), 0);
    QVERIFY(!bar->isVisible());
}

void AnnotatingTest::handSelectsAnnotations()
{
    selectTool(QStringLiteral("hand"));
    const int ink = annotations(0)[2].toMap()["id"].toInt();

    // Off (the default): a click on the drawing goes through.
    clickAt(150, lineY(8));
    QCOMPARE(selectedId(), 0);

    // On: it selects it, and leaves it where it was.
    const QVariantMap before = annotation(ink);
    m_pages->setProperty("handSelectsAnnotations", true);
    clickAt(150, lineY(8));
    QCOMPARE(selectedId(), ink);
    QCOMPARE(annotation(ink)["x"], before["x"]);
    QTRY_VERIFY(m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"))->isVisible());

    m_pages->setProperty("handSelectsAnnotations", false);
    selectTool(QStringLiteral("select"));
    clickAt(500, lineY(10));
    QCOMPARE(selectedId(), 0);
}

void AnnotatingTest::dragMovesDrawing()
{
    const int ink = annotations(0)[2].toMap()["id"].toInt();
    const QVariantMap before = annotation(ink);
    drag({{200, lineY(6)}, {210, lineY(6) + 10}, {220, lineY(6) + 15}, {230, lineY(6) + 20}});
    QCOMPARE(selectedId(), ink);
    const QVariantMap after = annotation(ink);
    QVERIFY(qAbs(after["x"].toReal() - before["x"].toReal() - 30) < 2);
    QVERIFY(qAbs(after["y"].toReal() - before["y"].toReal() - 20) < 2);
    // The whole drag is one step.
    QCOMPARE(m_document->undoName(), QStringLiteral("Move"));
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QVERIFY(qAbs(annotation(ink)["x"].toReal() - before["x"].toReal()) < 0.01);
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier | Qt::ShiftModifier);
    QVERIFY(qAbs(annotation(ink)["x"].toReal() - after["x"].toReal()) < 0.01);
}

void AnnotatingTest::gripResizesArea()
{
    const int area = annotations(0)[3].toMap()["id"].toInt();
    // Inside an area is the page's text: only its outline picks it.
    clickAt(200, lineY(14));
    QCOMPARE(selectedId(), 0);
    clickAt(100, lineY(14));
    QCOMPARE(selectedId(), area);

    const QVariantMap before = annotation(area);
    const qreal right = before["x"].toReal() + before["width"].toReal();
    const qreal bottom = before["y"].toReal() + before["height"].toReal();
    drag({{right, bottom}, {right + 20, bottom + 10}, {right + 40, bottom + 20}});
    const QVariantMap after = annotation(area);
    QVERIFY(qAbs(after["x"].toReal() - before["x"].toReal()) < 0.01);
    QVERIFY(qAbs(after["width"].toReal() - before["width"].toReal() - 40) < 2);
    QVERIFY(qAbs(after["height"].toReal() - before["height"].toReal() - 20) < 2);
    QCOMPARE(m_document->undoName(), QStringLiteral("Resize"));
    QCOMPARE(selectedId(), area);
}

void AnnotatingTest::barRecolours()
{
    const int area = selectedId();
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QTRY_VERIFY(bar->isVisible());
    click(findItem(bar, QStringLiteral("annotationColor-blue")));
    QCOMPARE(annotation(area)["color"].value<QColor>().name(), QStringLiteral("#3385fa"));
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Colour"));
}

void AnnotatingTest::markColourCarriesOpacity()
{
    const int area = selectedId();
    int mark = 0;
    for (const QVariant &v : annotations(0))
        if (v.toMap()["kind"].toString() == QStringLiteral("highlight")) {
            mark = v.toMap()["id"].toInt();
            break;
        }
    QVERIFY(mark > 0);
    QMetaObject::invokeMethod(m_pages, "select", Q_ARG(QVariant, 0), Q_ARG(QVariant, mark));
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QTRY_VERIFY(bar->isVisible());
    // A mark has no line style: its opacity comes with its colour.
    QVERIFY(!findItem(bar, QStringLiteral("annotationLineStyle"))->isVisible());
    QVERIFY(!findItem(bar, QStringLiteral("annotationAreaStyle"))->isVisible());
    QQuickItem *well = findItem(bar, QStringLiteral("annotationCustomColour"));
    QVERIFY(well && well->property("allowsOpacity").toBool());
    QMetaObject::invokeMethod(well, "chosen", Q_ARG(QColor, QColor(255, 0, 0, 128)));
    QCOMPARE(annotation(mark)["color"].value<QColor>().name(), QStringLiteral("#ff0000"));
    QVERIFY(qAbs(annotation(mark)["opacity"].toReal() - 0.5) < 0.01);
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Colour"));
    QVERIFY(well->property("isSelected").toBool());
    // A preset is opaque.
    click(findItem(bar, QStringLiteral("annotationColor-blue")));
    QVERIFY(qAbs(annotation(mark)["opacity"].toReal() - 1) < 0.01);
    QVERIFY(!well->property("isSelected").toBool());

    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QVERIFY(qAbs(annotation(mark)["opacity"].toReal() - 1) < 0.01);
    QVERIFY(annotation(mark)["color"].value<QColor>().name() != QStringLiteral("#ff0000"));
    QMetaObject::invokeMethod(m_pages, "select", Q_ARG(QVariant, 0), Q_ARG(QVariant, area));
    QCOMPARE(selectedId(), area);
}

namespace {

/// Opens a panel button's panel; its contents.
QQuickItem *openPanel(QQuickItem *button, const QString &panelName, std::function<void(QQuickItem *)> click)
{
    click(button);
    auto *panel = button->findChild<QObject *>(panelName);
    if (!panel || !QTest::qWaitFor([&] { return panel->property("opened").toBool(); }))
        return nullptr;
    return panel->property("contentItem").value<QQuickItem *>();
}

void closePanel(QQuickItem *button, const QString &panelName)
{
    if (auto *panel = button->findChild<QObject *>(panelName))
        panel->setProperty("visible", false);
}

} // namespace

void AnnotatingTest::barStylesArea()
{
    const int area = selectedId();
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QTRY_VERIFY(bar->isVisible());
    QVERIFY(!findItem(bar, QStringLiteral("annotationLineStyle"))->isVisible());
    QQuickItem *styleButton = findItem(bar, QStringLiteral("annotationAreaStyle"));
    QQuickItem *parts = openPanel(styleButton, QStringLiteral("annotationAreaPanel"), [this](QQuickItem *item) { click(item); });
    QVERIFY(parts);
    QQuickItem *outlineButton = findItem(parts, QStringLiteral("outline"));
    QQuickItem *fillButton = findItem(parts, QStringLiteral("fill"));
    QVERIFY(outlineButton->property("active").toBool());
    QVERIFY(!fillButton->property("active").toBool());
    QVERIFY(!findItem(parts, QStringLiteral("fillOpacity"))->isVisible());

    // Filled, at the Area tool's 50%.
    click(fillButton);
    QTRY_VERIFY(annotation(area)["filled"].toBool());
    QVERIFY(qAbs(annotation(area)["fillOpacity"].toReal() - 0.5) < 0.01);
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Fill"));
    QVERIFY(fillButton->property("active").toBool());
    QVERIFY(findItem(parts, QStringLiteral("fillOpacity"))->isVisible());
    QCOMPARE(styleButton->property("iconName").toString(), QStringLiteral("square-dashed-filled"));

    // No outline, then the outline back at the Area tool's thickness.
    click(outlineButton);
    QTRY_COMPARE(annotation(area)["lineWidth"].toReal(), 0.0);
    QVERIFY(!outlineButton->property("active").toBool());
    QVERIFY(!findItem(parts, QStringLiteral("customWidth"))->isVisible());
    // The fill can't go too: an area keeps one of them.
    click(fillButton);
    QVERIFY(annotation(area)["filled"].toBool());
    click(outlineButton);
    QTRY_COMPARE(annotation(area)["lineWidth"].toReal(), 2.0);
    QCOMPARE(m_document->undoName(), QStringLiteral("Add Outline"));

    // Any thickness, typed.
    QQuickItem *field = findItem(parts, QStringLiteral("customWidth"));
    QVERIFY(field && field->isVisible());
    field->setProperty("text", QStringLiteral("3.5"));
    QMetaObject::invokeMethod(field, "commit");
    QVERIFY(qAbs(annotation(area)["lineWidth"].toReal() - 3.5) < 0.01);

    // Dotted, staying dotted at another thickness.
    click(findItem(parts, QStringLiteral("dash-dotted")));
    QCOMPARE(annotation(area)["dash"].toString(), QStringLiteral("dotted"));
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Line Style"));
    click(findItem(parts, QStringLiteral("width-4")));
    QCOMPARE(annotation(area)["lineWidth"].toReal(), 4.0);
    QCOMPARE(annotation(area)["dash"].toString(), QStringLiteral("dotted"));

    // The outline's opacity and the fill's, each its own (as the sliders report them when let go).
    QMetaObject::invokeMethod(parts, "opacityChosen", Q_ARG(double, 0.6));
    QMetaObject::invokeMethod(parts, "fillOpacityChosen", Q_ARG(double, 0.3));
    QVERIFY(qAbs(annotation(area)["opacity"].toReal() - 0.6) < 0.01);
    QVERIFY(qAbs(annotation(area)["fillOpacity"].toReal() - 0.3) < 0.01);

    // NOTEIT_TEST_SNAPSHOT6=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT6"); !path.isEmpty()) {
        QTest::qWait(400);
        m_window->grabWindow().save(path);
    }

    closePanel(styleButton, QStringLiteral("annotationAreaPanel"));
    m_pages->forceActiveFocus();
    for (int i = 0; i < 8; ++i)
        QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QVERIFY(!annotation(area)["filled"].toBool());
    QVERIFY(qAbs(annotation(area)["opacity"].toReal() - 1) < 0.01);
    QCOMPARE(annotation(area)["dash"].toString(), QStringLiteral("solid"));
    QCOMPARE(annotation(area)["lineWidth"].toReal(), 2.0);
}

void AnnotatingTest::barColoursFill()
{
    const int area = selectedId();
    QVERIFY(area > 0);
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QTRY_VERIFY(bar->isVisible());
    QQuickItem *styleButton = findItem(bar, QStringLiteral("annotationAreaStyle"));
    QQuickItem *parts = openPanel(styleButton, QStringLiteral("annotationAreaPanel"), [this](QQuickItem *item) { click(item); });
    QVERIFY(parts);

    // Filled: the fill's colour row, linked to the outline.
    click(findItem(parts, QStringLiteral("fill")));
    QTRY_VERIFY(annotation(area)["filled"].toBool());
    QVERIFY(!annotation(area)["fillColor"].isValid());
    QQuickItem *same = findItem(parts, QStringLiteral("fillSameAsOutline"));
    QTRY_VERIFY(same->isVisible());
    QVERIFY(same->property("active").toBool());

    // A fill of its own colour, kept when the outline's changes.
    // Below the window's bottom edge here (the panel opens downwards): pressed directly.
    QMetaObject::invokeMethod(findItem(parts, QStringLiteral("fill-yellow")), "clicked");
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Fill Colour"));
    QCOMPARE(annotation(area)["fillColor"].value<QColor>().name(), QStringLiteral("#ffd11a"));
    QVERIFY(!same->property("active").toBool());
    closePanel(styleButton, QStringLiteral("annotationAreaPanel"));
    click(findItem(bar, QStringLiteral("annotationColor-green")));
    QVERIFY(qAbs(annotation(area)["color"].value<QColor>().greenF() - QColor(QStringLiteral("#4dcc59")).greenF()) < 0.01);
    QCOMPARE(annotation(area)["fillColor"].value<QColor>().name(), QStringLiteral("#ffd11a"));

    // Linked again.
    parts = openPanel(styleButton, QStringLiteral("annotationAreaPanel"), [this](QQuickItem *item) { click(item); });
    // Below the window's bottom edge here (the panel opens downwards): pressed directly.
    QMetaObject::invokeMethod(findItem(parts, QStringLiteral("fillSameAsOutline")), "clicked");
    QVERIFY(!annotation(area)["fillColor"].isValid());
    closePanel(styleButton, QStringLiteral("annotationAreaPanel"));

    m_pages->forceActiveFocus();
    for (int i = 0; i < 4; ++i)
        QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QVERIFY(!annotation(area)["filled"].toBool());
}

void AnnotatingTest::areaToolFills()
{
    const int area = selectedId();
    QQuickItem *modeSwitch = findItem(m_window->contentItem(), QStringLiteral("modeSwitch"));
    QVERIFY(modeSwitch);
    const auto clicker = [this](QQuickItem *item) { click(item); };
    // The Area tool's ▾: its outline and fill, as in a selected area's bar.
    selectTool(QStringLiteral("area"));
    QQuickItem *options = findItem(modeSwitch, QStringLiteral("areaOptions"));
    QQuickItem *parts = openPanel(options, QStringLiteral("areaPanel"), clicker);
    QVERIFY(parts);
    QQuickItem *fillButton = findItem(parts, QStringLiteral("fill"));
    click(fillButton);
    QTRY_VERIFY(fillButton->property("active").toBool());
    QCOMPARE(m_pane->property("tool").toString(), QStringLiteral("area"));
    // Clicking in it leaves the menu open, showing the fill's opacity.
    QVERIFY(options->findChild<QObject *>(QStringLiteral("areaPanel"))->property("opened").toBool());
    QVERIFY(findItem(parts, QStringLiteral("fillOpacity"))->isVisible());
    closePanel(options, QStringLiteral("areaPanel"));

    drag({{400, lineY(12)}, {450, lineY(14)}, {500, lineY(16)}});
    const QVariantList list = annotations(0);
    QCOMPARE(list.size(), 6);
    const QVariantMap a = list[5].toMap();
    QCOMPARE(a["kind"].toString(), QStringLiteral("area"));
    QVERIFY(a["filled"].toBool());
    QVERIFY(qAbs(a["fillOpacity"].toReal() - 0.5) < 0.01);
    QVERIFY(qAbs(a["opacity"].toReal() - 1) < 0.01);

    // NOTEIT_TEST_SNAPSHOT7=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT7"); !path.isEmpty()) {
        QTest::qWait(400);
        m_window->grabWindow().save(path);
    }
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QCOMPARE(annotations(0).size(), 5);

    // Fill only: no outline.
    parts = openPanel(options, QStringLiteral("areaPanel"), clicker);
    QQuickItem *outlineButton = findItem(parts, QStringLiteral("outline"));
    click(outlineButton);
    QTRY_VERIFY(!outlineButton->property("active").toBool());
    // The fill can't go too: an area keeps one of them.
    click(fillButton);
    QVERIFY(fillButton->property("active").toBool());
    closePanel(options, QStringLiteral("areaPanel"));
    drag({{520, lineY(2)}, {540, lineY(3)}, {560, lineY(4)}});
    QCOMPARE(annotations(0).size(), 6);
    QVERIFY(annotations(0)[5].toMap()["filled"].toBool());
    QCOMPARE(annotations(0)[5].toMap()["lineWidth"].toReal(), 0.0);
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QCOMPARE(annotations(0).size(), 5);
    // Back as it was: outline only, the first area picked.
    QMetaObject::invokeMethod(modeSwitch, "chooseAreaStyle",
                              Q_ARG(QVariant, QVariantMap({{"outline", true}, {"fill", false}})));
    clickAt(100, lineY(14));
    QCOMPARE(selectedId(), area);
}

void AnnotatingTest::penDrawsDashed()
{
    // The Pen's line style, from the toolbar: a dashed drawing.
    selectTool(QStringLiteral("ink"));
    QQuickItem *modeSwitch = findItem(m_window->contentItem(), QStringLiteral("modeSwitch"));
    QQuickItem *button = findItem(modeSwitch, QStringLiteral("lineStyle"));
    QVERIFY(button && button->isVisible());
    QQuickItem *controls = openPanel(button, QStringLiteral("lineStylePanel"), [this](QQuickItem *item) { click(item); });
    QVERIFY(controls);
    click(findItem(controls, QStringLiteral("dash-dashed")));
    closePanel(button, QStringLiteral("lineStylePanel"));
    const int count = annotations(0).size();
    drag({{400, lineY(16)}, {450, lineY(17)}, {500, lineY(18)}});
    QCOMPARE(annotations(0).size(), count + 1);
    QCOMPARE(annotations(0)[count].toMap()["dash"].toString(), QStringLiteral("dashed"));
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QCOMPARE(annotations(0).size(), count);
    // Back to solid, and the Select tool.
    openPanel(button, QStringLiteral("lineStylePanel"), [this](QQuickItem *item) { click(item); });
    click(findItem(controls, QStringLiteral("dash-solid")));
    closePanel(button, QStringLiteral("lineStylePanel"));
    selectTool(QStringLiteral("select"));
}

void AnnotatingTest::deleteKeyDeletes()
{
    QVERIFY(selectedId() > 0);
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Delete);
    QCOMPARE(annotations(0).size(), 4);
    QCOMPARE(selectedId(), 0);
    QCOMPARE(m_document->undoName(), QStringLiteral("Delete Area"));
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QCOMPARE(annotations(0).size(), 5);
}

void AnnotatingTest::touchingHighlightsJoin()
{
    // Green from inside line 1's green highlight to further along: it grows.
    selectTool(QStringLiteral("hand"));
    drag({{180, lineY(1)}, {220, lineY(1)}, {260, lineY(1)}});
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("markupBar"));
    QTRY_VERIFY(bar->isVisible());
    click(findItem(bar, QStringLiteral("markup-green")));
    QCOMPARE(annotations(0).size(), 5);
    const QVariantList lines = annotations(0)[0].toMap()["lines"].toList();
    QCOMPARE(lines.size(), 1);
    const QVariantMap line = lines[0].toMap();
    QVERIFY(line["x"].toReal() < kLeft + 1);
    QVERIFY(line["x"].toReal() + line["width"].toReal() > 255);
}

void AnnotatingTest::rangeHandleChangesText()
{
    // A click on a mark with a markup tool picks it rather than marking anything.
    selectTool(QStringLiteral("highlight"));
    const int mark = annotations(0)[0].toMap()["id"].toInt();
    clickAt(120, lineY(1));
    QCOMPARE(selectedId(), mark);
    QCOMPARE(annotations(0).size(), 5);

    // Its end handle, dragged further along the line.
    const QVariantMap line = annotation(mark)["lines"].toList()[0].toMap();
    const qreal end = line["x"].toReal() + line["width"].toReal();
    const qreal y = line["y"].toReal() + line["height"].toReal() / 2;
    // While dragged, the page leaves the mark out and a preview follows the pointer.
    waitBetweenClicks();
    QTest::mousePress(m_window, Qt::LeftButton, {}, windowPoint(0, end, y).toPoint());
    QTest::mouseMove(m_window, windowPoint(0, end + 30, y).toPoint());
    QTest::mouseMove(m_window, windowPoint(0, end + 60, y).toPoint());
    QTRY_VERIFY(annotation(mark)["hidden"].toBool());
    QCOMPARE(annotation(mark)["lines"].toList()[0].toMap(), line);
    QObject *pointer = findItem(m_pages, QStringLiteral("pagePointer"));
    QVERIFY(pointer);
    QTRY_VERIFY(!pointer->property("rangeLines").toList().isEmpty());
    QTest::mouseRelease(m_window, Qt::LeftButton, {}, windowPoint(0, end + 60, y).toPoint());
    QVERIFY(!annotation(mark)["hidden"].toBool());
    QVERIFY(pointer->property("rangeLines").isNull() || pointer->property("rangeLines").toList().isEmpty());
    const QVariantMap after = annotation(mark)["lines"].toList()[0].toMap();
    QVERIFY(after["x"].toReal() + after["width"].toReal() > end + 40);
    QVERIFY(qAbs(after["x"].toReal() - line["x"].toReal()) < 0.5);
    QCOMPARE(m_document->undoName(), QStringLiteral("Change Range"));
}

void AnnotatingTest::noteOnMark()
{
    selectTool(QStringLiteral("select"));
    const int mark = annotations(0)[0].toMap()["id"].toInt();
    clickAt(120, lineY(1));
    QCOMPARE(selectedId(), mark);
    auto *bar = m_pages->findChild<QQuickItem *>(QStringLiteral("annotationBar"));
    QTRY_VERIFY(bar->isVisible());
    QVERIFY(!findItem(m_pages, QStringLiteral("noteMarker")));
    click(findItem(bar, QStringLiteral("annotationNote")));

    auto *card = m_pages->findChild<QQuickItem *>(QStringLiteral("noteCard"));
    QTRY_VERIFY(card->isVisible());
    QTRY_VERIFY(card->findChild<QQuickItem *>(QStringLiteral("noteText"))->hasActiveFocus());
    for (const QChar c : QStringLiteral("Why")) {
        QKeyEvent press(QEvent::KeyPress, 0, Qt::NoModifier, QString(c));
        QKeyEvent release(QEvent::KeyRelease, 0, Qt::NoModifier, QString(c));
        QCoreApplication::sendEvent(m_window, &press);
        QCoreApplication::sendEvent(m_window, &release);
    }
    QTest::keyClick(m_window, Qt::Key_Escape);
    QCOMPARE(annotation(mark)["contents"].toString(), QStringLiteral("Why"));
    // A post-it in the margin shows it, and opens it.
    QTRY_VERIFY(findItem(m_pages, QStringLiteral("noteMarker")));
    click(findItem(m_pages, QStringLiteral("noteMarker")));
    QTRY_VERIFY(card->isVisible());

    // Emptied, the note goes and the mark stays.
    QTRY_VERIFY(card->findChild<QQuickItem *>(QStringLiteral("noteText"))->hasActiveFocus());
    card->setProperty("text", QString());
    QTest::keyClick(m_window, Qt::Key_Escape);
    QCOMPARE(annotations(0).size(), 5);
    QCOMPARE(annotation(mark)["contents"].toString(), QString());
    QTRY_VERIFY(!findItem(m_pages, QStringLiteral("noteMarker")));
}

QList<QPointF> AnnotatingTest::linePoints(int id)
{
    QList<QPointF> points;
    for (const QVariant &p : annotation(id)["linePoints"].toList())
        points.append(p.toPointF());
    return points;
}

void AnnotatingTest::setPenStroke(const QString &stroke)
{
    QObject *settings = m_engine->singletonInstance<QObject *>("NoteIt", "AppSettings");
    QVERIFY(settings);
    settings->setProperty("penStroke", stroke);
}

/// The Pen's Line stroke: a click for each point, a double click on the last.
void AnnotatingTest::penPlacesLine()
{
    setPenStroke(QStringLiteral("line"));
    selectTool(QStringLiteral("ink"));
    const int before = annotations(0).size();
    clickAt(380, lineY(4));
    clickAt(440, lineY(2));
    clickAt(500, lineY(6));
    QCOMPARE(annotations(0).size(), before); // still being drawn
    QTest::mouseClick(m_window, Qt::LeftButton, {}, windowPoint(0, 500, lineY(6)).toPoint());
    QCOMPARE(annotations(0).size(), before + 1);
    const QVariantMap line = annotations(0).last().toMap();
    QCOMPARE(line["kind"].toString(), QStringLiteral("ink"));
    QCOMPARE(line["lineClosed"].toBool(), false);
    QCOMPARE(m_document->undoName(), QStringLiteral("Draw Line"));
    m_line = line["id"].toInt();
    // Selected, with its points shown.
    QCOMPARE(selectedId(), m_line);
    const QList<QPointF> points = linePoints(m_line);
    QCOMPARE(points.size(), 3);
    QVERIFY(QLineF(points[1], QPointF(440, lineY(2))).length() < 1.5);
    QTRY_VERIFY(findItem(m_pages, QStringLiteral("linePoint")));
    QTRY_VERIFY(findItem(m_pages, QStringLiteral("lineMidpoint")));
}

void AnnotatingTest::linePointsMoveAndBend()
{
    // Its middle point dragged down.
    const QPointF middle = linePoints(m_line)[1];
    drag({middle, middle + QPointF(0, 10), middle + QPointF(0, 20)});
    QVERIFY(QLineF(linePoints(m_line)[1], middle + QPointF(0, 20)).length() < 1.5);
    QCOMPARE(linePoints(m_line).size(), 3);
    QCOMPARE(m_document->undoName(), QStringLiteral("Move Point"));

    // The handle halfway along the first span pulled out: a new point there.
    QVariantList points;
    for (const QPointF &p : linePoints(m_line))
        points.append(p);
    const QPointF half = m_document->splineMidpoints(points, false).first().toPointF();
    drag({half, half + QPointF(0, -10), half + QPointF(0, -25)});
    QCOMPARE(linePoints(m_line).size(), 4);
    QVERIFY(QLineF(linePoints(m_line)[1], half + QPointF(0, -25)).length() < 1.5);
    QCOMPARE(m_document->undoName(), QStringLiteral("Add Point"));

    // A double click on that point takes it away again.
    const QPoint added = windowPoint(0, linePoints(m_line)[1].x(), linePoints(m_line)[1].y()).toPoint();
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, added);
    QTest::mouseClick(m_window, Qt::LeftButton, {}, added);
    QCOMPARE(linePoints(m_line).size(), 3);
    QCOMPARE(m_document->undoName(), QStringLiteral("Remove Point"));
}

/// A click on the first point closes the line into a loop.
void AnnotatingTest::lineCloses()
{
    const int before = annotations(0).size();
    clickAt(380, lineY(9));
    clickAt(460, lineY(9));
    clickAt(420, lineY(13));
    clickAt(380, lineY(9));
    QCOMPARE(annotations(0).size(), before + 1);
    const QVariantMap loop = annotations(0).last().toMap();
    QVERIFY(loop["lineClosed"].toBool());
    QCOMPARE(loop["linePoints"].toList().size(), 3);
    QVERIFY(m_document->removeAnnotation(0, loop["id"].toInt()));

    // Return finishes an open one; Escape with a single point drops it.
    clickAt(380, lineY(9));
    clickAt(460, lineY(9));
    m_pages->forceActiveFocus();
    QTest::keyClick(m_window, Qt::Key_Return);
    QCOMPARE(annotations(0).size(), before + 1);
    QCOMPARE(annotations(0).last().toMap()["linePoints"].toList().size(), 2);
    QVERIFY(m_document->removeAnnotation(0, annotations(0).last().toMap()["id"].toInt()));
    clickAt(380, lineY(9));
    QTest::keyClick(m_window, Qt::Key_Escape);
    QCOMPARE(annotations(0).size(), before);
}

/// With a drawing tool, a click on something it made selects it instead of drawing.
void AnnotatingTest::toolClickSelectsItsOwn()
{
    setPenStroke(QStringLiteral("freehand"));
    waitBetweenClicks();
    m_pages->setProperty("selectedAnnotation", QVariant());
    QCOMPARE(m_pane->property("tool").toString(), QStringLiteral("ink"));
    const int before = annotations(0).size();
    const QPointF end = linePoints(m_line).last();
    clickAt(end.x(), end.y());
    QCOMPARE(annotations(0).size(), before);
    QCOMPARE(selectedId(), m_line);

    // The note tool opens a note that's there instead of adding one.
    int note = 0;
    QRectF rect;
    for (const QVariant &a : annotations(0)) {
        if (a.toMap()["kind"].toString() == QLatin1String("note")) {
            note = a.toMap()["id"].toInt();
            rect = QRectF(a.toMap()["x"].toReal(), a.toMap()["y"].toReal(),
                          a.toMap()["width"].toReal(), a.toMap()["height"].toReal());
        }
    }
    QVERIFY(note);
    selectTool(QStringLiteral("note"));
    clickAt(rect.center().x(), rect.center().y());
    QCOMPARE(annotations(0).size(), before);
    QCOMPARE(selectedId(), note);
    auto *card = m_pages->findChild<QQuickItem *>(QStringLiteral("noteCard"));
    QTRY_VERIFY(card->isVisible());
    QTest::keyClick(m_window, Qt::Key_Escape);
    QTRY_VERIFY(!card->isVisible());

    QVERIFY(m_document->removeAnnotation(0, m_line));
    selectTool(QStringLiteral("select"));
}

void AnnotatingTest::savesToFile()
{
    QTRY_VERIFY_WITH_TIMEOUT(!m_document->isModified(), 5000);
    QString error;
    const auto saved = MuDocument::open(m_path, &error);
    QVERIFY2(saved, qPrintable(error));
    QCOMPARE(saved->annotations(0).size(), 5);

    // NOTEIT_TEST_SNAPSHOT=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT"); !path.isEmpty()) {
        QTest::qWait(800);
        m_window->grabWindow().save(path);
    }
}

void AnnotatingTest::annotationsPanelLists()
{
    m_pane->setProperty("sidebarVisible", true);
    m_pane->setProperty("sidebarTab", QStringLiteral("annotations"));
    QQuickItem *root = m_window->contentItem();
    QTRY_VERIFY(findItem(root, QStringLiteral("annotationRow")));
    int count = 0;
    for (const QVariant &group : m_document->annotationList())
        count += group.toMap()["items"].toList().size();
    QVERIFY(count >= 5);

    // A click selects it on the page; its note is then edited in place.
    QQuickItem *row = findItem(root, QStringLiteral("annotationRow"));
    click(row);
    const int id = row->property("item").toMap()["id"].toInt();
    QTRY_COMPARE(selectedId(), id);
    QQuickItem *field = findItem(row, QStringLiteral("annotationComment"));
    QTRY_VERIFY(field && field->isVisible());
    click(field);
    QTRY_VERIFY(field->hasActiveFocus());
    QTest::keyClick(m_window, Qt::Key_A, Qt::ControlModifier);
    for (const QChar c : QStringLiteral("Side")) {
        QKeyEvent press(QEvent::KeyPress, 0, Qt::NoModifier, QString(c));
        QKeyEvent release(QEvent::KeyRelease, 0, Qt::NoModifier, QString(c));
        QCoreApplication::sendEvent(m_window, &press);
        QCoreApplication::sendEvent(m_window, &release);
    }
    QTest::keyClick(m_window, Qt::Key_Return);
    QTRY_COMPARE(annotation(id)["contents"].toString().right(4), QStringLiteral("Side"));
    m_pane->setProperty("sidebarTab", QStringLiteral("pages"));
}

void AnnotatingTest::overviewRotatesAndDeletes()
{
    const int count = m_document->pageCount();
    const QSizeF size = m_document->pageSize(0);
    m_pane->setProperty("overviewVisible", true);
    QQuickItem *overview = findItem(m_window->contentItem(), QStringLiteral("overview"));
    QTRY_VERIFY(overview && overview->isVisible());
    overview->setProperty("selection", QVariantList{0});

    click(findItem(overview, QStringLiteral("rotateRight")));
    QCOMPARE(m_document->pageSize(0), size.transposed());
    QCOMPARE(m_document->undoName(), QStringLiteral("Rotate Page"));
    QVERIFY(m_document->undo());
    QCOMPARE(m_document->pageSize(0), size);

    overview->setProperty("selection", QVariantList{1, 2});
    click(findItem(overview, QStringLiteral("deletePages")));
    QCOMPARE(m_document->pageCount(), count - 2);
    QCOMPARE(m_document->undoName(), QStringLiteral("Delete Pages"));
    QTest::keyClick(m_window, Qt::Key_Z, Qt::ControlModifier);
    QTRY_COMPARE(m_document->pageCount(), count);

    QTest::keyClick(m_window, Qt::Key_Escape);
    QTRY_VERIFY(!overview->isVisible());
}

void AnnotatingTest::overviewMovesAndInsertsPages()
{
    const int count = m_document->pageCount();
    const auto title = [this](int page) { return m_document->engine()->textLines(page).first().text; };
    QVERIFY(title(0).startsWith(QStringLiteral("Page 1")));
    m_pane->setProperty("overviewVisible", true);
    QQuickItem *overview = findItem(m_window->contentItem(), QStringLiteral("overview"));
    QTRY_VERIFY(overview && overview->isVisible());
    QQuickItem *first = findItem(overview, QStringLiteral("overviewPage0"));
    QQuickItem *third = findItem(overview, QStringLiteral("overviewPage2"));
    QTRY_VERIFY(first && third && third->isVisible());

    // Clicks select; Ctrl/⌘ adds; Shift extends.
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, {}, third->mapToScene(QPointF(third->width() / 2, third->height() / 3)).toPoint());
    QTRY_COMPARE(overview->property("selection").toList(), QVariantList{2});
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, Qt::ControlModifier, first->mapToScene(QPointF(first->width() / 2, first->height() / 3)).toPoint());
    QTRY_COMPARE(overview->property("selection").toList(), (QVariantList{0, 2}));
    QQuickItem *fifth = findItem(overview, QStringLiteral("overviewPage4"));
    waitBetweenClicks();
    QTest::mouseClick(m_window, Qt::LeftButton, Qt::ShiftModifier, fifth->mapToScene(QPointF(fifth->width() / 2, fifth->height() / 3)).toPoint());
    QTRY_COMPARE(overview->property("selection").toList(), (QVariantList{0, 1, 2, 3, 4}));

    // The first page dragged onto the right half of the third: after it.
    overview->setProperty("selection", QVariantList{});
    waitBetweenClicks();
    const QPoint from = first->mapToScene(QPointF(first->width() / 2, first->height() / 3)).toPoint();
    const QPoint to = third->mapToScene(QPointF(third->width() * 0.75, third->height() / 3)).toPoint();
    QTest::mousePress(m_window, Qt::LeftButton, {}, from);
    for (int step = 1; step <= 10; ++step)
        QTest::mouseMove(m_window, from + (to - from) * step / 10);
    QTRY_COMPARE(overview->property("dropIndex").toInt(), 3);
    // NOTEIT_TEST_SNAPSHOT_PAGES=out.png saves what the drag looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT_PAGES"); !path.isEmpty()) {
        QTest::qWait(400);
        m_window->grabWindow().save(path);
    }
    QTest::mouseRelease(m_window, Qt::LeftButton, {}, to);
    QTRY_COMPARE(m_document->undoName(), QStringLiteral("Move Page"));
    QVERIFY(title(0).startsWith(QStringLiteral("Page 2")));
    QVERIFY(title(2).startsWith(QStringLiteral("Page 1")));
    QCOMPARE(overview->property("selection").toList(), QVariantList{2});
    QCOMPARE(overview->property("dropIndex").toInt(), -1);
    QVERIFY(m_document->undo());
    QVERIFY(title(0).startsWith(QStringLiteral("Page 1")));

    // A blank page after the selection, from the header's Insert menu.
    overview->setProperty("selection", QVariantList{1});
    click(findItem(overview, QStringLiteral("insertPages")));
    QQuickItem *blank = overview->findChild<QQuickItem *>(QStringLiteral("insertBlankPage"));
    QVERIFY(blank);
    QTRY_VERIFY(blank->isVisible());
    click(blank);
    QTRY_COMPARE(m_document->pageCount(), count + 1);
    QCOMPARE(m_document->undoName(), QStringLiteral("Insert Blank Page"));
    QVERIFY(m_document->engine()->textLines(2).isEmpty());
    QCOMPARE(overview->property("selection").toList(), QVariantList{2});
    QVERIFY(m_document->undo());
    QCOMPARE(m_document->pageCount(), count);

    // Copy two pages and paste them after the last: ⌘/Ctrl+C, ⌘/Ctrl+V.
    overview->setProperty("selection", QVariantList{0, 1});
    QTest::keyClick(m_window, Qt::Key_C, Qt::ControlModifier);
    QTest::keyClick(m_window, Qt::Key_V, Qt::ControlModifier);
    QTRY_COMPARE(m_document->pageCount(), count + 2);
    QCOMPARE(m_document->undoName(), QStringLiteral("Paste Pages"));
    QVERIFY(title(2).startsWith(QStringLiteral("Page 1")));
    QCOMPARE(overview->property("selection").toList(), (QVariantList{2, 3}));
    QVERIFY(m_document->undo());
    // Select All picks every page.
    QTest::keyClick(m_window, Qt::Key_A, Qt::ControlModifier);
    QTRY_COMPARE(overview->property("selection").toList().size(), count);

    // Some pages of a file: the dialog asks which.
    const QUrl source = QUrl::fromLocalFile(QStringLiteral(NOTEIT_TEST_DATA "/text.pdf"));
    QMetaObject::invokeMethod(overview, "chooseRange", Q_ARG(QVariant, QVariant(source)), Q_ARG(QVariant, 0));
    QObject *dialog = overview->findChild<QObject *>(QStringLiteral("pageRangeDialog"));
    QVERIFY(dialog);
    QTRY_VERIFY(dialog->property("opened").toBool());
    QQuickItem *field = findItem(dialog->property("contentItem").value<QQuickItem *>(), QStringLiteral("pageRange"));
    QVERIFY(field);
    QTRY_VERIFY(field->hasActiveFocus());
    for (const char c : {'2', '-', '3', ',', ' ', '9'})
        QTest::keyClick(m_window, c);
    QCOMPARE(dialog->property("pages").toList(), (QVariantList{1, 2, 8}));
    QTest::keyClick(m_window, Qt::Key_Return);
    QTRY_COMPARE(m_document->pageCount(), count + 3);
    QCOMPARE(m_document->undoName(), QStringLiteral("Insert Pages"));
    QVERIFY(title(0).startsWith(QStringLiteral("Page 2")));
    QVERIFY(title(2).startsWith(QStringLiteral("Page 9")));
    QVERIFY(m_document->undo());

    // A new document of two pages: an untitled tab, in its own Page Overview.
    auto *workspace = m_window->findChild<Workspace *>();
    QVERIFY(workspace);
    const int tabs = workspace->rowCount();
    overview->setProperty("selection", QVariantList{2, 4});
    click(findItem(overview, QStringLiteral("newDocument")));
    QTRY_COMPARE(workspace->rowCount(), tabs + 1);
    PdfDocument *pages = workspace->currentDocument();
    QVERIFY(pages->isUntitled());
    QCOMPARE(pages->pageCount(), 2);
    QTRY_VERIFY(m_window->property("currentPane").value<QObject *>()->property("overviewVisible").toBool());
    if (Platform::nativeAlerts()) {
        // The system's alert would block the test: closed without asking.
        workspace->close(workspace->indexOfDocument(pages));
    } else {
        // Closing asks Save… / Don't Save / Cancel: Cancel keeps it, Don't Save closes it.
        QObject *alert = m_window->findChild<QObject *>(QStringLiteral("alertDialog"));
        QVERIFY(alert);
        QMetaObject::invokeMethod(m_window, "closeTab", Q_ARG(QVariant, workspace->indexOfDocument(pages)));
        QTRY_VERIFY(alert->property("opened").toBool());
        QCOMPARE(alert->property("buttons").toStringList().first(), QStringLiteral("Save…"));
        auto *content = alert->property("contentItem").value<QQuickItem *>();
        click(findItem(content, QStringLiteral("alertButton2")));
        QTRY_VERIFY(!alert->property("visible").toBool());
        QCOMPARE(workspace->rowCount(), tabs + 1);
        QMetaObject::invokeMethod(m_window, "closeTab", Q_ARG(QVariant, workspace->indexOfDocument(pages)));
        QTRY_VERIFY(alert->property("opened").toBool());
        click(findItem(content, QStringLiteral("alertButton1")));
    }
    QTRY_COMPARE(workspace->rowCount(), tabs);
    workspace->setCurrentIndex(workspace->indexOfDocument(m_document));
    QTRY_VERIFY(overview->isVisible());

    QTest::keyClick(m_window, Qt::Key_Escape);
    QTRY_VERIFY(!overview->isVisible());
}

void AnnotatingTest::readsFileChangedOnDisk()
{
    QTRY_VERIFY_WITH_TIMEOUT(!m_document->isModified(), 5000);
    const int before = annotations(3).size();
    {
        QString error;
        auto other = MuDocument::open(m_path, &error);
        QVERIFY2(other, qPrintable(error));
        QVERIFY(other->addArea(3, QRectF(100, 400, 100, 50), Qt::red, 2) > 0);
        QVERIFY(other->save(m_path, &error));
    }
    QTRY_COMPARE_WITH_TIMEOUT(annotations(3).size(), before + 1, 5000);
    QVERIFY(!m_document->changedOnDisk());
}

void AnnotatingTest::asksWhenBothChanged()
{
    const int before = annotations(4).size();
    QVERIFY(m_document->addArea(4, QRectF(100, 400, 100, 50), Qt::blue, 2) > 0);
    {
        QString error;
        auto other = MuDocument::open(m_path, &error);
        QVERIFY2(other, qPrintable(error));
        QVERIFY(other->addArea(5, QRectF(100, 400, 100, 50), Qt::red, 2) > 0);
        QVERIFY(other->save(m_path, &error));
    }
    QQuickItem *banner = findItem(m_window->contentItem(), QStringLiteral("changedOnDisk"));
    QVERIFY(banner);
    QTRY_VERIFY_WITH_TIMEOUT(banner->isVisible(), 5000);

    // NOTEIT_TEST_SNAPSHOT2=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT2"); !path.isEmpty()) {
        QTest::qWait(500);
        m_window->grabWindow().save(path);
    }

    // Theirs: the change made here goes, theirs comes in.
    click(findItem(banner, QStringLiteral("useFileVersion")));
    QTRY_VERIFY(!banner->isVisible());
    QCOMPARE(annotations(4).size(), before);
    QCOMPARE(annotations(5).size(), 1);
    QVERIFY(!m_document->isModified());
}

void AnnotatingTest::preferencesChangeSaving()
{
    QVERIFY(QMetaObject::invokeMethod(m_window, "showPreferences"));
    auto *preferences = m_window->findChild<QQuickWindow *>(QStringLiteral("preferences"));
    QVERIFY(preferences);
    QTRY_VERIFY(preferences->isVisible());
    QQuickItem *reload = findItem(preferences->contentItem(), QStringLiteral("reloadAutomatically"));
    QVERIFY(reload);
    QVERIFY(reload->property("checked").toBool());
    QVERIFY(m_document->autoReload());

    // NOTEIT_TEST_SNAPSHOT3=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT3"); !path.isEmpty()) {
        QTest::qWait(300);
        preferences->grabWindow().save(path);
    }

    QTest::mouseClick(preferences, Qt::LeftButton, {},
                      reload->mapToScene(QPointF(reload->width() - 10, reload->height() / 2)).toPoint());
    QTRY_VERIFY(!m_document->autoReload());
    QVERIFY(m_document->autosave()); // the other setting is its own
    QTest::mouseClick(preferences, Qt::LeftButton, {},
                      reload->mapToScene(QPointF(reload->width() - 10, reload->height() / 2)).toPoint());
    QTRY_VERIFY(m_document->autoReload());
    preferences->close();
}

void AnnotatingTest::asksBeforeClosingUnsaved()
{
    QTRY_VERIFY_WITH_TIMEOUT(!m_document->isModified(), 5000);
    m_document->setAutosave(false);
    const int before = annotations(6).size();
    int before7 = annotations(7).size();
    QVERIFY(m_document->addArea(6, QRectF(100, 400, 100, 50), Qt::blue, 2) > 0);
    QObject *alert = m_window->findChild<QObject *>(QStringLiteral("alertDialog"));
    QVERIFY(alert);

    QVERIFY(QMetaObject::invokeMethod(m_window, "closeTab", Q_ARG(QVariant, 0)));
    QTRY_VERIFY(alert->property("opened").toBool());
    auto *content = alert->property("contentItem").value<QQuickItem *>();

    // NOTEIT_TEST_SNAPSHOT4=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT4"); !path.isEmpty()) {
        QTest::qWait(400);
        m_window->grabWindow().save(path);
    }

    // Cancel: the tab stays, with its changes.
    click(findItem(content, QStringLiteral("alertButton2")));
    QTRY_VERIFY(!alert->property("visible").toBool());
    QVERIFY(m_document->isModified());
    QCOMPARE(m_window->property("currentPane").value<QQuickItem *>() != nullptr, true);
    QCOMPARE(alert->property("buttons").toList().size(), 3);

    // Another app changes the file too: a copy is offered, to keep both versions.
    QTest::qWait(1100); // a newer modification time
    {
        QString error;
        auto other = MuDocument::open(m_path, &error);
        QVERIFY2(other, qPrintable(error));
        QVERIFY(other->addArea(7, QRectF(100, 400, 100, 50), Qt::red, 2) > 0);
        QVERIFY(other->save(m_path, &error));
        ++before7;
    }
    QTRY_VERIFY_WITH_TIMEOUT(m_document->changedOnDisk(), 5000);
    QVERIFY(QMetaObject::invokeMethod(m_window, "closeTab", Q_ARG(QVariant, 0)));
    QTRY_VERIFY(alert->property("opened").toBool());
    const QVariantList buttons = alert->property("buttons").toList();
    QCOMPARE(buttons.size(), 4);
    QCOMPARE(buttons.at(1).toString(), QStringLiteral("Save a Copy…"));

    // NOTEIT_TEST_SNAPSHOT5=out.png saves what this looks like.
    if (const QString path = qEnvironmentVariable("NOTEIT_TEST_SNAPSHOT5"); !path.isEmpty()) {
        QTest::qWait(400);
        m_window->grabWindow().save(path);
    }

    // Don't Save: the tab closes and the file keeps what the other app saved.
    QPointer<PdfDocument> document = m_document;
    click(findItem(content, QStringLiteral("alertButton2")));
    QTRY_VERIFY(document.isNull());
    QString error;
    auto saved = MuDocument::open(m_path, &error);
    QCOMPARE(saved->annotations(6).size(), before);
    QCOMPARE(saved->annotations(7).size(), before7);
}

QTEST_MAIN(AnnotatingTest)
#include "tst_annotating.moc"
