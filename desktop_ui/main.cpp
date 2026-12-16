#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include "projects.h"

int main(int argc, char *argv[]) {
    QGuiApplication app(argc, argv);
    app.setApplicationName("CapCap");
    app.setOrganizationName("CapCap");

    qputenv("QT_QUICK_CONTROLS_STYLE", "Basic");
    Projects projects;
    projects.refreshVoices();
    QQmlApplicationEngine engine;
    engine.rootContext()->setContextProperty("projectStore", &projects);
    engine.loadFromModule("CapCap", "Main");
    if (engine.rootObjects().isEmpty()) return 1;
    return app.exec();
}

