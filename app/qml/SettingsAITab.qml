/*******************************************************************************
* Copyright (c) 2026 "Alex Fabri"
* https://crtplus.fromhelloworld.com
* https://github.com/hotbit9
*
* This file is part of CRT Plus.
*
* CRT Plus is free software: you can redistribute it and/or modify
* it under the terms of the GNU General Public License as published by
* the Free Software Foundation, either version 3 of the License, or
* (at your option) any later version.
*
* This program is distributed in the hope that it will be useful,
* but WITHOUT ANY WARRANTY; without even the implied warranty of
* MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
* GNU General Public License for more details.
*
* You should have received a copy of the GNU General Public License
* along with this program.  If not, see <http://www.gnu.org/licenses/>.
*******************************************************************************/
import QtQuick 2.2
import QtQuick.Controls 2.1
import QtQuick.Layouts 1.1

import "Components"
import "AiCatalog.js" as AiCatalog
import "Orchestrator.js" as Orchestrator

// The tab is a stack of two pages: the root page holds every section, and a
// row of its Auto-Answers by AI section pushes a page with that one AI's
// trigger phrases and questions. The working copies below serve both pages.
// A row of its Orchestrator section pushes one with that set of rules.
StackView {
    id: aiTab

    initialItem: rootPage
    clip: true

    // Working copy of appSettings.autoAnswerPhrases. A ListModel rather than the
    // array itself: a `property var` array only signals on WHOLE-array
    // reassignment, which would rebuild every delegate and destroy the TextField
    // being typed in. It carries each row's setApart, which the tab does not
    // show, so that a commit hands the row back whole: the matcher needs it to
    // find the question.
    ListModel { id: phraseModel }

    function phraseRow(src) {
        return { "id": src.id,
                 "text": src.text !== undefined ? src.text : "",
                 "enabled": src.enabled === true,
                 "setApart": src.setApart === true }
    }

    function reloadPhrases() {
        phraseModel.clear()
        var list = appSettings.autoAnswerPhrases || []
        for (var i = 0; i < list.length; i++)
            phraseModel.append(phraseRow(list[i]))
    }

    // Whole-array reassignment is MANDATORY: both the autosave and the push to the
    // C++ matcher hang off autoAnswerPhrasesChanged, which in-place mutation of an
    // element never emits.
    function commitPhrases() {
        var out = []
        for (var i = 0; i < phraseModel.count; i++)
            out.push(phraseRow(phraseModel.get(i)))
        appSettings.autoAnswerPhrases = out
    }

    // Working copy of appSettings.aiAnswerRules, a ListModel for the same reasons.
    ListModel { id: ruleModel }

    function ruleRow(src) {
        return { "id": src.id,
                 "question": src.question !== undefined ? src.question : "",
                 "answer": src.answer !== undefined ? src.answer : "",
                 "enabled": src.enabled === true,
                 "setApart": src.setApart === true }
    }

    function reloadRules() {
        ruleModel.clear()
        var list = appSettings.aiAnswerRules || []
        for (var i = 0; i < list.length; i++)
            ruleModel.append(ruleRow(list[i]))
    }

    // Whole-array reassignment, as in commitPhrases(): saving and sending both
    // hang off aiAnswerRulesChanged.
    function commitRules() {
        var out = []
        for (var i = 0; i < ruleModel.count; i++)
            out.push(ruleRow(ruleModel.get(i)))
        appSettings.aiAnswerRules = out
    }

    Component.onCompleted: { reloadPhrases(); reloadRules() }
    // Every tab is built at app start and QML completion order does not guarantee
    // appSettings.loadSettings() ran first, so re-read whenever the tab is shown.
    // Also picks up a reset performed elsewhere.
    onVisibleChanged: if (visible) { reloadPhrases(); reloadRules() }

    // A paired device ticks and unticks items too, while this tab may be open
    // or merely hidden with its window, which does not re-read it. Carry each
    // item's tick into the working copy -- in place, since a reload would
    // destroy a field being typed in -- so that the tab shows it and its next
    // commit keeps it. Only while the working copy holds the same items in the
    // same order; otherwise it is re-read when shown, as above. The working
    // copies live here, not on a page, so a tick lands whichever page is shown.
    function syncTicks(model, list) {
        if (!list || model.count !== list.length) return
        for (var i = 0; i < model.count; i++)
            if (!list[i] || model.get(i).id !== list[i].id) return
        for (var j = 0; j < model.count; j++) {
            var on = list[j].enabled === true
            if (model.get(j).enabled !== on)
                model.setProperty(j, "enabled", on)
        }
    }
    Connections {
        target: appSettings
        function onAutoAnswerPhrasesChanged() { aiTab.syncTicks(phraseModel, appSettings.autoAnswerPhrases) }
        function onAiAnswerRulesChanged() { aiTab.syncTicks(ruleModel, appSettings.aiAnswerRules) }
    }

    // Which AI a row belongs to, by its id's prefix: "" for a row of no AI in
    // particular, which fits every tab and is shown on every AI's page.
    function prefixOf(id) {
        var ai = AiCatalog.aiOf(id)
        return ai ? ai.prefix : ""
    }

    // How many rows of `list` belong to the AI with `prefix`, and how many of
    // them are ticked. Read off the saved lists rather than the working copies:
    // the two agree except for a text edit not yet Returned, which changes no
    // count, and a saved list signals every change while a ListModel signals
    // no tick.
    function tally(list, prefix) {
        var count = 0, ticked = 0
        for (var i = 0; list && i < list.length; i++) {
            if (!list[i] || prefixOf(list[i].id) !== prefix) continue
            count++
            if (list[i].enabled === true) ticked++
        }
        return { "count": count, "ticked": ticked }
    }

    // The line under an AI's name: "1 phrase · 3 questions ticked".
    function tickedText(prefix) {
        var p = tally(appSettings.autoAnswerPhrases, prefix).ticked
        var q = tally(appSettings.aiAnswerRules, prefix).ticked
        return qsTr("%1 · %2 ticked")
            .arg(p === 1 ? qsTr("1 phrase") : qsTr("%1 phrases").arg(p))
            .arg(q === 1 ? qsTr("1 question") : qsTr("%1 questions").arg(q))
    }

    // Put one AI's rows of `model` back to the shipped ones: every row with its
    // prefix goes, the person's own included, and the shipped rows with that
    // prefix come back at the end. Other AIs' rows are not touched.
    function resetRows(model, prefix, defaults, rowOf) {
        for (var i = model.count - 1; i >= 0; i--)
            if (prefixOf(model.get(i).id) === prefix)
                model.remove(i)
        for (var d = 0; d < defaults.length; d++)
            if (prefixOf(defaults[d].id) === prefix)
                model.append(rowOf(defaults[d]))
    }

    function showAi(ai) {
        push(aiPage, { "prefix": ai.prefix, "aiName": ai.name })
    }

    // The set of an Orchestrator's rules with this id saved with other words, in
    // its place or after the others; or, `rules` being "", deleted: for the
    // standard one, back as it is built in.
    function saveOrchestratorSet(id, name, rules) {
        var set = { "id": id, "name": name, "rules": rules }
        var saved = appSettings.orchestratorRules
        var at = saved.findIndex(function(s) { return s.id === id })
        appSettings.orchestratorRules = Orchestrator.valid(
            at < 0 ? saved.concat([set]) : saved.map(function(s) { return s.id === id ? set : s }))
    }
    // A set of the person's own, which starts as a copy of the standard one.
    function newOrchestratorSet() {
        var names = appSettings.orchestratorRuleSets.map(function(s) { return s.name })
        var name = qsTr("New Rules")
        for (var n = 2; names.indexOf(name) >= 0; n++) name = qsTr("New Rules %1").arg(n)
        var id = "user." + Date.now()
        saveOrchestratorSet(id, name, appSettings.orchestratorRuleSets[0].rules)
        push(orchestratorPage, { "setId": id })
    }

    // ROOT PAGE /////////////////////////////////////////////////////////////////

    Flickable {
        id: rootPage

        contentHeight: column.implicitHeight
        contentWidth: width
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        ColumnLayout {
            id: column
            width: parent.width

            SectionHeader {
                text: qsTr("Notifications")
                showSeparator: false
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("AI coding assistants like Claude and Gemini set a special character in the terminal title when they need your attention. Unlike traditional CLI tools, most AI assistants don't send a BEL (bell) signal when they finish, so CRT Plus watches for these title characters instead to show a badge on the tab and dock icon when you're on a different tab or app. You can add or remove characters below. Clear the field to disable detection.")
            }

            // Product names "Claude" and "Gemini" are used here under nominative
            // use — factually describing what those tools do, not implying
            // endorsement or affiliation.  Google's Brand Resource Center
            // explicitly permits informational plain-text references.  Anthropic
            // has no published trademark guidelines but the same principle applies.
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("Known defaults:  ✳ Claude (idle)  ·  ◇ Gemini (ready)  ·  ✋ Gemini (action required)")
            }

            TextField {
                id: attentionField
                Layout.fillWidth: true
                text: appSettings.attentionChars
                placeholderText: appSettings.defaultAttentionChars
                onEditingFinished: appSettings.attentionChars = text
                function saveSetting() { appSettings.attentionChars = text }
                Component.onCompleted: settings_window.closing.connect(saveSetting)

                Connections {
                    target: appSettings
                    onAttentionCharsChanged: attentionField.text = appSettings.attentionChars
                }
            }

            Button {
                text: qsTr("Reset to Defaults")
                onClicked: appSettings.attentionChars = appSettings.defaultAttentionChars
            }

            SectionHeader {
                text: qsTr("Permission Prompts")
            }

            StyledCheckBox {
                text: qsTr("Auto-approve permission prompts")
                Layout.fillWidth: true
                // Two-way: Binding restores the stored value, onCheckedChanged writes
                // back. The all-tab re-push happens in main.qml on the setting's
                // change signal, so it fires no matter what flips the value.
                onCheckedChanged: appSettings.autoAnswerPermissions = checked
                Binding on checked { value: appSettings.autoAnswerPermissions }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("Advanced — use with caution. When ON, CRT Plus automatically answers “Yes / proceed once” to an AI coding assistant's permission prompts on your behalf, including prompts to run shell commands, edit or delete files, and make network requests. The assistant will act without waiting for you, even while this app is in the background or you are away. It only ever chooses the “proceed once” option — never “don't ask again.” Leave OFF unless you fully trust what the assistant is doing. You can override this per tab.")
            }

            StyledCheckBox {
                text: qsTr("Also approve Claude Code's MCP tool prompts")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.autoAnswerMcp = checked
                Binding on checked { value: appSettings.autoAnswerMcp }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When OFF, prompts for MCP tools are left for you, both here and when CRT Plus answers listed questions by itself; other prompts are still answered. A prompt is known as an MCP tool's by the “(MCP)” beside the tool's name. In a short window that line can scroll out of view, and the prompt is then answered like any other.")
            }

            StyledCheckBox {
                text: qsTr("Trust folders when Claude Code asks")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.autoAnswerClaudeTrust = checked
                Binding on checked { value: appSettings.autoAnswerClaudeTrust }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, CRT Plus answers Claude Code's “Quick safety check” with “Yes, I trust this folder” in every tab running Claude Code on this Mac — tabs you opened yourself included — whether or not permission prompts are auto-approved. Claude Code can then read, edit and run the files in that folder. CRT Plus moves the pointer to that answer, checks it moved, then presses Return; when it cannot, and you have pressed no key in that tab since, it moves the pointer back to “No, exit”. It answers each question once and waits while you type in that tab on this Mac. A question that also lists hooks, MCP servers, approved tools or other settings of the folder's own, or one worded differently, is left to you. Leave OFF unless you trust every folder you start Claude Code in.")
            }

            SectionHeader {
                text: qsTr("Tools Outside CRT Plus")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiAllowOutsideTools")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiAllowOutsideTools = checked
                Binding on checked { value: appSettings.aiAllowOutsideTools }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When OFF, only AI tools running in a CRT Plus tab can open, read, instruct or close tabs, or read and write notes. When ON, so can any program you run elsewhere -- an AI in another terminal, a script -- and it could read what every tab shows. Other people on this Mac are kept out either way.")
            }

            SectionHeader {
                text: qsTr("Questions in Other Tabs")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMayAnswerPrompts")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMayAnswerPrompts = checked
                Binding on checked { value: appSettings.aiMayAnswerPrompts }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("An AI tool in one tab can open other tabs running AI tools. When ON, it may also answer the questions those tabs ask — trusting a folder, running a command — by choosing an option exactly as you would. Which questions, and which answers, is set for each AI under Auto-Answers by AI, below. Leave OFF unless you want one AI to approve what another proposes; you can still answer every question yourself.")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiAnswerAutomatically")
                Layout.fillWidth: true
                Layout.topMargin: 8
                enabled: appSettings.aiSwitchMayMove("aiAnswerAutomatically")
                onCheckedChanged: appSettings.aiAnswerAutomatically = checked
                Binding on checked { value: appSettings.aiAnswerAutomatically }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, CRT Plus answers a ticked question the moment it appears, without waiting for an AI tool to notice it — but only in a tab an AI tool opened, never in one you opened yourself. If more than one ticked answer fits a question, it gives the one listed first, and it stays out while you are typing in that tab. Needs the switch above. Leave OFF unless you want tools started for you to run unattended.")
            }

            SectionHeader {
                text: qsTr("Auto-Answers by AI")
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("Each AI has its own wording. A phrase answers option 1 when the question contains it and the pointer is on option 1; for Claude Code, the question has to begin with the phrase and option 1 with “Yes”. A question row names the answer an AI tool may give. Choose an AI to see and change its phrases and questions.")
            }

            Repeater {
                model: AiCatalog.AIS

                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 44
                    radius: 6
                    color: rowArea.containsMouse
                           ? Qt.rgba(palette.text.r, palette.text.g, palette.text.b, 0.06)
                           : "transparent"

                    RowLayout {
                        anchors.fill: parent
                        anchors.leftMargin: 8
                        anchors.rightMargin: 8
                        spacing: 8

                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 1

                            Label { text: modelData.name }
                            Label {
                                text: aiTab.tickedText(modelData.prefix)
                                font.pixelSize: 11
                                opacity: 0.6
                            }
                        }

                        Label {
                            text: "›"
                            font.pixelSize: 20
                            opacity: 0.5
                        }
                    }

                    MouseArea {
                        id: rowArea
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: aiTab.showAi(modelData)
                    }
                }
            }

            SectionHeader {
                text: qsTr("Instructions to Other Tabs")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMaySendToTabs")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMaySendToTabs = checked
                Binding on checked { value: appSettings.aiMaySendToTabs }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, an AI tool in one tab can give the AI tool in another tab a further instruction, by typing one line there and pressing Enter exactly as you would — you see the line in that tab. CRT Plus types it only where an AI tool is running, never while a question is on the screen, never while you are typing there, and never at a shell prompt, except in a tab an AI tool opened (until you take it back) or a tab you hand over when an AI tool asks for it. It also covers asking you to hand over a tab or pane, typing and running scripts in web pages, typing in simulated devices, and the further work an Orchestrator gives to its panes. Leave OFF unless you want one AI to direct others; with it off, tools can still leave each other messages, which carry no authority.")
            }

            SectionHeader {
                text: qsTr("Closing Tabs")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMayCloseTabs")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMayCloseTabs = checked
                Binding on checked { value: appSettings.aiMayCloseTabs }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("A tab is yours. When ON, an AI tool can close the tabs it opened, and the tabs those opened in turn; from the tab the window was opened from, any tab in that window while it remains there. Which tabs are its own is worked out from the running programs, not from what the tool says. It can never close the tab it is running in, nor the last tab of the last window. What a closed tab had opened keeps running. With it OFF, only an Orchestrator you set can still close panes, and only those it opened itself.")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMayCloseAnyTab")
                Layout.fillWidth: true
                enabled: appSettings.aiSwitchMayMove("aiMayCloseAnyTab")
                opacity: enabled ? 1.0 : 0.5
                onCheckedChanged: appSettings.aiMayCloseAnyTab = checked
                Binding on checked { value: appSettings.aiMayCloseAnyTab }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("With this ON an AI tool can close any tab, including ones you opened yourself, without asking. The last tab of the last window still stays.")
            }

            SectionHeader {
                text: qsTr("Tab and Pane Names")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMayRenameAny")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMayRenameAny = checked
                Binding on checked { value: appSettings.aiMayRenameAny }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("An AI tool can always rename its own tab or pane, the tabs and panes it opened, and the ones you handed over to it. When ON, it can rename any tab or pane, including the ones you named yourself.")
            }

            SectionHeader {
                text: qsTr("Simulated Devices")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMaySetAudioInput")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMaySetAudioInput = checked
                Binding on checked { value: appSettings.aiMaySetAudioInput }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("An AI tool can always see which of the Mac's audio inputs a simulated device it opened hears. When ON, it can also choose one, including a loopback device carrying the Mac's own sound. The Mac's default input never changes.")
            }

            SectionHeader {
                text: qsTr("Profiles")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiMayChangeProfiles")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiMayChangeProfiles = checked
                Binding on checked { value: appSettings.aiMayChangeProfiles }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, an AI tool can apply a profile to its own tab, to a tab or pane it opened or you handed over to it, and change how those look (colors, effects, fonts, frames), and create, update, rename and delete custom profiles and pick the default one. It can never change the commands a profile runs, nor a built-in profile, nor delete a profile that is in use. With it off, tools can still list and read profiles.")
            }

            SectionHeader {
                text: qsTr("Messages Between Tabs")
            }

            StyledCheckBox {
                text: appSettings.aiSwitchLabel("aiNudges")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiNudges = checked
                Binding on checked { value: appSettings.aiNudges }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("AI tools in different tabs can leave each other messages. When ON, CRT Plus tells the tool a message is waiting by typing one line into its tab — always the same line, never the message itself. It waits while you are typing there or a question is on the screen, and only types into a tab where an AI tool is running. When OFF, a message waits until the tool looks for it.")
            }

            StyledCheckBox {
                text: qsTr("Tell the AI when a tab it opened goes quiet")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiQuietNotice = checked
                Binding on checked { value: appSettings.aiQuietNotice }
            }

            RowLayout {
                Layout.fillWidth: true
                enabled: appSettings.aiQuietNotice
                opacity: enabled ? 1.0 : 0.5
                Label {
                    text: qsTr("Wait")
                }
                StyledSlider {
                    Layout.fillWidth: true
                    id: quietWaitChanger
                    onValueChanged: appSettings.aiQuietNoticeSeconds = Math.round(value)
                    Binding on value { value: appSettings.aiQuietNoticeSeconds }
                    stepSize: 15
                    snapMode: Slider.SnapAlways
                    from: 15
                    to: 600
                }
                SizedLabel {
                    text: qsTr("%1 s").arg(Math.round(quietWaitChanger.value))
                }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, an AI tool that gave a task to a tab or pane it opened, or one you handed over to it, gets a message from CRT Plus once that tab has printed nothing for this long and the tool has not looked at it since. One message each time it goes quiet, none while its screen still shows what it showed at the last message, and none while the tab is asking for your attention.")
            }

            SectionHeader {
                text: qsTr("Orchestrator")
            }

            RowLayout {
                Layout.fillWidth: true
                Label {
                    text: qsTr("Panes an Orchestrator may keep open")
                }
                StyledSlider {
                    Layout.fillWidth: true
                    id: orchestratorLimitChanger
                    objectName: "orchestratorLimit"
                    onValueChanged: appSettings.orchestratorPaneLimit = Math.round(value)
                    Binding on value { value: appSettings.orchestratorPaneLimit }
                    stepSize: 1
                    snapMode: Slider.SnapAlways
                    from: 0
                    to: appSettings.orchestratorPaneLimitMax
                }
                SizedLabel {
                    text: orchestratorLimitChanger.value > 0 ? Math.round(orchestratorLimitChanger.value) : qsTr("Unlimited")
                }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("One pane of a tab can be its Orchestrator: choose Orchestrator in the pane's menu while an AI tool runs there. The tool is then told to give every task to other panes, opening one only when none that is free fits, and to do none itself. It may keep this many of the panes it opened open at once, and is told so. Panes you opened or handed over to it do not count. Being the Orchestrator gives it no right over your panes.")
            }

            Repeater {
                model: appSettings.orchestratorRuleSets
                RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.leftMargin: 4
                    Layout.rightMargin: 4
                    spacing: 8
                    Label {
                        Layout.fillWidth: true
                        elide: Text.ElideRight
                        text: modelData.id !== "" || modelData.rules === Orchestrator.RULES
                              ? modelData.name : qsTr("%1 (edited)").arg(modelData.name)
                    }
                    Button {
                        objectName: "editOrchestratorRules"
                        text: qsTr("Edit Rules…")
                        Accessible.name: qsTr("Edit the rules \"%1\"").arg(modelData.name)
                        onClicked: aiTab.push(orchestratorPage, { "setId": modelData.id })
                    }
                }
            }
            Button {
                objectName: "newOrchestratorRules"
                text: qsTr("New Rules…")
                onClicked: aiTab.newOrchestratorSet()
            }
            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("The rules an Orchestrator is given. Write a set of its own for each kind of work, such as tickets or a release; it starts as a copy of Standard. With more than one, the pane's menu has Orchestrator Rules to pick from; Orchestrator alone gives Standard. An Orchestrator at work is told when its rules change.")
            }

            // The same words as the note editor's help button.
            SectionHeader {
                text: qsTr("Notes for AI Tools")
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                text: qsTr("Claude Code, Codex, Copilot CLI, Gemini CLI and Antigravity CLI running in a CRT Plus tab can read and write the note of that tab and of its window, and open another tab to run a task in. To set them up, click Set Up AI Tools, which runs the command below in a new tab, or run it once yourself in any CRT Plus tab. Then start or restart the AI tool.")
            }

            RowLayout {
                Layout.fillWidth: true
                spacing: 8

                TextField {
                    id: installCommand
                    Layout.fillWidth: true
                    readOnly: true
                    selectByMouse: true
                    font.family: "Menlo"
                    // As Set Up AI Tools runs it, which the switch below changes.
                    text: appRoot.aiToolsSetupCommand()
                }
                Button {
                    text: qsTr("Copy Command")
                    // The field's own copy(): this window has no terminal to copy through.
                    onClicked: {
                        installCommand.selectAll()
                        installCommand.copy()
                        installCommand.deselect()
                    }
                }
                Button {
                    text: qsTr("Set Up AI Tools")
                    // In the terminal window last used, brought in front of
                    // this one (main.qml openAIToolsSetup).
                    onClicked: appRoot.openAIToolsSetup()
                }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("In the shell, crtplus get, set and append work on the same notes.")
            }

            StyledCheckBox {
                text: qsTr("Let Claude Code use the harmless CRT Plus tools without asking")
                Layout.fillWidth: true
                Layout.topMargin: 8
                onCheckedChanged: appSettings.aiClaudeToolsAllowed = checked
                // A click, and only a click, changes Claude Code's settings: not
                // the Binding putting the stored value back.
                onToggled: appRoot.applyClaudeSetting("aiClaudeToolsAllowed")
                Binding on checked { value: appSettings.aiClaudeToolsAllowed }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, Claude Code does not ask you before it uses the tools that list your tabs and panes and read what is in any of them, read and write notes, pass messages between tabs, name, show and arrange tabs and panes, ask you to hand one over, look at the browser, simulator and editor panes it opened or was handed over, and the like. It asks before it uses the others, such as those that open or close a tab, type in one, save a file or click in a web page, unless its own settings allow them or CRT Plus answers its prompts for you (Permission Prompts, above). What the tools may do still goes by the switches above. Setting the AI tools up adds a rule for each harmless tool to Claude Code's user settings. Changing this opens a tab that adds or removes those rules, and changes nothing else.")
            }

            SectionHeader {
                text: qsTr("Plan Usage")
            }

            StyledCheckBox {
                objectName: "aiClaudeUsageShown"
                text: qsTr("Show how much of Claude Code's plan is used")
                Layout.fillWidth: true
                onCheckedChanged: appSettings.aiClaudeUsageShown = checked
                // As the switch above.
                onToggled: appRoot.applyClaudeSetting("aiClaudeUsageShown")
                Binding on checked { value: appSettings.aiClaudeUsageShown }
            }

            Label {
                Layout.fillWidth: true
                wrapMode: Text.WordWrap
                opacity: 0.6
                text: qsTr("When ON, the Dashboard shows how much of your session and week Claude Code has used, as it already does for Codex. Claude Code tells these numbers only to its status line, so changing this opens a tab that adds one to Claude Code's user settings, or takes it out. It shows nothing of its own, and a status line you already have works as before. The numbers stay on this Mac.")
            }

            Item { height: 20 }
        }
    }

    // AN ORCHESTRATOR'S RULES //////////////////////////////////////////////////
    // One set of them, as text. Saved as the page goes or the window closes,
    // as ONE AI'S PAGE below, or with its Save button.

    Component {
        id: orchestratorPage

        Item {
            id: rulesPage

            property string setId
            readonly property bool standard: setId === ""
            readonly property var set: Orchestrator.setOf(appSettings.orchestratorRuleSets, setId)
            // Left empty, a name or the rules stay as they were.
            readonly property string newName: Orchestrator.cleanName(nameField.text) || set.name
            readonly property string newRules: Orchestrator.cleanRules(rulesText.text) || set.rules
            readonly property bool edited: newName !== set.name || newRules !== set.rules
            property bool asksDelete: false

            function save() { if (edited) aiTab.saveOrchestratorSet(setId, newName, newRules) }
            function goBack() {
                save()
                aiTab.pop()
            }

            StackView.onActivating: forceActiveFocus()
            Keys.onEscapePressed: goBack()
            Component.onCompleted: {
                nameField.text = set.name
                rulesText.text = set.rules
                settings_window.closing.connect(save)
            }
            Component.onDestruction: settings_window.closing.disconnect(save)

            ColumnLayout {
                anchors.fill: parent
                spacing: 8

                RowLayout {
                    spacing: 12
                    Button {
                        text: "‹ " + qsTr("AI")
                        onClicked: rulesPage.goBack()
                    }
                    Label {
                        text: qsTr("Orchestrator Rules")
                        font.bold: true
                        font.pixelSize: 15
                    }
                    TextField {
                        id: nameField
                        objectName: "orchestratorRulesName"
                        Layout.fillWidth: true
                        readOnly: rulesPage.standard
                        enabled: !rulesPage.standard
                        maximumLength: Orchestrator.NAME_MAX
                        placeholderText: qsTr("Name")
                        Accessible.name: qsTr("Name of these rules")
                    }
                }
                ScrollView {
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    TextArea {
                        id: rulesText
                        objectName: "orchestratorRulesText"
                        textFormat: TextEdit.PlainText
                        wrapMode: TextEdit.Wrap
                        selectByMouse: true
                        Accessible.name: qsTr("Rules")
                    }
                }
                Label {
                    Layout.fillWidth: true
                    wrapMode: Text.WordWrap
                    opacity: 0.6
                    text: rulesPage.standard
                        ? qsTr("What every Orchestrator is given unless you pick other rules. Once edited, an update of CRT Plus no longer changes them, until you restore the default ones.")
                        : qsTr("Saved when you leave this page. Whatever you write here, the Orchestrator is also told to delegate and do no task itself, and the limit on its panes still holds.")
                }
                RowLayout {
                    spacing: 8
                    Button {
                        objectName: "saveOrchestratorRules"
                        text: qsTr("Save")
                        enabled: rulesPage.edited
                        onClicked: rulesPage.save()
                    }
                    Button {
                        objectName: "restoreOrchestratorRules"
                        visible: rulesPage.standard
                        enabled: rulesText.text !== Orchestrator.RULES
                        text: qsTr("Restore Default Rules")
                        onClicked: rulesText.text = Orchestrator.RULES
                    }
                    Button {
                        objectName: "deleteOrchestratorRules"
                        visible: !rulesPage.standard && !rulesPage.asksDelete
                        text: qsTr("Delete…")
                        onClicked: rulesPage.asksDelete = true
                    }
                    Label {
                        visible: rulesPage.asksDelete
                        text: qsTr("Delete these rules? This cannot be undone.")
                    }
                    Button {
                        objectName: "deleteOrchestratorRulesNow"
                        visible: rulesPage.asksDelete
                        text: qsTr("Delete")
                        onClicked: {
                            // Popped first: with its set gone the page would
                            // show, and save, the standard one's.
                            var tab = aiTab, id = rulesPage.setId
                            settings_window.closing.disconnect(rulesPage.save)
                            tab.pop()
                            tab.saveOrchestratorSet(id, "", "")
                        }
                    }
                    Button {
                        visible: rulesPage.asksDelete
                        text: qsTr("Cancel")
                        onClicked: rulesPage.asksDelete = false
                    }
                    Item { Layout.fillWidth: true }
                }
            }
        }
    }

    // ONE AI'S PAGE /////////////////////////////////////////////////////////////
    // Pushed by showAi(). Its delegates work on the shared working copies by
    // model index, so every row of both lists is built and only this AI's rows,
    // and the rows of no AI, are visible; a hidden row takes no room in the
    // layout.

    Component {
        id: aiPage

        Item {
            id: page

            property string prefix
            property string aiName

            // Emitted just before the page goes, so that an edit not yet
            // Returned is committed as the window's closing commits it.
            signal leaving()

            function goBack() {
                leaving()
                aiTab.pop()
            }

            StackView.onActivating: forceActiveFocus()
            Keys.onEscapePressed: goBack()

            RowLayout {
                id: pageHeader
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: parent.top
                spacing: 12

                Button {
                    text: "‹ " + qsTr("AI")
                    onClicked: page.goBack()
                }
                Label {
                    text: page.aiName
                    font.bold: true
                    font.pixelSize: 15
                }
                Item { Layout.fillWidth: true }
            }

            Flickable {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.top: pageHeader.bottom
                anchors.bottom: parent.bottom
                anchors.topMargin: 8
                contentHeight: pageColumn.implicitHeight
                contentWidth: width
                clip: true
                boundsBehavior: Flickable.StopAtBounds

                ColumnLayout {
                    id: pageColumn
                    width: parent.width

                    SectionHeader {
                        text: qsTr("Trigger Phrases")
                        showSeparator: false
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        opacity: 0.6
                        text: qsTr("Auto-approve only ever fires on a prompt whose question contains one of these phrases (for Claude Code, begins with one). The checkbox is the DEFAULT for new sessions: a tab opened later starts with the ticked phrases armed. Tabs already open follow a change at once, except those whose phrases were chosen for that tab alone. Adding or removing a phrase affects every session.")
                    }

                    Repeater {
                        model: phraseModel

                        RowLayout {
                            visible: aiTab.prefixOf(model.id) === page.prefix
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            spacing: 8

                            StyledCheckBox {
                                // The guard swallows the construction-time echo, so merely
                                // opening the page never rewrites the settings blob.
                                onCheckedChanged: {
                                    var row = phraseModel.get(index)
                                    if (!row || row.enabled === checked) return
                                    phraseModel.setProperty(index, "enabled", checked)
                                    aiTab.commitPhrases()
                                }
                                Binding on checked { value: model.enabled }
                            }

                            TextField {
                                Layout.fillWidth: true
                                text: model.text
                                placeholderText: qsTr("Question the assistant asks…")
                                function saveSetting() {
                                    var row = phraseModel.get(index)
                                    if (!row || row.text === text) return
                                    phraseModel.setProperty(index, "text", text)
                                    aiTab.commitPhrases()
                                }
                                onEditingFinished: saveSetting()
                                // Commit an un-Returned edit if the window closes or the
                                // page goes. These delegates are destroyed on remove/reset,
                                // so the connections must be dropped with them.
                                Component.onCompleted: {
                                    settings_window.closing.connect(saveSetting)
                                    page.leaving.connect(saveSetting)
                                }
                                Component.onDestruction: {
                                    settings_window.closing.disconnect(saveSetting)
                                    page.leaving.disconnect(saveSetting)
                                }
                            }

                            Button {
                                text: qsTr("Remove")
                                onClicked: {
                                    // Removing the row destroys this delegate, and no name can
                                    // be looked up from here after that: take the tab first.
                                    var tab = aiTab
                                    phraseModel.remove(index)
                                    tab.commitPhrases()
                                }
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        opacity: 0.5
                        visible: aiTab.tally(appSettings.autoAnswerPhrases, page.prefix).count === 0
                        text: qsTr("No trigger phrases — auto-approve will never fire.")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Button {
                            text: qsTr("Add Phrase")
                            onClicked: {
                                phraseModel.append({ "id": AiCatalog.newRowId(page.prefix),
                                                     "text": "",
                                                     "enabled": true,
                                                     "setApart": false })
                                aiTab.commitPhrases()
                            }
                        }
                        Button {
                            // Deliberately NOT "Reset to Defaults": that exact label already
                            // appears in this tab for the attention characters.
                            text: qsTr("Reset Phrases to Defaults")
                            onClicked: {
                                aiTab.resetRows(phraseModel, page.prefix,
                                                sessionManager.autoAnswerDefaultPhrases(), aiTab.phraseRow)
                                aiTab.commitPhrases()
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    // Phrases of no AI in particular: shown on every AI's page, to
                    // tick or remove.
                    Label {
                        Layout.topMargin: 8
                        visible: aiTab.tally(appSettings.autoAnswerPhrases, "").count > 0
                        text: qsTr("Any AI")
                        font.bold: true
                        font.pixelSize: 12
                        opacity: 0.6
                    }

                    Repeater {
                        model: phraseModel

                        RowLayout {
                            visible: aiTab.prefixOf(model.id) === ""
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            spacing: 8

                            StyledCheckBox {
                                onCheckedChanged: {
                                    var row = phraseModel.get(index)
                                    if (!row || row.enabled === checked) return
                                    phraseModel.setProperty(index, "enabled", checked)
                                    aiTab.commitPhrases()
                                }
                                Binding on checked { value: model.enabled }
                            }

                            Label {
                                Layout.fillWidth: true
                                elide: Text.ElideRight
                                text: model.text
                            }

                            Button {
                                text: qsTr("Remove")
                                onClicked: {
                                    var tab = aiTab   // as for a phrase's Remove above
                                    phraseModel.remove(index)
                                    tab.commitPhrases()
                                }
                            }
                        }
                    }

                    SectionHeader {
                        text: qsTr("Questions an AI Tool May Answer")
                    }

                    Label {
                        Layout.fillWidth: true
                        wrapMode: Text.WordWrap
                        opacity: 0.6
                        text: qsTr("With Questions in Other Tabs ON, an AI tool may answer only the questions ticked here, and only with the answer beside them; anything else is left for you. The first field is a phrase the question contains, the second is the option as it starts. Answers that are remembered — “don't ask again”, “always allow” — are listed unticked: tick one to allow it.")
                    }

                    Repeater {
                        model: ruleModel

                        RowLayout {
                            visible: aiTab.prefixOf(model.id) === page.prefix
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            spacing: 8

                            StyledCheckBox {
                                // The guard swallows the construction-time echo, as above.
                                onCheckedChanged: {
                                    var row = ruleModel.get(index)
                                    if (!row || row.enabled === checked) return
                                    ruleModel.setProperty(index, "enabled", checked)
                                    aiTab.commitRules()
                                }
                                Binding on checked { value: model.enabled }
                            }

                            TextField {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 3
                                text: model.question
                                placeholderText: qsTr("Question the tool asks…")
                                function saveSetting() {
                                    var row = ruleModel.get(index)
                                    if (!row || row.question === text) return
                                    ruleModel.setProperty(index, "question", text)
                                    aiTab.commitRules()
                                }
                                onEditingFinished: saveSetting()
                                Component.onCompleted: {
                                    settings_window.closing.connect(saveSetting)
                                    page.leaving.connect(saveSetting)
                                }
                                Component.onDestruction: {
                                    settings_window.closing.disconnect(saveSetting)
                                    page.leaving.disconnect(saveSetting)
                                }
                            }

                            TextField {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 2
                                text: model.answer
                                placeholderText: qsTr("Answer to give…")
                                function saveSetting() {
                                    var row = ruleModel.get(index)
                                    if (!row || row.answer === text) return
                                    ruleModel.setProperty(index, "answer", text)
                                    aiTab.commitRules()
                                }
                                onEditingFinished: saveSetting()
                                Component.onCompleted: {
                                    settings_window.closing.connect(saveSetting)
                                    page.leaving.connect(saveSetting)
                                }
                                Component.onDestruction: {
                                    settings_window.closing.disconnect(saveSetting)
                                    page.leaving.disconnect(saveSetting)
                                }
                            }

                            Button {
                                text: qsTr("Remove")
                                onClicked: {
                                    var tab = aiTab   // as for a phrase's Remove above
                                    ruleModel.remove(index)
                                    tab.commitRules()
                                }
                            }
                        }
                    }

                    Label {
                        Layout.fillWidth: true
                        Layout.topMargin: 4
                        opacity: 0.5
                        visible: aiTab.tally(appSettings.aiAnswerRules, page.prefix).count === 0
                        text: qsTr("No questions listed — an AI tool can answer none.")
                    }

                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 8

                        Button {
                            text: qsTr("Add Question")
                            onClicked: {
                                // A row the person writes is a plain one.
                                ruleModel.append({ "id": AiCatalog.newRowId(page.prefix),
                                                   "question": "",
                                                   "answer": "",
                                                   "enabled": true,
                                                   "setApart": false })
                                aiTab.commitRules()
                            }
                        }
                        Button {
                            text: qsTr("Reset Questions to Defaults")
                            onClicked: {
                                aiTab.resetRows(ruleModel, page.prefix,
                                                sessionManager.tabAnswerDefaultRules(), aiTab.ruleRow)
                                aiTab.commitRules()
                            }
                        }
                        Item { Layout.fillWidth: true }
                    }

                    // Questions of no AI in particular, which fit every tab -- rows a
                    // person added before the lists were split by AI: shown on every
                    // AI's page, to tick, edit or remove.
                    Label {
                        Layout.topMargin: 8
                        visible: aiTab.tally(appSettings.aiAnswerRules, "").count > 0
                        text: qsTr("Any AI")
                        font.bold: true
                        font.pixelSize: 12
                        opacity: 0.6
                    }

                    Repeater {
                        model: ruleModel

                        RowLayout {
                            visible: aiTab.prefixOf(model.id) === ""
                            Layout.fillWidth: true
                            Layout.leftMargin: 4
                            Layout.rightMargin: 4
                            spacing: 8

                            StyledCheckBox {
                                onCheckedChanged: {
                                    var row = ruleModel.get(index)
                                    if (!row || row.enabled === checked) return
                                    ruleModel.setProperty(index, "enabled", checked)
                                    aiTab.commitRules()
                                }
                                Binding on checked { value: model.enabled }
                            }

                            TextField {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 3
                                text: model.question
                                placeholderText: qsTr("Question the tool asks…")
                                function saveSetting() {
                                    var row = ruleModel.get(index)
                                    if (!row || row.question === text) return
                                    ruleModel.setProperty(index, "question", text)
                                    aiTab.commitRules()
                                }
                                onEditingFinished: saveSetting()
                                Component.onCompleted: {
                                    settings_window.closing.connect(saveSetting)
                                    page.leaving.connect(saveSetting)
                                }
                                Component.onDestruction: {
                                    settings_window.closing.disconnect(saveSetting)
                                    page.leaving.disconnect(saveSetting)
                                }
                            }

                            TextField {
                                Layout.fillWidth: true
                                Layout.preferredWidth: 2
                                text: model.answer
                                placeholderText: qsTr("Answer to give…")
                                function saveSetting() {
                                    var row = ruleModel.get(index)
                                    if (!row || row.answer === text) return
                                    ruleModel.setProperty(index, "answer", text)
                                    aiTab.commitRules()
                                }
                                onEditingFinished: saveSetting()
                                Component.onCompleted: {
                                    settings_window.closing.connect(saveSetting)
                                    page.leaving.connect(saveSetting)
                                }
                                Component.onDestruction: {
                                    settings_window.closing.disconnect(saveSetting)
                                    page.leaving.disconnect(saveSetting)
                                }
                            }

                            Button {
                                text: qsTr("Remove")
                                onClicked: {
                                    var tab = aiTab   // as for a phrase's Remove above
                                    ruleModel.remove(index)
                                    tab.commitRules()
                                }
                            }
                        }
                    }

                    Item { height: 20 }
                }
            }
        }
    }
}
