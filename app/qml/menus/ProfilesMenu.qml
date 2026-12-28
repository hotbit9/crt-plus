// Copyright (c) 2026 Alex Fabri
// https://crtplus.fromhelloworld.com
// https://github.com/hotbit9

import QtQuick
import QtQuick.Controls

// A right-click menu's profiles: every one, in Window > Profiles' order, the
// profile of the pane right-clicked (`profile`) ticked and named in the
// title. A pick does what Window > Profiles does, to the focused pane: the
// press that opened the menu focused the pane right-clicked; or to `leaf`.
Menu {
    id: profilesMenu
    /// The ProfileSettings of the pane right-clicked.
    property QtObject profile: null
    /// The pane a pick goes to, null for the focused one.
    property Item leaf: null

    // A ListModel's get() tells no change of a name: read again as the menu
    // that holds this one opens (refresh).
    property int _revision: 0
    function refresh() { _revision++ }
    readonly property int _index: profile ? profile.currentProfileIndex : -1
    readonly property string currentName: {
        _revision
        var list = appSettings.profilesList
        return _index >= 0 && _index < list.count ? list.get(_index).text : ""
    }
    // Longer names are cut, the title staying the width of the menu's others.
    readonly property int _longestName: 30
    title: currentName === "" ? qsTr("Profiles")
        : qsTr("Profile: %1").arg(_shown(currentName.length > _longestName
                                         ? currentName.substring(0, _longestName - 1) + "\u2026" : currentName))
    /// Shown by the Mac (a submenu of a native menu), which takes "&" for
    /// the start of a key's name, and shows "&&" as one: a profile's name is
    /// plain text.
    property bool nativeNames: false
    function _shown(name) { return nativeNames ? name.replace(/&/g, "&&") : name }

    Instantiator {
        model: appSettings.profilesList
        delegate: MenuItem {
            id: profileItem
            required property int index
            required property string obj_string
            // Read once more as a row is removed, before the row goes.
            text: {
                profilesMenu._revision
                var row = appSettings.profilesList.get(index)
                return row ? profilesMenu._shown(row.text) : ""
            }
            checkable: true
            checked: index === profilesMenu._index
            enabled: obj_string !== ""
            // The style's check box draws its mark faint in dark mode, and a
            // box on every row: the profile in use alone has a mark, in the
            // text's color, as the Mac's menus have it.
            indicator: Text {
                x: profileItem.mirrored ? profileItem.width - width - profileItem.rightPadding : profileItem.leftPadding
                y: profileItem.topPadding + (profileItem.availableHeight - height) / 2
                width: Math.ceil(profileItem.font.pixelSize > 0 ? profileItem.font.pixelSize : 14)
                horizontalAlignment: Text.AlignHCenter
                text: profileItem.checked ? "\u2713" : ""
                font.pixelSize: profileItem.font.pixelSize > 0 ? profileItem.font.pixelSize : 14
                font.bold: true
                color: profileItem.down || profileItem.highlighted ? profileItem.palette.highlightedText
                                                                   : profileItem.palette.text
            }
            // The style's own label would read a name as markup. Laid out as
            // that label is: after the check mark, in the same colors.
            contentItem: Text {
                readonly property real indicatorPadding: profileItem.indicator
                                                         ? profileItem.indicator.width + profileItem.spacing : 0
                leftPadding: !profileItem.mirrored ? indicatorPadding : 0
                rightPadding: profileItem.mirrored ? indicatorPadding : 0
                text: profileItem.text
                font: profileItem.font
                textFormat: Text.PlainText
                elide: Text.ElideRight
                verticalAlignment: Text.AlignVCenter
                color: profileItem.down || profileItem.highlighted ? profileItem.palette.highlightedText
                                                                   : profileItem.palette.text
            }
            onTriggered: {
                if (profilesMenu.leaf) appRoot.giveProfile(profilesMenu.leaf, index, obj_string)
                else {
                    terminalWindow.profileSettings.currentProfileIndex = index
                    terminalTabs.loadProfileForCurrentTab(obj_string)
                }
                checked = Qt.binding(function() { return index === profilesMenu._index })
            }
        }
        onObjectAdded: function(index, object) { profilesMenu.insertItem(index, object) }
        onObjectRemoved: function(index, object) { profilesMenu.removeItem(object) }
    }
}
