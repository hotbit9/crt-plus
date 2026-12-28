// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

import QtQuick
import QtQuick.Controls

// The sets of rules an Orchestrator can have (Settings > AI), as a submenu of
// `host` after its Orchestrator item, the one of the focused pane ticked. A
// pick makes that pane its tab's Orchestrator with that set. Not there while
// the standard set is the only one, or the pane can be no Orchestrator.
Instantiator {
    id: rulesMenu
    required property Menu host

    model: orchestratorAction.enabled && appSettings.orchestratorRuleSets.length > 1 ? 1 : 0
    delegate: Menu {
        id: setsMenu
        objectName: "orchestratorRulesMenu"
        title: qsTr("Orchestrator Rules")
        Instantiator {
            model: appSettings.orchestratorRuleSets
            delegate: MenuItem {
                required property var modelData
                text: modelData.name
                checkable: true
                checked: terminalWindow.menuOrchestratorRules === modelData.id
                onTriggered: {
                    terminalWindow.orchestrateWith(modelData.id)
                    checked = Qt.binding(function() { return terminalWindow.menuOrchestratorRules === modelData.id })
                }
            }
            onObjectAdded: function(index, object) { setsMenu.insertItem(index, object) }
            onObjectRemoved: function(index, object) { setsMenu.removeItem(object) }
        }
    }
    onObjectAdded: function(index, object) {
        for (var i = 0; i < host.count; i++)
            if (host.itemAt(i).action === orchestratorAction) {
                host.insertMenu(i + 1, object)
                return
            }
    }
    onObjectRemoved: function(index, object) { host.removeMenu(object) }
}
