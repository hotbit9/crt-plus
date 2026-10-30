#ifndef MACUTILS_H
#define MACUTILS_H

class QMenu;
class QAction;
class QObject;

void setRegularApp();
void holdLatencyCriticalActivity();
void setDockBadge(int count);
void markAsAlternate(QMenu *menu, QAction *altAction);
void registerServiceProvider(QObject *rootObject);
void registerSleepWakeHandler();
#ifdef HAVE_SPARKLE
void initSparkle();
void setSparkleRootObject(QObject *rootObject);
void sparkleCheckForUpdates();
void sparkleStartUpdater();
void insertCheckForUpdatesMenuItem();
#endif

#endif // MACUTILS_H
