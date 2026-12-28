/*******************************************************************************
* Copyright (c) 2013-2021 "Filippo Scognamiglio"
* https://github.com/Swordfish90/cool-retro-term
*
* This file is part of cool-retro-term.
*
* cool-retro-term is free software: you can redistribute it and/or modify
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
import QtQuick.Controls 2.0
import CoolRetroTerm 1.0

import "utils.js" as Utils
import "AiCatalog.js" as AiCatalog
import "Orchestrator.js" as Orchestrator
import "ProfileTools.js" as ProfileTools

QtObject {
    readonly property string version: appVersion
    readonly property string build: appBuild
    readonly property int profileVersion: 2

    // STATIC CONSTANTS ////////////////////////////////////////////////////////
    readonly property real screenCurvatureSize: 0.6
    readonly property real minimumFontScaling: 0.25
    readonly property real maximumFontScaling: 2.50
    readonly property real fontScalingStep: 0.05

    readonly property int defaultMargin: 16

    readonly property real minBurnInFadeTime: 0.16
    readonly property real maxBurnInFadeTime: 1.6

    // The width a window's tab sidebar starts with, and goes back to on a
    // double click on its edge (TerminalWindow, TabSidebar).
    readonly property real defaultSidebarWidth: 240
    // The tab sidebar's colors as they start, and as TabSidebar draws one
    // that is empty.
    readonly property var defaultSidebarColors: ({
        "sidebarColor": "#000000",
        "sidebarCardColor": "#1c1c1e",
        "sidebarCardBorderColor": "#3a3a3c",
        "sidebarCardSelectedBorderColor": "#d1d1d6",
        "sidebarCardTitleColor": "#f2f2f7",
        "sidebarCardTextColor": "#aeaeb2",
        "sidebarFrameColor": "#ffffff"
    })
    // The cards' Unselected Text Opacity and Selected Border Width as they
    // start (Settings > Sidebar).
    readonly property real defaultSidebarUnselectedTextOpacity: 0.6
    readonly property int defaultSidebarSelectedBorderWidth: 1
    // Whether the selected group's border starts in its profile's color.
    readonly property bool defaultSidebarGroupSelectedBorderProfile: true
    // The least Settings > Terminal > Terminal Opacity goes to: its slider
    // stops there, and a lower value saved is drawn at it (TerminalWindow).
    readonly property real minimumInactiveTerminalOpacity: 0.1

    // GENERAL SETTINGS ///////////////////////////////////////////////////////
    property bool autoRestoreSessions: false
    // Closing a tab or window DELETES any note on it, so by default the app asks
    // first. Off for anyone who finds the prompt more annoying than the loss.
    property bool confirmNoteDeletion: true
    // Whether a pane is locked on this Mac while a remote client is attached to
    // its session: covered, blurred and its terminal disabled, until Restore
    // Control detaches the client (TerminalContainer). Off, the pane stays live
    // here too, and its header and menu tell of the client instead (SplitPane,
    // FullContextMenu). The lock is the Mac's alone: the daemon takes input
    // from every attached client either way.
    property bool lockRemotePanes: true
    // Shared with every client. The Mac sends its value on each connect and each
    // change here; a change made on a remote client arrives through the daemon
    // and is applied WITHOUT being sent back.
    property bool _applyingRemoteNotePrefs: false
    onConfirmNoteDeletionChanged: {
        if (!_applyingRemoteNotePrefs) sessionManager.sendNotePrefs(confirmNoteDeletion)
    }
    property Connections _notePrefsConnections: Connections {
        target: sessionManager
        function onDaemonConnected() {
            sessionManager.sendNotePrefs(confirmNoteDeletion)
        }
        function onNotePrefsReceived(confirm) {
            _applyingRemoteNotePrefs = true
            confirmNoteDeletion = confirm
            _applyingRemoteNotePrefs = false
        }
    }
    // Whether an AI tool may answer a question another AI's tab is asking, by
    // typing the option as a person would. Off until the person turns it on: it
    // lets one AI approve what another proposes. The daemon holds the value and
    // refuses to type without it; sent on every connect and every change.
    property bool aiMayAnswerPrompts: false
    // Whether an AI tool may type an instruction into another tab's AI, as the
    // person would (send_to_tab), and ask for a tab to be handed over to it.
    // Off until the person turns it on. The daemon types only into a tab with
    // an AI tool in the foreground, never into a question, and never at a shell
    // prompt, except in a tab an AI tool opened (until the person takes it back)
    // or a tab the person hands over when an AI tool asks for it.
    property bool aiMaySendToTabs: false
    // Whether an AI tool may close tabs at all, and whether it may reach past the
    // tabs it owns. Both off: a tab is the person's, but for those an Orchestrator
    // they set opened itself (main.qml aiMayClose). What a tool owns is the
    // daemon's to say -- the tabs it opened, and what those opened in turn; every
    // tab of a window if it runs in that window's first tab. Never its own tab,
    // and never the last tab of the last window.
    property bool aiMayCloseTabs: false
    property bool aiMayCloseAnyTab: false
    onAiMayCloseTabsChanged: _sendTabPrefs()
    onAiMayCloseAnyTabChanged: _sendTabPrefs()
    // Whether programs running OUTSIDE CRT Plus -- an AI in another terminal, a
    // script -- may use the tools at all. Off: only tools running in a CRT Plus tab
    // get in, which the daemon checks from the process tree. Any program the person
    // runs could otherwise read every tab's screen.
    property bool aiAllowOutsideTools: false
    onAiAllowOutsideToolsChanged: _sendTabPrefs()
    // Whether an AI tool may change profiles and how panes look (apply, set,
    // create, update, rename, delete, set default). Reading them needs no switch.
    property bool aiMayChangeProfiles: false
    onAiMayChangeProfilesChanged: _sendTabPrefs()
    // Whether an AI tool may rename any tab or pane, not only its own -- the one
    // it runs in, and those it owns as closing counts them, which the daemon
    // says. Off: the person's tabs keep the names they gave them. The app keeps
    // it alone (TabActions.carryOut); the daemon is never told.
    property bool aiMayRenameAny: false
    // Whether an AI tool may choose which of the Mac's audio inputs a simulated
    // device it opened hears (simulator_audio_input). Off by default: any input
    // can be chosen, a loopback carrying the Mac's own sound among them. Reading
    // the inputs needs no switch. The app keeps it alone; the daemon is never told.
    property bool aiMaySetAudioInput: false
    onAiMaySendToTabsChanged: _sendTabPrefs()
    function _sendTabPrefs() {
        sessionManager.sendTabPrefs(aiMayAnswerPrompts, aiNudges, aiAnswerAutomatically, aiMaySendToTabs,
                                    aiMayCloseTabs, aiMayCloseAnyTab, aiAllowOutsideTools, aiMayChangeProfiles,
                                    aiQuietNotice ? aiQuietNoticeSeconds : 0)
    }
    onAiMayAnswerPromptsChanged: _sendTabPrefs()
    // Whether an AI tool is told that another tab has sent it a message, by one
    // fixed line typed into its tab. On by default: the line never carries the
    // message, and without it a message waits until the tool happens to look.
    property bool aiNudges: true
    onAiNudgesChanged: _sendTabPrefs()
    // Whether an AI tool is told when a tab or pane it gave work -- one it opened,
    // or one handed over to it -- has printed nothing for aiQuietNoticeSeconds and
    // it has not looked there since: one message from CRT Plus each time it goes
    // quiet. On by default, after a minute: without it an AI that stopped to wait
    // never hears that its worker stopped too.
    property bool aiQuietNotice: true
    property int aiQuietNoticeSeconds: 60
    onAiQuietNoticeChanged: _sendTabPrefs()
    onAiQuietNoticeSecondsChanged: _sendTabPrefs()
    // The most panes a tab's Orchestrator may keep open of those it opened, 0
    // for no limit. It is told the number as its role begins and as it changes
    // (TerminalTabs.setOrchestrator, main.qml).
    property int orchestratorPaneLimit: 0
    readonly property int orchestratorPaneLimitMax: 20
    // The rules an Orchestrator is given (Orchestrator.js): the sets the person
    // wrote, and the standard one once edited, as saved; and all there are.
    // Reassigned whole, never changed in place: saving hangs off its signal.
    property var orchestratorRules: []
    readonly property var orchestratorRuleSets: Orchestrator.sets(orchestratorRules, qsTr("Standard"))
    // Whether CRT Plus has asked at a launch to set the AI tools up (main.qml
    // _offerAIToolsSetup). Set whichever way the person answered, so it is
    // asked once; the button in Settings > AI stays for later.
    property bool aiToolsSetupOffered: false
    // Whether Claude Code may use the CRT Plus tools that do no harm without
    // asking each time: a permission rule for each of them in its user settings
    // (the crtplus helper's mcp.cpp says which), which setting the AI tools up
    // puts in, or with this off takes out (main.qml aiToolsSetupCommand). A click
    // on its switch in Settings > AI changes the rules at once (main.qml
    // applyClaudeSetting); this Mac's alone, so no paired device moves it.
    property bool aiClaudeToolsAllowed: true
    /// Whether Claude Code's status line tells CRT Plus how much of its plan is
    /// used (main.qml applyClaudeSetting), for the Dashboard to show.
    property bool aiClaudeUsageShown: false
    // Which questions an AI tool may answer in another tab, and with what:
    // [{ id, question, answer, enabled }, ...], the person's to edit. Only ticked
    // rows count, and an answer not on them is refused; paired devices are sent
    // the whole list to show. Seeded from sessionManager.tabAnswerDefaultRules().
    // ALWAYS reassign the whole array when editing, as with autoAnswerPhrases:
    // in-place mutation emits no change signal.
    property var aiAnswerRules: sessionManager.tabAnswerDefaultRules()
    // Whether CRT Plus answers a listed question by itself, the moment it
    // appears, in a tab an AI tool opened -- no AI has to notice it. Off until the
    // person turns it on, and it does nothing without aiMayAnswerPrompts.
    property bool aiAnswerAutomatically: false
    onAiAnswerAutomaticallyChanged: _sendTabPrefs()
    onAiAnswerRulesChanged: _sendTabRules()
    // The ticked rows, which the daemon goes by, and the whole list, which
    // paired devices show.
    function _sendTabRules() {
        sessionManager.sendTabAnswerRules(aiAnswerRules, autoAnswerMcp)
        sessionManager.sendTabRuleList(aiAnswerRules)
    }
    property Connections _tabPrefsConnections: Connections {
        target: sessionManager
        function onDaemonConnected() {
            _sendTabPrefs()
            _sendTabRules()
        }
        // A paired device asked to turn one switch on or off. It moves under the
        // same rule as its checkbox in Settings > AI -- a switch that needs
        // another one only moves while that one is on -- and the answer is the
        // switches as they now stand, sent even when nothing moved: that is how
        // the device learns its request was handled.
        function onTabPrefChangeRequested(setting, on, deviceName) {
            if (!aiSwitchMayMove(setting) || appSettings[setting] === on) {
                _sendTabPrefs()
                return
            }
            appSettings[setting] = on   // its change handler sends the switches
            remoteAIChangeCount++
            remoteAIChange = { "kind": "switch", "device": deviceName, "setting": setting, "on": on }
        }
        // A paired device asked to tick or untick one row of aiAnswerRules: the
        // first row with that id, since the list sent to it shows no later one.
        // The row changes as its checkbox in Settings > AI changes it -- the whole
        // list reassigned, which saves it and sends it -- and the answer is the
        // whole list as it now stands, sent even when nothing changed or no row
        // has that id.
        function onTabRuleChangeRequested(rowId, on, deviceName) {
            var i = _indexOfId(aiAnswerRules, rowId)
            if (i < 0 || aiAnswerRules[i].enabled === on) {
                sessionManager.sendTabRuleList(aiAnswerRules)
                return
            }
            var row = aiAnswerRules[i]
            aiAnswerRules = _withEnabled(aiAnswerRules, i, on)   // its change handler sends both lists
            remoteAIChangeCount++
            remoteAIChange = { "kind": "rule", "device": deviceName, "question": row.question,
                               "answer": row.answer, "on": on }
        }
        // The same for the default of one trigger phrase in autoAnswerPhrases,
        // the first with that id; its change saves it, arms the open tabs again
        // and sends the phrases. Unlike a row, a request that changes nothing
        // gets no answer: every copy of the phrases carries a new list version,
        // and a phrase choice a device made for one tab against the version
        // before would then be dropped. The device's own timeout ends its wait.
        function onAutoAnswerPhraseChangeRequested(phraseId, on, deviceName) {
            var i = _indexOfId(autoAnswerPhrases, phraseId)
            if (i < 0 || autoAnswerPhrases[i].enabled === on)
                return
            var phrase = autoAnswerPhrases[i]
            autoAnswerPhrases = _withEnabled(autoAnswerPhrases, i, on)
            remoteAIChangeCount++
            remoteAIChange = { "kind": "phrase", "device": deviceName, "phrase": phrase.text, "on": on }
        }
    }
    // Where the first item with this id is in aiAnswerRules or autoAnswerPhrases,
    // or -1.
    function _indexOfId(list, id) {
        for (var i = 0; list && i < list.length; i++)
            if (list[i] && list[i].id === id) return i
        return -1
    }
    // A copy of one of those lists, to reassign whole, with item `index`
    // ticked or unticked and everything else in it kept.
    function _withEnabled(list, index, on) {
        var out = list.slice()
        var item = ({})
        for (var key in list[index])
            item[key] = list[index][key]
        item.enabled = on
        out[index] = item
        return out
    }
    // The last change a paired device made in Settings > AI -- a switch
    // ("kind": "switch"), a row of aiAnswerRules ("rule") or a trigger phrase's
    // default ("phrase") -- shown in every terminal window until the person
    // closes it, so that a change made from elsewhere does not go unnoticed
    // here. Not saved.
    property var remoteAIChange: null
    property int remoteAIChangeCount: 0
    // Whether a switch may move now: the two that mean something only with
    // another one move only while that one is on. Settings > AI enables their
    // checkboxes by it and a paired device's request is held by it, so the rule
    // is written once.
    function aiSwitchMayMove(setting) {
        switch (setting) {
        case "aiAnswerAutomatically": return aiMayAnswerPrompts
        case "aiMayCloseAnyTab":      return aiMayCloseTabs
        }
        return true
    }
    // Each switch's checkbox text. Settings > AI takes its checkboxes' text from
    // here too, so that notice can never name a switch differently.
    function aiSwitchLabel(setting) {
        switch (setting) {
        case "aiAllowOutsideTools":   return qsTr("Let tools outside CRT Plus use these tools")
        case "aiMayAnswerPrompts":    return qsTr("Let AI tools answer questions in other tabs")
        case "aiAnswerAutomatically": return qsTr("Answer these by itself in tabs an AI tool opened")
        case "aiMaySendToTabs":       return qsTr("Let AI tools type instructions into other tabs")
        case "aiMayCloseTabs":        return qsTr("Let AI tools close tabs when you ask them to")
        case "aiMayCloseAnyTab":      return qsTr("Let them close any tab, not only their own")
        case "aiMayChangeProfiles":   return qsTr("Let AI tools change profiles and how tabs look")
        case "aiMayRenameAny":        return qsTr("Let AI tools rename any tab or pane, not only their own")
        case "aiMaySetAudioInput":    return qsTr("Let AI tools choose the audio input of simulated devices")
        case "aiNudges":              return qsTr("Tell an AI tool when another tab sends it a message")
        }
        return setting
    }
    property int scrollSpeed: 3
    // The fewest columns a terminal has, in a pane of any width: a narrower
    // pane shows part of them and pans (TerminalDisplay.minimumColumns). 0
    // gives a pane only the columns that fit.
    property int minimumColumns: 80
    readonly property int maximumMinimumColumns: 500
    // How dark a split tab's unfocused panes are drawn, 0 to 0.8, for a new
    // tab; each pane then keeps its own (SplitPane.paneDim). A pane still on
    // the default follows it when it changes.
    property real unfocusedPaneDim: 0.5
    property real _unfocusedPaneDimWas: 0.5  // a plain value, not a binding to it
    signal unfocusedPaneDimMoved(real from, real to)
    onUnfocusedPaneDimChanged: {
        var from = _unfocusedPaneDimWas
        _unfocusedPaneDimWas = unfocusedPaneDim
        unfocusedPaneDimMoved(from, unfocusedPaneDim)
    }
    // Whether pane headers show for a new tab; each pane of a split then
    // keeps its own (SplitPane.paneHeaderShown). A hidden one shows while the
    // pointer is over its pane.
    property bool paneHeadersShown: true
    // How Chat View (RepliesView) looks in a pane that has picked none
    // (Pane > Chat View Look, TerminalContainer.repliesLook): in CRT Plus's
    // own colors ("crtPlus"), or the pane's profile's, in the system's font
    // ("profileColors") or the terminal's ("profileFont").
    readonly property var repliesLooks: ["crtPlus", "profileColors", "profileFont"]
    property string repliesLook: "profileColors"
    /// An AI tool's pane shows Chat View as the tool starts
    /// (TerminalContainer._startsInChat).
    property bool repliesAtStart: false
    // Their text's size in the system's font, the looks "crtPlus" and
    // "profileColors" (Settings > Chat > Text Size), in points: each pane
    // zooms from it (RepliesView.zoomBy), and Actual Text Size goes back to
    // it. "profileFont" starts from the terminal's own size instead.
    readonly property real defaultRepliesTextSize: 12.5
    readonly property real smallestRepliesTextSize: 9
    readonly property real largestRepliesTextSize: 24
    property real repliesTextSize: defaultRepliesTextSize
    // A frame round the Chat View (Settings > Chat > Chat Frame), as
    // webFrame* round a browser pane's page, with the same defaults: off at
    // size 0 (RepliesView, PanelFrame). A pane may have a Size and Radius of
    // its own (TerminalContainer.chatFrameSize, chatFrameRadius).
    readonly property string defaultChatFrameColor: "#ffffff"
    property real chatFrameSize: 0
    property real chatFrameTopBottom: 1.0
    property string chatFrameColor: defaultChatFrameColor
    property real chatFrameShininess: 0.2
    property bool chatFrameSolid: false
    property bool chatFrameFlat: false
    // The inner corners' radius, as webFrameRadius: square by default.
    property real chatFrameRadius: 0
    // The port of the last address on this computer or an IP address opened
    // in a browser pane: Split with Browser offers "http://localhost:" and it.
    property int browserLastPort: 3000
    // The simulated device a simulator pane showed last, by its identifier:
    // the window bar's simulator button opens it again. Empty until one is
    // shown.
    property string simulatorLastDevice: ""
    // The Android virtual device (AVD) an Android pane showed last, by its
    // name: Split with Android Simulator shows it again. Empty until one is
    // shown.
    property string androidLastDevice: ""
    // The Mac's audio input each Android virtual device hears, for its
    // microphone: its uid, by the AVD's name. An AVD not in it hears none, as
    // every AVD starts out. Given to AndroidMicrophones, which feeds the
    // devices, whenever it changes, and so as the settings are loaded.
    property var androidAudioInputs: ({})
    onAndroidAudioInputsChanged: androidMicrophones.setInputs(androidAudioInputs)
    /// Has AVD `avd` hear the Mac's audio input `uid`; "" for none again.
    /// Given to AndroidMicrophones by itself first: an input chosen has it
    /// ask the person to let CRT Plus use the microphone, when they were
    /// never asked, which the settings as they are loaded do not.
    function setAndroidAudioInput(avd, uid) {
        if ((androidAudioInputs[avd] || "") === uid) return
        androidMicrophones.setInput(avd, uid)
        var inputs = {}
        for (var name in androidAudioInputs) inputs[name] = androidAudioInputs[name]
        if (uid === "") delete inputs[avd]
        else inputs[avd] = uid
        androidAudioInputs = inputs
    }
    // A simulator pane's background and header: "dark", "light", or "auto",
    // dark or light as macOS's appearance is (SplitPane). Never the simulated
    // device's own appearance, which each pane sets (its header's button).
    property string simulatorPaneTheme: "auto"
    // After how many minutes a booted device that simulator panes showed and
    // left unused is shut down (SimulatorIdle), one of
    // simulatorIdleShutdownSteps; 0 for never.
    readonly property var simulatorIdleShutdownSteps: [0, 15, 30, 60, 120]
    property int simulatorIdleShutdownMinutes: 0
    // A frame round each simulator pane's screen, between its header and its
    // footer, as webFrame* round a browser pane's page, with the same
    // defaults (Size, Top/bottom, Radius, color, Shininess, Solid color,
    // Flat): off at size 0 (SplitPane, PanelFrame).
    readonly property string defaultSimulatorFrameColor: "#ffffff"
    property real simulatorFrameSize: 0
    property real simulatorFrameTopBottom: 1.0
    property string simulatorFrameColor: defaultSimulatorFrameColor
    property real simulatorFrameShininess: 0.2
    property bool simulatorFrameSolid: false
    property bool simulatorFrameFlat: false
    // The inner corners' radius, as webFrameRadius: square by default.
    property real simulatorFrameRadius: 0
    // Reading aloud and dictation (Settings > Speech), handed to the `speech`
    // service by pushSpeechSettings() as they load and change; their meaning
    // is the service's properties' (speechservice.h). The voice's id, "" for
    // the system's default voice; speed 0 to 1, 0.5 the voice's normal one;
    // pitch 0.5 to 2; volume 0 to 1; the pause between two replies, seconds.
    property string speechVoice: ""
    readonly property real defaultSpeechRate: 0.5
    property real speechRate: defaultSpeechRate
    property real speechPitch: 1.0
    property real speechVolume: 1.0
    readonly property real defaultSpeechPauseSeconds: 1.0
    property real speechPauseSeconds: defaultSpeechPauseSeconds
    property bool speechMatchLanguage: true
    property bool speechSkipCodeBlocks: true
    property bool speechShortenLinks: true
    // The locale dictation recognizes, "" for the system's; and whether it may
    // send the audio to Apple for one this Mac can't recognize itself, without
    // asking each time.
    property string speechDictationLocale: ""
    property bool speechAllowServerDictation: false
    // Saved on a change as the rest are (settingsProps), and pushed to the
    // speech service.
    readonly property var _speechSettings: ["speechVoice", "speechRate", "speechPitch", "speechVolume",
        "speechPauseSeconds", "speechMatchLanguage", "speechSkipCodeBlocks", "speechShortenLinks",
        "speechDictationLocale", "speechAllowServerDictation"]
    function pushSpeechSettings() {
        speech.voice = speechVoice
        speech.rate = speechRate
        speech.pitch = speechPitch
        speech.volume = speechVolume
        speech.pauseSeconds = speechPauseSeconds
        speech.matchLanguage = speechMatchLanguage
        speech.skipCodeBlocks = speechSkipCodeBlocks
        speech.shortenLinks = speechShortenLinks
        speech.dictationLocale = speechDictationLocale
        speech.allowServerRecognition = speechAllowServerDictation
    }
    // Speed, pitch, volume and pause as shipped; the voice and the switches
    // are kept.
    function resetSpeechVoice() {
        speechRate = defaultSpeechRate
        speechPitch = 1.0
        speechVolume = 1.0
        speechPauseSeconds = defaultSpeechPauseSeconds
    }
    // Whether browser panes block loads from known ad and tracker hosts
    // (NativeWebView.contentBlocking). Turned on and off in Settings > Web,
    // and in the browser menus: the window bar's browser button, held, and a
    // page's site button (TerminalTabs).
    property bool browserBlockAds: true
    // Whether a web link opened in a terminal opens in a browser pane of its
    // tab rather than the default browser (SplitPane._openWebLink).
    property bool browserOpensLinks: true
    // Whether a plain click on a file on this Mac, in a terminal, opens it in
    // a file pane beside the terminal (PreprocessedTerminal, SplitPane
    // _openFileBeside). Off, a file opens with Cmd-click alone, as ever.
    property bool filePaneOpensFiles: false
    // A frame round each file pane's view, under its header, as webFrame*
    // round a browser pane's page, with the same defaults (Size,
    // Top/bottom, Radius, color, Shininess, Solid color, Flat): off at
    // size 0 (SplitPane, PanelFrame).
    readonly property string defaultFileFrameColor: "#ffffff"
    property real fileFrameSize: 0
    property real fileFrameTopBottom: 1.0
    property string fileFrameColor: defaultFileFrameColor
    property real fileFrameShininess: 0.2
    property bool fileFrameSolid: false
    property bool fileFrameFlat: false
    // The inner corners' radius, as webFrameRadius: square by default.
    property real fileFrameRadius: 0
    // Settings > Editor: a file pane's text colors for each group of
    // languages (FilePanes.colorGroups, by key): the theme
    // (FilePanes.colorThemes' id), the background ("profile", "dark",
    // "light", "auto" or "custom", FilePaneView.backgroundChoice) and the
    // color a custom one is. A group not in them has "profile".
    property var fileGroupThemes: ({})
    property var fileGroupBackgrounds: ({})
    property var fileGroupCustomBackgrounds: ({})
    /// Group `key`'s `value` in `which` ("themes", "backgrounds" or
    /// "customBackgrounds"), in a new object, so that what binds to it hears.
    function setFileGroupColor(which, key, value) {
        var name = which === "themes" ? "fileGroupThemes"
                 : which === "backgrounds" ? "fileGroupBackgrounds" : "fileGroupCustomBackgrounds"
        var old = appSettings[name]
        if ((old[key] || "") === value) return
        var next = {}
        for (var k in old) next[k] = old[k]
        if (value === "" || value === "profile") delete next[key]
        else next[key] = value
        appSettings[name] = next
    }
    // A frame round each browser pane's page, under its toolbar, like the tab
    // sidebar's (Size, Top/bottom, Radius, color, Shininess, Solid color,
    // Flat): off at size 0 (SplitPane, PanelFrame).
    readonly property string defaultWebFrameColor: "#ffffff"
    property real webFrameSize: 0
    property real webFrameTopBottom: 1.0
    property string webFrameColor: defaultWebFrameColor
    property real webFrameShininess: 0.2
    property bool webFrameSolid: false
    property bool webFrameFlat: false
    // The inner corners' radius, 0 to 1 for 0 to 120 pixels (panelFrameRadius):
    // square by default, as the page is.
    property real webFrameRadius: 0
    // A browser pane's toolbar: "dark", "light", or "auto", dark or light as
    // macOS's appearance is (SplitPane's paneHeader).
    property string webToolbarTheme: "auto"
    // The address a new browser pane the person opens goes to, and the
    // toolbar's Home button; "" for none: both then open the start page
    // (BrowserStartPage; TerminalTabs.openBrowserSplit). Kept as
    // Utils.browserUrl makes it.
    property string webHomePage: ""
    // Browser panes' page zoom in percent, webZoomLevels' steps
    // (NativeWebView.defaultZoom), unless a pane has its own from Zoom In
    // and Zoom Out (SplitPane's browserComponent zoomPercent).
    readonly property var webZoomLevels: [50, 67, 75, 80, 90, 100, 110, 125, 150, 175, 200]
    property int webDefaultZoom: 100
    // Where text typed in a browser pane's address field that is no address
    // is searched (Utils.browserUrl): a key of Utils.searchEngines.
    property string webSearchEngine: "duckduckgo"
    // Whether browser panes opened from now on are private: their cookies,
    // caches and site storage are kept in memory only (BrowserData).
    property bool webPrivate: false
    // Whether a new window shows its tab sidebar: as the last window whose
    // sidebar was shown or hidden left it. Each window then keeps its own
    // (TerminalWindow.sidebarShown).
    property bool sidebarShown: false
    // The width a new window's tab sidebar starts with: the last one set by
    // dragging a sidebar's edge (TerminalWindow.sidebarWidth).
    property real sidebarWidth: defaultSidebarWidth
    // Whether the tab strip stays while a window's tab sidebar shows. Off, it
    // goes as the sidebar comes in, which lists the tabs (TerminalTabs).
    property bool tabBarWithSidebar: true
    // The tab sidebar's color, and how much of the desktop behind the window
    // it covers: below 1 the desktop shows through it, blurred (TabSidebar,
    // TerminalWindow).
    property string sidebarColor: defaultSidebarColors.sidebarColor
    property real sidebarOpacity: 0.55
    // The tab sidebar's cards: each in its own profile's colors, or, off,
    // all in these (TabSidebar's CardTheme).
    property bool sidebarUseProfileColors: true
    property string sidebarCardColor: defaultSidebarColors.sidebarCardColor
    property string sidebarCardBorderColor: defaultSidebarColors.sidebarCardBorderColor
    property string sidebarCardSelectedBorderColor: defaultSidebarColors.sidebarCardSelectedBorderColor
    property string sidebarCardTitleColor: defaultSidebarColors.sidebarCardTitleColor
    property string sidebarCardTextColor: defaultSidebarColors.sidebarCardTextColor
    // The selected card's fill, a pane's card's at rest, and a split tab's
    // group's fill and edge, on another tab and on the tab shown: empty, as
    // they start, for the ones mixed or taken from the colors above.
    property string sidebarCardSelectedColor: ""
    property string sidebarPaneCardColor: ""
    property string sidebarGroupColor: ""
    property string sidebarGroupSelectedColor: ""
    property string sidebarGroupBorderColor: ""
    property string sidebarGroupSelectedBorderColor: ""
    // The tab shown's group's edge in its tab's profile's text color, with
    // either color source, over the one above (TabSidebar's CardTheme).
    property bool sidebarGroupSelectedBorderProfile: defaultSidebarGroupSelectedBorderProfile
    // How far the selected card's fill goes from its card color toward its
    // title color, with either color source, unless one is picked for it;
    // a card under the mouse goes half as far, and a split tab's cards a
    // quarter as far apart (TabSidebar's CardTheme).
    property real sidebarSelectionStrength: 0.16
    // How strongly the text of a card not selected shows, from its color
    // toward its card's, though never past what stays readable on the card
    // (TabSidebar's CardTheme.dimmed); 1 for full.
    property real sidebarUnselectedTextOpacity: defaultSidebarUnselectedTextOpacity
    // The selected card's edge and the tab shown's group's, in pixels, 1 to
    // 4 (TabSidebar's CardTheme.selectedEdgeWidth).
    property int sidebarSelectedBorderWidth: defaultSidebarSelectedBorderWidth
    // An icon beside each card's title: its session's terminal, in its
    // profile's colors (TabSidebar's CardIcon).
    property bool sidebarShowSessionIcons: true
    // A frame round the tab sidebar, like a profile's round its terminal
    // (Size, Top/bottom, Radius, color, Shininess, Solid color, Flat): off at
    // size 0 (TabSidebar).
    property real sidebarFrameSize: 0
    property real sidebarFrameTopBottom: 1.0
    property string sidebarFrameColor: defaultSidebarColors.sidebarFrameColor
    property real sidebarFrameShininess: 0.2
    property bool sidebarFrameSolid: false
    property bool sidebarFrameFlat: false
    // The inner corners' radius, as webFrameRadius: 4 pixels by default.
    property real sidebarFrameRadius: 4 / 120
    // While another app is the active one, every window draws its terminal's
    // background, frame and margin at inactiveTerminalOpacity, over the
    // desktop, blurred; the text as it is (TerminalWindow, ShaderTerminal).
    property bool translucentWhenInactive: true
    property real inactiveTerminalOpacity: 0.7

    readonly property string defaultAttentionChars: "\u2733\u25C7\u270B"  // ✳ ◇ ✋
    property string attentionChars: defaultAttentionChars
    // Global default for auto-answering AI coding-assistant permission prompts
    // on your behalf. Per-tab tri-state override lives in TerminalTabs; the
    // resolved effective bool is pushed to the daemon per session. Default OFF.
    property bool autoAnswerPermissions: false
    // Whether auto-answer also answers Claude Code's boxes for MCP tools, in the
    // tab (KSession) and in the daemon's answering by itself (every row of
    // aiAnswerRules sent with TAB_RULE_NOT_MCP while off). On as shipped. A box is
    // known for an MCP tool's only while its "(MCP)" row is in view.
    property bool autoAnswerMcp: true
    onAutoAnswerMcpChanged: {
        sessionManager.setAutoAnswerMcp(autoAnswerMcp)
        _sendTabRules()
    }
    // Whether Claude Code's folder-trust question is answered "Yes, I trust this
    // folder" in every tab, those the person opened included, whatever
    // autoAnswerPermissions says (KSession). Off as shipped.
    property bool autoAnswerClaudeTrust: false
    onAutoAnswerClaudeTrustChanged: sessionManager.setAutoAnswerClaudeTrust(autoAnswerClaudeTrust)
    // User-editable auto-answer trigger phrases: [{ id, text, enabled }, ...].
    // Seeded from the detector's OWN variant table via
    // sessionManager.autoAnswerDefaultPhrases(), so the settings list can never
    // drift from what the matcher actually knows. `enabled` is the DEFAULT a new
    // session starts with, not a live override -- per-session state diverges from
    // here once a session exists.
    // ALWAYS reassign the whole array when editing: in-place element mutation
    // emits no autoAnswerPhrasesChanged, so it would neither save nor push.
    property var autoAnswerPhrases: sessionManager.autoAnswerDefaultPhrases()
    // Quiescence window (ms) for the auto-answer "done, waiting" badge: when a
    // pane has auto-answer ON, its AI-attention title marker only raises a badge
    // if it survives untouched this long (a serviced prompt clears well within
    // it). Code-level tunable — no UI, intentionally not persisted.
    property int autoAnswerIdleBadgeMs: 5000
    property bool showMenubar: false

    property bool showTerminalSize: true
    property real windowScaling: 1.0

    property int effectsFrameSkip: 3

    property real bloomQuality: 0.5
    property real burnInQuality: 0.5

    property bool blinkingCursor: false
    property int cursorShape: 0    // 0=Block, 1=Underline, 2=IBeam
    property string cursorCharacter: ""


    // PROFILE SETTINGS ///////////////////////////////////////////////////////
    property real windowOpacity: 1.0
    property real ambientLight: 0.2
    property real contrast: 0.80
    property real brightness: 0.5
    property bool highImpedance: false  // 75Ω (false) vs Hi-Z (true) - simulates CRT input impedance switch

    property bool useCustomCommand: false
    property string customCommand: ""

    property string editorCommand: ""
    property string remoteEditorCommand: ""
    property string promptCharacters: "$, #, %, >"
    // Chat View's printing (ProfileSettings.slowPrinting): off in a profile
    // that holds none of these.
    property bool slowPrinting: false
    property int slowPrintingSpeed: ProfileTools.LOAD_DEFAULTS.slowPrintingSpeed
    property real slowPrintingLongest: ProfileTools.LOAD_DEFAULTS.slowPrintingLongest
    property bool printingSound: false
    property real printingSoundVolume: ProfileTools.LOAD_DEFAULTS.printingSoundVolume
    property string printingSoundName: ProfileTools.LOAD_DEFAULTS.printingSoundName
    property string promptSound: ProfileTools.LOAD_DEFAULTS.promptSound
    // What Now says in Chat View (ProfileSettings.thinkingMessages).
    property string thinkingMessages: ""
    property string compactingMessage: ""
    // No printing sound from any pane, whatever its profile says.
    property bool mutePrintingSounds: false
    /// Only the sound of a prompt sent from Chat View's box.
    property bool mutePromptSounds: false
    // Chat View's sounds also from a pane on screen without the keyboard;
    // off, only the pane with it sounds.
    property bool soundsFromUnfocusedPanes: false

    property string _backgroundColor: "#000000"
    property string _fontColor: "#ff8100"
    property string _frameColor: "#ffffff"
    // The pane header's title color, "#rrggbb"; empty to follow the Font color.
    property string paneHeaderTitleColor: ""
    // The space before the pane header's title, in pixels, 0 to 80, used while
    // the frame is on; -1 for Auto (SplitPane's _paneHeaderInset).
    property int paneHeaderTitleSpace: -1
    property string terminalColorScheme: "cool-retro-term"
    property bool preserveAnsiColors: false
    property string saturatedColor: Utils.saturatedColor(_fontColor, saturationColor)
    // Hi-Z (unterminated) boosts brightness and glow - signal voltage increases without 75Ω termination
    readonly property real effectiveBrightness: highImpedance ? Math.min(1.0, brightness + 0.35) : brightness
    readonly property real effectiveBloom: highImpedance ? Math.min(1.0, bloom + 0.3) : bloom
    property color fontColor: Utils.contrasted(_backgroundColor, saturatedColor, contrast)
    property color backgroundColor: Utils.contrasted(saturatedColor, _backgroundColor, contrast)

    property color frameColor: Utils.strToColor(_frameColor)

    property real staticNoise: 0.12
    property real screenCurvature: 0.3
    property real glowingLine: 0.2
    property real burnIn: 0.25
    property real bloom: 0.55

    property real chromaColor: 0.25
    property real saturationColor: 0.25

    property real jitter: 0.2

    property real horizontalSync: 0.08
    property real flickering: 0.1

    property real rgbShift: 0.0

    property real _frameShininess: 0.2
    property real frameShininess: _frameShininess * 0.5
    property bool solidFrameColor: false  // Use frame color directly instead of mixing with font/background
    property bool flatFrame: false  // Flat solid color without 3D bevel shading

    property real _frameSize: 0.2
    property real _frameTopBottom: 1.0  // top/bottom frame thickness, as a share of the left/right one
    property real frameSize: _frameSize * 0.075

    property real _screenRadius: 0.2
    property real screenRadius: Utils.lint(4.0, 120.0, _screenRadius)

    property real _margin: 0.5
    property real margin: Utils.lint(1.0, 40.0, _margin) + (1.0 - Math.SQRT1_2) * screenRadius

    readonly property bool frameEnabled: ambientLight > 0 || _frameSize > 0 || screenCurvature > 0

    readonly property int no_rasterization: 0
    readonly property int scanline_rasterization: 1
    readonly property int pixel_rasterization: 2
    readonly property int subpixel_rasterization: 3
    readonly property int modern_rasterization: 4

    property alias rasterization: fontManager.rasterization

    readonly property int bundled_fonts: 0
    readonly property int system_fonts: 1

    property alias fontSource: fontManager.fontSource

    // FONTS //////////////////////////////////////////////////////////////////
    readonly property real baseFontScaling: 0.75
    property alias fontScaling: fontManager.fontScaling

    property alias fontWidth: fontManager.fontWidth
    property alias lineSpacing: fontManager.lineSpacing

    property alias lowResolutionFont: fontManager.lowResolutionFont

    property alias fontName: fontManager.fontName
    property alias filteredFontList: fontManager.filteredFontList

    property FontManager fontManager: FontManager {
        id: fontManager
        baseFontScaling: baseFontScaling
    }

    // DEFAULT PROFILE ////////////////////////////////////////////////////////
    property string defaultProfileName: "CRT Plus"
    property int currentProfileIndex: -1
    property var builtinProfileDefaults: ({})

    // Profile list version — monotonic counter sent with MSG_PROFILE_LIST
    // so the remote client can echo it back in MSG_PROFILE_SELECT for staleness checks.
    property int _profileListVersion: 0
    // Monotonic, Mac-authored. Lets a later per-session arming message be
    // rejected against a stale list. Gaps are expected: it increments before the
    // connectivity check, so a push attempted while disconnected burns a number.
    property int _autoAnswerPhraseListVersion: 0

    // Dirty tracking: detect unsaved changes vs. the loaded profile.
    // _profileRevision increments on every property change; referencing it in
    // profileDirty forces QML to re-evaluate the binding (QML can't track
    // dependencies inside composeProfileString()).
    property string _profileSnapshot: ""
    property int _profileRevision: 0
    readonly property bool profileDirty: _profileRevision >= 0
                                         && _profileSnapshot !== ""
                                         && composeProfileString() !== _profileSnapshot

    signal initializedSettings
    signal profileChanged()

    function incrementScaling() {
        fontScaling = Math.min(fontScaling + fontScalingStep, maximumFontScaling)
    }

    function decrementScaling() {
        fontScaling = Math.max(fontScaling - fontScalingStep, minimumFontScaling)
    }

    function close() {
        storeSettings()
        storeCustomProfiles()
        Qt.quit()
    }

    property Storage storage: Storage {}

    // Debounced settings persistence. Restarted by the change signals of every
    // general setting (see the wiring in Component.onCompleted) so an edit lands
    // in _CURRENT_SETTINGS ~1s later, surviving ANY exit — force-kill, an
    // installer stop, a crash — not just the graceful paths that reach
    // storeSettings() (markQuitting on QEvent::Quit, or close() on last-window).
    // Those paths never fire in the installer-stop workflow, which is why newer
    // keys (autoAnswerPermissions, scrollSpeed, …) never reached disk. Debounced
    // (1s, non-repeating) to coalesce slider drags into a single SQLite write.
    property Timer _settingsSaveTimer: Timer {
        interval: 1000
        repeat: false
        onTriggered: storeSettings()
    }

    function stringify(obj) {
        var replacer = function (key, val) {
            return val.toFixed ? Number(val.toFixed(4)) : val
        }
        return JSON.stringify(obj, replacer, 2)
    }

    function composeSettingsString() {
        var settings = {
            "effectsFrameSkip": effectsFrameSkip,
            "windowScaling": windowScaling,
            "showTerminalSize": showTerminalSize,
            "showMenubar": showMenubar,
            "bloomQuality": bloomQuality,
            "burnInQuality": burnInQuality,
            "autoRestoreSessions": autoRestoreSessions,
            "confirmNoteDeletion": confirmNoteDeletion,
            "lockRemotePanes": lockRemotePanes,
            "attentionChars": attentionChars,
            "autoAnswerPermissions": autoAnswerPermissions,
            "autoAnswerMcp": autoAnswerMcp,
            "autoAnswerClaudeTrust": autoAnswerClaudeTrust,
            "aiMayAnswerPrompts": aiMayAnswerPrompts,
            "aiNudges": aiNudges,
            "aiQuietNotice": aiQuietNotice,
            "aiQuietNoticeSeconds": aiQuietNoticeSeconds,
            "orchestratorPaneLimit": orchestratorPaneLimit,
            "orchestratorRules": orchestratorRules,
            "aiToolsSetupOffered": aiToolsSetupOffered,
            "aiClaudeToolsAllowed": aiClaudeToolsAllowed,
            "aiClaudeUsageShown": aiClaudeUsageShown,
            "aiAnswerRules": aiAnswerRules,
            "aiAnswerAutomatically": aiAnswerAutomatically,
            "aiMaySendToTabs": aiMaySendToTabs,
            "aiMayCloseTabs": aiMayCloseTabs,
            "aiMayCloseAnyTab": aiMayCloseAnyTab,
            "aiAllowOutsideTools": aiAllowOutsideTools,
            "aiMayChangeProfiles": aiMayChangeProfiles,
            "aiMayRenameAny": aiMayRenameAny,
            "aiMaySetAudioInput": aiMaySetAudioInput,
            "aiAnswerRulesOffered": _aiAnswerRuleIdsOffered(),
            "scrollSpeed": scrollSpeed,
            "minimumColumns": minimumColumns,
            "unfocusedPaneDim": unfocusedPaneDim,
            "paneHeadersShown": paneHeadersShown,
            "repliesLook": repliesLook,
            "repliesAtStart": repliesAtStart,
            "mutePrintingSounds": mutePrintingSounds,
            "mutePromptSounds": mutePromptSounds,
            "soundsFromUnfocusedPanes": soundsFromUnfocusedPanes,
            "repliesTextSize": repliesTextSize,
            "chatFrameSize": chatFrameSize,
            "chatFrameTopBottom": chatFrameTopBottom,
            "chatFrameColor": chatFrameColor,
            "chatFrameShininess": chatFrameShininess,
            "chatFrameSolid": chatFrameSolid,
            "chatFrameFlat": chatFrameFlat,
            "chatFrameRadius": chatFrameRadius,
            "browserLastPort": browserLastPort,
            "simulatorLastDevice": simulatorLastDevice,
            "androidLastDevice": androidLastDevice,
            "androidAudioInputs": androidAudioInputs,
            "simulatorPaneTheme": simulatorPaneTheme,
            "simulatorIdleShutdownMinutes": simulatorIdleShutdownMinutes,
            "simulatorFrameSize": simulatorFrameSize,
            "simulatorFrameTopBottom": simulatorFrameTopBottom,
            "simulatorFrameColor": simulatorFrameColor,
            "simulatorFrameShininess": simulatorFrameShininess,
            "simulatorFrameSolid": simulatorFrameSolid,
            "simulatorFrameFlat": simulatorFrameFlat,
            "simulatorFrameRadius": simulatorFrameRadius,
            "speechVoice": speechVoice,
            "speechRate": speechRate,
            "speechPitch": speechPitch,
            "speechVolume": speechVolume,
            "speechPauseSeconds": speechPauseSeconds,
            "speechMatchLanguage": speechMatchLanguage,
            "speechSkipCodeBlocks": speechSkipCodeBlocks,
            "speechShortenLinks": speechShortenLinks,
            "speechDictationLocale": speechDictationLocale,
            "speechAllowServerDictation": speechAllowServerDictation,
            "browserBlockAds": browserBlockAds,
            "browserOpensLinks": browserOpensLinks,
            "filePaneOpensFiles": filePaneOpensFiles,
            "fileFrameSize": fileFrameSize,
            "fileFrameTopBottom": fileFrameTopBottom,
            "fileFrameColor": fileFrameColor,
            "fileFrameShininess": fileFrameShininess,
            "fileFrameSolid": fileFrameSolid,
            "fileFrameFlat": fileFrameFlat,
            "fileFrameRadius": fileFrameRadius,
            "fileGroupThemes": fileGroupThemes,
            "fileGroupBackgrounds": fileGroupBackgrounds,
            "fileGroupCustomBackgrounds": fileGroupCustomBackgrounds,
            "webFrameSize": webFrameSize,
            "webFrameTopBottom": webFrameTopBottom,
            "webFrameColor": webFrameColor,
            "webFrameShininess": webFrameShininess,
            "webFrameSolid": webFrameSolid,
            "webFrameFlat": webFrameFlat,
            "webFrameRadius": webFrameRadius,
            "webToolbarTheme": webToolbarTheme,
            "webHomePage": webHomePage,
            "webDefaultZoom": webDefaultZoom,
            "webSearchEngine": webSearchEngine,
            "webPrivate": webPrivate,
            "sidebarShown": sidebarShown,
            "sidebarWidth": sidebarWidth,
            "tabBarWithSidebar": tabBarWithSidebar,
            "sidebarColor": sidebarColor,
            "sidebarOpacity": sidebarOpacity,
            "sidebarUseProfileColors": sidebarUseProfileColors,
            "sidebarCardColor": sidebarCardColor,
            "sidebarCardBorderColor": sidebarCardBorderColor,
            "sidebarCardSelectedBorderColor": sidebarCardSelectedBorderColor,
            "sidebarSelectionStrength": sidebarSelectionStrength,
            "sidebarUnselectedTextOpacity": sidebarUnselectedTextOpacity,
            "sidebarSelectedBorderWidth": sidebarSelectedBorderWidth,
            "sidebarCardTitleColor": sidebarCardTitleColor,
            "sidebarCardTextColor": sidebarCardTextColor,
            "sidebarCardSelectedColor": sidebarCardSelectedColor,
            "sidebarPaneCardColor": sidebarPaneCardColor,
            "sidebarGroupColor": sidebarGroupColor,
            "sidebarGroupSelectedColor": sidebarGroupSelectedColor,
            "sidebarGroupBorderColor": sidebarGroupBorderColor,
            "sidebarGroupSelectedBorderColor": sidebarGroupSelectedBorderColor,
            "sidebarGroupSelectedBorderProfile": sidebarGroupSelectedBorderProfile,
            "sidebarShowSessionIcons": sidebarShowSessionIcons,
            "sidebarFrameSize": sidebarFrameSize,
            "sidebarFrameTopBottom": sidebarFrameTopBottom,
            "sidebarFrameColor": sidebarFrameColor,
            "sidebarFrameShininess": sidebarFrameShininess,
            "sidebarFrameSolid": sidebarFrameSolid,
            "sidebarFrameFlat": sidebarFrameFlat,
            "sidebarFrameRadius": sidebarFrameRadius,
            "translucentWhenInactive": translucentWhenInactive,
            "inactiveTerminalOpacity": inactiveTerminalOpacity,
            "autoAnswerPhrases": autoAnswerPhrases
        }
        return stringify(settings)
    }

    function composeProfileObject() {
        var profile = {
            "backgroundColor": _backgroundColor,
            "fontColor": _fontColor,
            "terminalColorScheme": terminalColorScheme,
            "preserveAnsiColors": preserveAnsiColors,
            "flickering": flickering,
            "horizontalSync": horizontalSync,
            "staticNoise": staticNoise,
            "chromaColor": chromaColor,
            "saturationColor": saturationColor,
            "screenCurvature": screenCurvature,
            "glowingLine": glowingLine,
            "burnIn": burnIn,
            "bloom": bloom,
            "rasterization": rasterization,
            "jitter": jitter,
            "rgbShift": rgbShift,
            "brightness": brightness,
            "contrast": contrast,
            "highImpedance": highImpedance,
            "ambientLight": ambientLight,
            "windowOpacity": windowOpacity,
            "fontName": fontName,
            "fontSource": fontSource,
            "fontWidth": fontWidth,
            "lineSpacing": lineSpacing,
            "margin": _margin,
            "blinkingCursor": blinkingCursor,
            "cursorShape": cursorShape,
            "cursorCharacter": cursorCharacter,
            "frameSize": _frameSize,
            "frameTopBottom": _frameTopBottom,
            "screenRadius": _screenRadius,
            "frameColor": _frameColor,
            "frameShininess": _frameShininess,
            "solidFrameColor": solidFrameColor,
            "flatFrame": flatFrame,
            "paneHeaderTitleColor": paneHeaderTitleColor,
            "paneHeaderTitleSpace": paneHeaderTitleSpace,
            "fontScaling": fontScaling,
            "useCustomCommand": useCustomCommand,
            "customCommand": customCommand,
            "editorCommand": editorCommand,
            "remoteEditorCommand": remoteEditorCommand,
            "promptCharacters": promptCharacters,
            "slowPrinting": slowPrinting,
            "slowPrintingSpeed": slowPrintingSpeed,
            "slowPrintingLongest": slowPrintingLongest,
            "printingSound": printingSound,
            "printingSoundVolume": printingSoundVolume,
            "printingSoundName": printingSoundName,
            "promptSound": promptSound,
            "thinkingMessages": thinkingMessages,
            "compactingMessage": compactingMessage
        }
        return profile
    }

    function composeProfileString() {
        return stringify(composeProfileObject())
    }

    function loadSettings() {
        var settingsString = storage.getSetting("_CURRENT_SETTINGS")
        var profileString = storage.getSetting("_CURRENT_PROFILE")

        var storedDefaultProfileName = storage.getSetting("_DEFAULT_PROFILE_NAME")
        if (storedDefaultProfileName)
            defaultProfileName = storedDefaultProfileName

        if (!settingsString)
            return
        if (!profileString)
            return

        loadSettingsString(settingsString)
        loadProfileString(profileString)
    }

    function storeSettings() {
        var settingsString = composeSettingsString()
        var profileString = composeProfileString()

        storage.setSetting("_CURRENT_SETTINGS", settingsString)
        storage.setSetting("_CURRENT_PROFILE", profileString)
        storage.setSetting("_DEFAULT_PROFILE_NAME", defaultProfileName)
        storage.setSetting("_MODIFIED_BUILTINS", composeModifiedBuiltinsString())
    }

    function composeModifiedBuiltinsString() {
        var modified = {}
        for (var i = 0; i < profilesList.count; i++) {
            var profile = profilesList.get(i)
            if (!profile.builtin) continue
            var original = builtinProfileDefaults[profile.text]
            if (original !== undefined && original !== profile.obj_string) {
                modified[profile.text] = profile.obj_string
            }
        }
        return stringify(modified)
    }

    function loadModifiedBuiltins() {
        var stored = storage.getSetting("_MODIFIED_BUILTINS")
        if (!stored) return
        var modified = JSON.parse(stored)
        for (var i = 0; i < profilesList.count; i++) {
            var profile = profilesList.get(i)
            if (profile.builtin && modified[profile.text] !== undefined) {
                profilesList.setProperty(i, "obj_string", modified[profile.text])
            }
        }
    }

    function loadSettingsString(settingsString) {
        var settings = JSON.parse(settingsString)

        showTerminalSize = settings.showTerminalSize
                !== undefined ? settings.showTerminalSize : showTerminalSize

        effectsFrameSkip = settings.effectsFrameSkip !== undefined ? settings.effectsFrameSkip : effectsFrameSkip
        windowScaling = settings.windowScaling
                !== undefined ? settings.windowScaling : windowScaling

        fontScaling = settings.fontScaling !== undefined ? settings.fontScaling : fontScaling

        showMenubar = settings.showMenubar !== undefined ? settings.showMenubar : showMenubar

        bloomQuality = settings.bloomQuality !== undefined ? settings.bloomQuality : bloomQuality
        burnInQuality = settings.burnInQuality
                !== undefined ? settings.burnInQuality : burnInQuality

        useCustomCommand = settings.useCustomCommand
                !== undefined ? settings.useCustomCommand : useCustomCommand
        customCommand = settings.customCommand
                !== undefined ? settings.customCommand : customCommand

        editorCommand = settings.editorCommand
                !== undefined ? settings.editorCommand : editorCommand
        remoteEditorCommand = settings.remoteEditorCommand
                !== undefined ? settings.remoteEditorCommand : remoteEditorCommand

        autoRestoreSessions = settings.autoRestoreSessions
                !== undefined ? settings.autoRestoreSessions : autoRestoreSessions
        confirmNoteDeletion = settings.confirmNoteDeletion
                !== undefined ? settings.confirmNoteDeletion : confirmNoteDeletion
        // Only a real boolean: anything else keeps the lock on.
        if (typeof settings.lockRemotePanes === "boolean")
            lockRemotePanes = settings.lockRemotePanes

        attentionChars = settings.attentionChars !== undefined ? settings.attentionChars : attentionChars

        autoAnswerPermissions = settings.autoAnswerPermissions !== undefined ? settings.autoAnswerPermissions : autoAnswerPermissions
        autoAnswerClaudeTrust = settings.autoAnswerClaudeTrust !== undefined ? settings.autoAnswerClaudeTrust : autoAnswerClaudeTrust
        aiMayAnswerPrompts = settings.aiMayAnswerPrompts !== undefined ? settings.aiMayAnswerPrompts : aiMayAnswerPrompts
        aiNudges = settings.aiNudges !== undefined ? settings.aiNudges : aiNudges
        aiQuietNotice = settings.aiQuietNotice !== undefined ? settings.aiQuietNotice : aiQuietNotice
        aiQuietNoticeSeconds = settings.aiQuietNoticeSeconds !== undefined
                ? Utils.clamp(Math.round(settings.aiQuietNoticeSeconds), 15, 600) : aiQuietNoticeSeconds
        orchestratorPaneLimit = settings.orchestratorPaneLimit !== undefined
                ? Utils.clamp(Math.round(settings.orchestratorPaneLimit), 0, orchestratorPaneLimitMax) : orchestratorPaneLimit
        orchestratorRules = Orchestrator.valid(settings.orchestratorRules)
        aiToolsSetupOffered = settings.aiToolsSetupOffered !== undefined ? settings.aiToolsSetupOffered : aiToolsSetupOffered
        aiClaudeToolsAllowed = settings.aiClaudeToolsAllowed !== undefined ? settings.aiClaudeToolsAllowed : aiClaudeToolsAllowed
        aiClaudeUsageShown = settings.aiClaudeUsageShown !== undefined ? settings.aiClaudeUsageShown : aiClaudeUsageShown
        aiAnswerRules = _mergeAiAnswerRules(settings.aiAnswerRules, settings.aiAnswerRulesOffered)
        // After the rows: its change handler sends them.
        autoAnswerMcp = settings.autoAnswerMcp !== undefined ? settings.autoAnswerMcp : autoAnswerMcp
        aiAnswerAutomatically = settings.aiAnswerAutomatically !== undefined ? settings.aiAnswerAutomatically : aiAnswerAutomatically
        aiMaySendToTabs = settings.aiMaySendToTabs !== undefined ? settings.aiMaySendToTabs : aiMaySendToTabs
        aiMayCloseTabs = settings.aiMayCloseTabs !== undefined ? settings.aiMayCloseTabs : aiMayCloseTabs
        aiMayCloseAnyTab = settings.aiMayCloseAnyTab !== undefined ? settings.aiMayCloseAnyTab : aiMayCloseAnyTab
        aiAllowOutsideTools = settings.aiAllowOutsideTools !== undefined ? settings.aiAllowOutsideTools : aiAllowOutsideTools
        aiMayChangeProfiles = settings.aiMayChangeProfiles !== undefined ? settings.aiMayChangeProfiles : aiMayChangeProfiles
        aiMayRenameAny = settings.aiMayRenameAny !== undefined ? settings.aiMayRenameAny : aiMayRenameAny
        aiMaySetAudioInput = settings.aiMaySetAudioInput !== undefined ? settings.aiMaySetAudioInput : aiMaySetAudioInput

        scrollSpeed = settings.scrollSpeed !== undefined ? settings.scrollSpeed : scrollSpeed
        if (settings.minimumColumns >= 0 && settings.minimumColumns <= maximumMinimumColumns)
            minimumColumns = settings.minimumColumns
        unfocusedPaneDim = settings.unfocusedPaneDim !== undefined ? settings.unfocusedPaneDim : unfocusedPaneDim
        paneHeadersShown = settings.paneHeadersShown !== undefined ? settings.paneHeadersShown : paneHeadersShown
        if (repliesLooks.indexOf(settings.repliesLook) >= 0)
            repliesLook = settings.repliesLook
        repliesAtStart = settings.repliesAtStart === true
        mutePrintingSounds = settings.mutePrintingSounds === true
        mutePromptSounds = settings.mutePromptSounds === true
        soundsFromUnfocusedPanes = settings.soundsFromUnfocusedPanes === true
        if (typeof settings.repliesTextSize === "number" && isFinite(settings.repliesTextSize))
            repliesTextSize = Utils.clamp(settings.repliesTextSize, smallestRepliesTextSize, largestRepliesTextSize)
        chatFrameSize = settings.chatFrameSize !== undefined ? settings.chatFrameSize : chatFrameSize
        chatFrameTopBottom = settings.chatFrameTopBottom !== undefined ? settings.chatFrameTopBottom : chatFrameTopBottom
        chatFrameColor = settings.chatFrameColor !== undefined ? settings.chatFrameColor : chatFrameColor
        chatFrameShininess = settings.chatFrameShininess !== undefined ? settings.chatFrameShininess : chatFrameShininess
        chatFrameSolid = settings.chatFrameSolid !== undefined ? settings.chatFrameSolid : chatFrameSolid
        chatFrameFlat = settings.chatFrameFlat !== undefined ? settings.chatFrameFlat : chatFrameFlat
        if (typeof settings.chatFrameRadius === "number" && isFinite(settings.chatFrameRadius))
            chatFrameRadius = Utils.clamp(settings.chatFrameRadius, 0, 1)
        if (settings.browserLastPort > 0 && settings.browserLastPort <= 65535)
            browserLastPort = settings.browserLastPort
        if (typeof settings.simulatorLastDevice === "string")
            simulatorLastDevice = settings.simulatorLastDevice
        if (typeof settings.androidLastDevice === "string")
            androidLastDevice = settings.androidLastDevice
        if (settings.androidAudioInputs && typeof settings.androidAudioInputs === "object"
                && !Array.isArray(settings.androidAudioInputs)) {
            var heardInputs = {}
            for (var heardAvd in settings.androidAudioInputs) {
                var heardUid = settings.androidAudioInputs[heardAvd]
                if (typeof heardUid === "string" && heardUid !== "") heardInputs[heardAvd] = heardUid
            }
            androidAudioInputs = heardInputs
        }
        if (["auto", "dark", "light"].indexOf(settings.simulatorPaneTheme) !== -1)
            simulatorPaneTheme = settings.simulatorPaneTheme
        if (simulatorIdleShutdownSteps.indexOf(settings.simulatorIdleShutdownMinutes) !== -1)
            simulatorIdleShutdownMinutes = settings.simulatorIdleShutdownMinutes
        simulatorFrameSize = settings.simulatorFrameSize !== undefined ? settings.simulatorFrameSize : simulatorFrameSize
        simulatorFrameTopBottom = settings.simulatorFrameTopBottom !== undefined ? settings.simulatorFrameTopBottom : simulatorFrameTopBottom
        simulatorFrameColor = settings.simulatorFrameColor !== undefined ? settings.simulatorFrameColor : simulatorFrameColor
        simulatorFrameShininess = settings.simulatorFrameShininess !== undefined ? settings.simulatorFrameShininess : simulatorFrameShininess
        simulatorFrameSolid = settings.simulatorFrameSolid !== undefined ? settings.simulatorFrameSolid : simulatorFrameSolid
        simulatorFrameFlat = settings.simulatorFrameFlat !== undefined ? settings.simulatorFrameFlat : simulatorFrameFlat
        if (typeof settings.simulatorFrameRadius === "number" && isFinite(settings.simulatorFrameRadius))
            simulatorFrameRadius = Utils.clamp(settings.simulatorFrameRadius, 0, 1)
        if (typeof settings.speechVoice === "string")
            speechVoice = settings.speechVoice
        if (typeof settings.speechRate === "number" && isFinite(settings.speechRate))
            speechRate = Utils.clamp(settings.speechRate, 0, 1)
        if (typeof settings.speechPitch === "number" && isFinite(settings.speechPitch))
            speechPitch = Utils.clamp(settings.speechPitch, 0.5, 2)
        if (typeof settings.speechVolume === "number" && isFinite(settings.speechVolume))
            speechVolume = Utils.clamp(settings.speechVolume, 0, 1)
        if (typeof settings.speechPauseSeconds === "number" && isFinite(settings.speechPauseSeconds))
            speechPauseSeconds = Utils.clamp(settings.speechPauseSeconds, 0, 5)
        if (typeof settings.speechMatchLanguage === "boolean")
            speechMatchLanguage = settings.speechMatchLanguage
        if (typeof settings.speechSkipCodeBlocks === "boolean")
            speechSkipCodeBlocks = settings.speechSkipCodeBlocks
        if (typeof settings.speechShortenLinks === "boolean")
            speechShortenLinks = settings.speechShortenLinks
        if (typeof settings.speechDictationLocale === "string")
            speechDictationLocale = settings.speechDictationLocale
        if (typeof settings.speechAllowServerDictation === "boolean")
            speechAllowServerDictation = settings.speechAllowServerDictation
        browserBlockAds =settings.browserBlockAds !== undefined ? settings.browserBlockAds : browserBlockAds
        browserOpensLinks = settings.browserOpensLinks !== undefined ? settings.browserOpensLinks : browserOpensLinks
        filePaneOpensFiles = settings.filePaneOpensFiles !== undefined ? settings.filePaneOpensFiles : filePaneOpensFiles
        fileFrameSize = settings.fileFrameSize !== undefined ? settings.fileFrameSize : fileFrameSize
        fileFrameTopBottom = settings.fileFrameTopBottom !== undefined ? settings.fileFrameTopBottom : fileFrameTopBottom
        fileFrameColor = settings.fileFrameColor !== undefined ? settings.fileFrameColor : fileFrameColor
        fileFrameShininess = settings.fileFrameShininess !== undefined ? settings.fileFrameShininess : fileFrameShininess
        fileFrameSolid = settings.fileFrameSolid !== undefined ? settings.fileFrameSolid : fileFrameSolid
        fileFrameFlat = settings.fileFrameFlat !== undefined ? settings.fileFrameFlat : fileFrameFlat
        if (typeof settings.fileFrameRadius === "number" && isFinite(settings.fileFrameRadius))
            fileFrameRadius = Utils.clamp(settings.fileFrameRadius, 0, 1)
        // Strings only: FilePaneView takes an unknown theme or background
        // as "profile".
        var heardColors = function(saved) {
            var out = {}
            if (saved && typeof saved === "object" && !Array.isArray(saved))
                for (var group in saved)
                    if (typeof saved[group] === "string" && saved[group] !== "") out[group] = saved[group]
            return out
        }
        if (settings.fileGroupThemes !== undefined) fileGroupThemes = heardColors(settings.fileGroupThemes)
        if (settings.fileGroupBackgrounds !== undefined) fileGroupBackgrounds = heardColors(settings.fileGroupBackgrounds)
        if (settings.fileGroupCustomBackgrounds !== undefined)
            fileGroupCustomBackgrounds = heardColors(settings.fileGroupCustomBackgrounds)
        webFrameSize = settings.webFrameSize !== undefined ? settings.webFrameSize : webFrameSize
        webFrameTopBottom = settings.webFrameTopBottom !== undefined ? settings.webFrameTopBottom : webFrameTopBottom
        webFrameColor = settings.webFrameColor !== undefined ? settings.webFrameColor : webFrameColor
        webFrameShininess = settings.webFrameShininess !== undefined ? settings.webFrameShininess : webFrameShininess
        webFrameSolid = settings.webFrameSolid !== undefined ? settings.webFrameSolid : webFrameSolid
        webFrameFlat = settings.webFrameFlat !== undefined ? settings.webFrameFlat : webFrameFlat
        if (typeof settings.webFrameRadius === "number" && isFinite(settings.webFrameRadius))
            webFrameRadius = Utils.clamp(settings.webFrameRadius, 0, 1)
        if (["auto", "dark", "light"].indexOf(settings.webToolbarTheme) !== -1)
            webToolbarTheme = settings.webToolbarTheme
        if (typeof settings.webHomePage === "string" && Utils.browserHomePageValid(settings.webHomePage))
            webHomePage = Utils.browserUrl(settings.webHomePage)
        if (webZoomLevels.indexOf(settings.webDefaultZoom) !== -1)
            webDefaultZoom = settings.webDefaultZoom
        if (Utils.searchEngines.hasOwnProperty(settings.webSearchEngine))
            webSearchEngine = settings.webSearchEngine
        webPrivate = settings.webPrivate !== undefined ? settings.webPrivate : webPrivate
        sidebarShown = settings.sidebarShown !== undefined ? settings.sidebarShown : sidebarShown
        sidebarWidth = settings.sidebarWidth !== undefined ? settings.sidebarWidth : sidebarWidth
        tabBarWithSidebar = settings.tabBarWithSidebar !== undefined ? settings.tabBarWithSidebar : tabBarWithSidebar
        sidebarColor = settings.sidebarColor !== undefined ? settings.sidebarColor : sidebarColor
        sidebarOpacity = settings.sidebarOpacity !== undefined ? settings.sidebarOpacity : sidebarOpacity
        sidebarUseProfileColors = settings.sidebarUseProfileColors !== undefined ? settings.sidebarUseProfileColors : sidebarUseProfileColors
        sidebarCardColor = settings.sidebarCardColor !== undefined ? settings.sidebarCardColor : sidebarCardColor
        sidebarCardBorderColor = settings.sidebarCardBorderColor !== undefined ? settings.sidebarCardBorderColor : sidebarCardBorderColor
        sidebarCardSelectedBorderColor = settings.sidebarCardSelectedBorderColor !== undefined ? settings.sidebarCardSelectedBorderColor : sidebarCardSelectedBorderColor
        sidebarSelectionStrength = settings.sidebarSelectionStrength !== undefined ? settings.sidebarSelectionStrength : sidebarSelectionStrength
        sidebarUnselectedTextOpacity = settings.sidebarUnselectedTextOpacity !== undefined ? settings.sidebarUnselectedTextOpacity : sidebarUnselectedTextOpacity
        sidebarSelectedBorderWidth = settings.sidebarSelectedBorderWidth !== undefined ? settings.sidebarSelectedBorderWidth : sidebarSelectedBorderWidth
        sidebarCardTitleColor = settings.sidebarCardTitleColor !== undefined ? settings.sidebarCardTitleColor : sidebarCardTitleColor
        sidebarCardTextColor = settings.sidebarCardTextColor !== undefined ? settings.sidebarCardTextColor : sidebarCardTextColor
        sidebarCardSelectedColor = settings.sidebarCardSelectedColor !== undefined ? settings.sidebarCardSelectedColor : sidebarCardSelectedColor
        sidebarPaneCardColor = settings.sidebarPaneCardColor !== undefined ? settings.sidebarPaneCardColor : sidebarPaneCardColor
        sidebarGroupColor = settings.sidebarGroupColor !== undefined ? settings.sidebarGroupColor : sidebarGroupColor
        sidebarGroupSelectedColor = settings.sidebarGroupSelectedColor !== undefined ? settings.sidebarGroupSelectedColor : sidebarGroupSelectedColor
        sidebarGroupBorderColor = settings.sidebarGroupBorderColor !== undefined ? settings.sidebarGroupBorderColor : sidebarGroupBorderColor
        sidebarGroupSelectedBorderColor = settings.sidebarGroupSelectedBorderColor !== undefined ? settings.sidebarGroupSelectedBorderColor : sidebarGroupSelectedBorderColor
        sidebarGroupSelectedBorderProfile = settings.sidebarGroupSelectedBorderProfile !== undefined ? settings.sidebarGroupSelectedBorderProfile : sidebarGroupSelectedBorderProfile
        sidebarShowSessionIcons = settings.sidebarShowSessionIcons !== undefined ? settings.sidebarShowSessionIcons : sidebarShowSessionIcons
        sidebarFrameSize = settings.sidebarFrameSize !== undefined ? settings.sidebarFrameSize : sidebarFrameSize
        sidebarFrameTopBottom = settings.sidebarFrameTopBottom !== undefined ? settings.sidebarFrameTopBottom : sidebarFrameTopBottom
        sidebarFrameColor = settings.sidebarFrameColor !== undefined ? settings.sidebarFrameColor : sidebarFrameColor
        sidebarFrameShininess = settings.sidebarFrameShininess !== undefined ? settings.sidebarFrameShininess : sidebarFrameShininess
        sidebarFrameSolid = settings.sidebarFrameSolid !== undefined ? settings.sidebarFrameSolid : sidebarFrameSolid
        sidebarFrameFlat = settings.sidebarFrameFlat !== undefined ? settings.sidebarFrameFlat : sidebarFrameFlat
        if (typeof settings.sidebarFrameRadius === "number" && isFinite(settings.sidebarFrameRadius))
            sidebarFrameRadius = Utils.clamp(settings.sidebarFrameRadius, 0, 1)
        translucentWhenInactive = settings.translucentWhenInactive !== undefined ? settings.translucentWhenInactive : translucentWhenInactive
        inactiveTerminalOpacity = settings.inactiveTerminalOpacity !== undefined ? settings.inactiveTerminalOpacity : inactiveTerminalOpacity

        // Merge rather than overwrite. A stored list would otherwise win forever,
        // so a trigger phrase shipped in a later release would silently never
        // appear for anyone who already has settings on disk. The user's own
        // text/enabled/order win for ids they already have; genuinely new
        // built-ins are appended with their defaults.
        autoAnswerPhrases = _mergeAutoAnswerPhrases(settings.autoAnswerPhrases)
    }

    function loadProfileString(profileString) {
        var settings = JSON.parse(profileString)

        _backgroundColor = settings.backgroundColor
                !== undefined ? settings.backgroundColor : _backgroundColor
        _fontColor = settings.fontColor !== undefined ? settings.fontColor : _fontColor
        terminalColorScheme = settings.terminalColorScheme !== undefined ? settings.terminalColorScheme : "cool-retro-term"
        preserveAnsiColors = settings.preserveAnsiColors !== undefined ? settings.preserveAnsiColors : false

        horizontalSync = settings.horizontalSync
                !== undefined ? settings.horizontalSync : horizontalSync
        flickering = settings.flickering !== undefined ? settings.flickering : flickering
        staticNoise = settings.staticNoise !== undefined ? settings.staticNoise : staticNoise
        chromaColor = settings.chromaColor !== undefined ? settings.chromaColor : chromaColor
        saturationColor = settings.saturationColor
                !== undefined ? settings.saturationColor : saturationColor
        screenCurvature = settings.screenCurvature
                !== undefined ? settings.screenCurvature : screenCurvature
        glowingLine = settings.glowingLine !== undefined ? settings.glowingLine : glowingLine

        burnIn = settings.burnIn !== undefined ? settings.burnIn : burnIn
        bloom = settings.bloom !== undefined ? settings.bloom : bloom

        rasterization = settings.rasterization
                !== undefined ? settings.rasterization : rasterization

        jitter = settings.jitter !== undefined ? settings.jitter : jitter

        rgbShift = settings.rgbShift !== undefined ? settings.rgbShift : rgbShift

        ambientLight = settings.ambientLight !== undefined ? settings.ambientLight : ambientLight
        contrast = settings.contrast !== undefined ? settings.contrast : contrast
        brightness = settings.brightness !== undefined ? settings.brightness : brightness
        highImpedance = settings.highImpedance !== undefined ? settings.highImpedance : highImpedance
        windowOpacity = settings.windowOpacity
                !== undefined ? settings.windowOpacity : windowOpacity

        // Set fontSource before fontName to ensure the filtered font list is correct
        fontSource = settings.fontSource !== undefined ? settings.fontSource : fontSource
        fontName = settings.fontName !== undefined ? settings.fontName : fontName
        fontWidth = settings.fontWidth !== undefined ? settings.fontWidth : fontWidth
        lineSpacing = settings.lineSpacing !== undefined ? settings.lineSpacing : lineSpacing

        _margin = settings.margin !== undefined ? settings.margin : _margin
        _frameSize = settings.frameSize !== undefined ? settings.frameSize : _frameSize
        _frameTopBottom = settings.frameTopBottom !== undefined ? settings.frameTopBottom : 1.0
        _screenRadius = settings.screenRadius !== undefined ? settings.screenRadius : _screenRadius
        _frameColor = settings.frameColor !== undefined ? settings.frameColor : _frameColor
        _frameShininess = settings.frameShininess !== undefined ? settings.frameShininess : _frameShininess
        solidFrameColor = settings.solidFrameColor !== undefined ? settings.solidFrameColor : false
        flatFrame = settings.flatFrame !== undefined ? settings.flatFrame : false
        paneHeaderTitleColor = settings.paneHeaderTitleColor !== undefined ? settings.paneHeaderTitleColor : ""
        paneHeaderTitleSpace = settings.paneHeaderTitleSpace !== undefined ? settings.paneHeaderTitleSpace : -1

        blinkingCursor = settings.blinkingCursor !== undefined ? settings.blinkingCursor : blinkingCursor
        cursorShape = settings.cursorShape !== undefined ? settings.cursorShape : 0
        cursorCharacter = settings.cursorCharacter !== undefined ? settings.cursorCharacter : ""

        fontScaling = settings.fontScaling !== undefined ? settings.fontScaling : fontScaling
        useCustomCommand = settings.useCustomCommand !== undefined ? settings.useCustomCommand : useCustomCommand
        customCommand = settings.customCommand !== undefined ? settings.customCommand : customCommand
        editorCommand = settings.editorCommand !== undefined ? settings.editorCommand : editorCommand
        remoteEditorCommand = settings.remoteEditorCommand !== undefined ? settings.remoteEditorCommand : remoteEditorCommand
        promptCharacters = settings.promptCharacters !== undefined ? settings.promptCharacters : promptCharacters
        var chat = ProfileTools.chatOf(settings)
        for (var key in chat) appSettings[key] = chat[key]

        profileChanged()
        _profileSnapshot = composeProfileString()
    }

    function sendProfileList() {
        _profileListVersion++
        var list = []
        for (var i = 0; i < profilesList.count; i++) {
            var entry = profilesList.get(i)
            list.push({ "name": entry.text, "separator": (entry.obj_string === "") })
        }
        sessionManager.sendProfileList(list, _profileListVersion)
    }

    // Union of the stored list with the current built-ins, keyed by id. Stored
    // entries keep their text, enabled state and order; unseen built-ins are
    // appended. Passing undefined (no stored value) yields the defaults.
    // The stored list wins for the rows it has, in its order. A built-in row is
    // appended only if this installation has never been offered it (`offered`,
    // the ids saved as aiAnswerRulesOffered) -- so a row shipped in a later
    // release turns up, and a row the person removed stays removed.
    function _mergeAiAnswerRules(stored, offered) {
        var defaults = sessionManager.tabAnswerDefaultRules()
        if (stored === undefined || stored === null)
            return defaults
        var merged = []
        var seen = ({})
        // How far over the list each shipped row's question may sit is read off
        // that program's screen, not off the stored list: a release that learns
        // better must reach everyone, and a row the person writes is a plain one.
        var apart = ({})
        for (var a = 0; a < defaults.length; a++)
            apart[defaults[a].id] = defaults[a].setApart === true
        for (var o = 0; offered && o < offered.length; o++)
            seen[offered[o]] = true
        for (var i = 0; i < stored.length; i++) {
            var row = stored[i]
            if (!row || !row.id) continue
            merged.push({ "id": row.id,
                          "question": row.question !== undefined ? row.question : "",
                          "answer": row.answer !== undefined ? row.answer : "",
                          "enabled": row.enabled === true,
                          "setApart": apart[row.id] === true })
            seen[row.id] = true
        }
        for (var d = 0; d < defaults.length; d++)
            if (!seen[defaults[d].id])
                merged.push(defaults[d])
        return merged
    }

    function _aiAnswerRuleIdsOffered() {
        var defaults = sessionManager.tabAnswerDefaultRules()
        var ids = []
        for (var d = 0; d < defaults.length; d++)
            ids.push(defaults[d].id)
        return ids
    }

    // A phrase's id names the AI program it is for by its prefix ("codex.tool";
    // AiCatalog). A list saved before the prefixes existed holds bare ids
    // ("proceed", "user.1700000000"), and every phrase of that time was Claude
    // Code's: such an id becomes "claude.<id>" here, once, and is saved so.
    function _mergeAutoAnswerPhrases(stored) {
        var defaults = sessionManager.autoAnswerDefaultPhrases()
        if (stored === undefined || stored === null || !stored.length)
            return defaults
        var merged = []
        var seen = ({})
        var apart = _shippedPhraseSetApart(defaults)
        for (var i = 0; i < stored.length; i++) {
            var row = stored[i]
            if (!row || !row.id) continue
            var id = AiCatalog.aiOf(row.id) ? row.id : "claude." + row.id
            merged.push({ "id": id,
                          "text": row.text !== undefined ? row.text : "",
                          "enabled": row.enabled === true,
                          "setApart": _phraseSetApart(apart, id, row) })
            seen[id] = true
        }
        for (var d = 0; d < defaults.length; d++)
            if (!seen[defaults[d].id])
                merged.push(defaults[d])
        return merged
    }

    // Whether each shipped phrase's question may sit one paragraph above the
    // options (setApart), by id. As for the rules, it is read off that
    // program's screen, not off the stored list: a release that learns better
    // must reach everyone, and a phrase the person writes is a plain one
    // unless its row says otherwise.
    function _shippedPhraseSetApart(defaults) {
        var apart = ({})
        for (var a = 0; a < defaults.length; a++)
            apart[defaults[a].id] = defaults[a].setApart === true
        return apart
    }
    function _phraseSetApart(apart, id, row) {
        return apart[id] !== undefined ? apart[id] : row.setApart === true
    }

    // Push the phrases into the IN-PROCESS matcher. Its variant table is a
    // process-global static, so this runs once per app -- at startup and on each
    // edit -- never per session. The list never reaches the daemon (which has its
    // own detect-only recognizer), so there is no daemonReconnected re-push.
    // Each row goes with its setApart as the shipped table has it, so that an
    // edit that rebuilt the rows without the field changes nothing there.
    function pushAutoAnswerPhrases() {
        var list = autoAnswerPhrases || []
        var apart = _shippedPhraseSetApart(sessionManager.autoAnswerDefaultPhrases())
        var out = []
        for (var i = 0; i < list.length; i++) {
            var row = list[i]
            if (!row || !row.id) continue
            out.push({ "id": row.id, "text": row.text, "enabled": row.enabled === true,
                       "setApart": _phraseSetApart(apart, row.id, row) })
        }
        sessionManager.setAutoAnswerPhrases(out)
    }

    // Ids whose settings checkbox is ON. Seeds each NEW session's enabled set.
    // Push the phrase list OUTWARD to remote clients. Distinct from
    // pushAutoAnswerPhrases(), which configures the in-process matcher: this one
    // is about what a REMOTE can see, and is a no-op when the daemon lacks
    // CAP_AUTO_ANSWER_PHRASES.
    function sendAutoAnswerPhrases() {
        _autoAnswerPhraseListVersion++
        sessionManager.sendAutoAnswerPhrases(autoAnswerPhrases, _autoAnswerPhraseListVersion)
    }

    function autoAnswerEnabledPhraseIds() {
        var ids = []
        var list = autoAnswerPhrases || []
        for (var i = 0; i < list.length; i++)
            if (list[i].enabled === true && list[i].id)
                ids.push(list[i].id)
        return ids
    }

    function storeCustomProfiles() {
        storage.setSetting("_CUSTOM_PROFILES", composeCustomProfilesString())
        Qt.callLater(sendProfileList)
    }

    function loadCustomProfiles() {
        var customProfileString = storage.getSetting("_CUSTOM_PROFILES")
        if (customProfileString === undefined)
            customProfileString = "[]"
        loadCustomProfilesString(customProfileString)
    }

    function loadCustomProfilesString(customProfilesString) {
        var customProfiles = JSON.parse(customProfilesString)
        if (customProfiles.length > 0) {
            profilesList.append({"text": "----Custom", "obj_string": "", "builtin": false})
        }
        for (var i = 0; i < customProfiles.length; i++) {
            profilesList.append(customProfiles[i])
        }
    }

    function composeCustomProfilesString() {
        var customProfiles = []
        for (var i = 0; i < profilesList.count; i++) {
            var profile = profilesList.get(i)
            if (profile.builtin || profile.obj_string === "") // skip built-in and separator entries
                continue
            customProfiles.push({
                                    "text": profile.text,
                                    "obj_string": profile.obj_string,
                                    "builtin": false
                                })
        }
        return stringify(customProfiles)
    }

    function loadProfile(index) {
        var profile = profilesList.get(index)
        currentProfileIndex = index
        loadProfileString(profile.obj_string)
    }

    function setDefaultProfile(index) {
        defaultProfileName = profilesList.get(index).text
        storage.setSetting("_DEFAULT_PROFILE_NAME", defaultProfileName)
    }

    // A profile was removed from row `index` (removeCustomProfile).
    signal profileRemoved(int index)

    /// What keeps profile `index` from being removed: the windows, tabs and
    /// panes of every window that chose it, and whether it is the default
    /// (ProfileTools.profileUses). Settings' Remove and the AI tool both ask.
    function profileUses(index) {
        return ProfileTools.profileUses(appRoot.profileHolders(), index,
                                        profilesList.get(index).text === defaultProfileName)
    }

    /// Why profile `index` cannot be removed now, or null when it can
    /// (ProfileTools.removalProblem): it is no custom profile, a session
    /// restore waits or runs, or something uses it (profileUses).
    function profileRemovalProblem(index) {
        var row = index >= 0 && index < profilesList.count ? profilesList.get(index) : null
        return ProfileTools.removalProblem(row, row ? profileUses(index) : null, appRoot.restoreWaiting())
    }

    /// Removes custom profile `index` unless profileRemovalProblem says it
    /// cannot be. Every stored profile index after it moves down one, in every
    /// window, tab and pane, so each still names the profile it named. Returns
    /// null once removed, else why not, with nothing changed.
    function removeCustomProfile(index) {
        var problem = profileRemovalProblem(index)
        if (problem) return problem
        profilesList.remove(index)
        // First, so paired devices get the new list before the moved indices.
        storeCustomProfiles()
        appRoot.remapProfileIndices(index)
        currentProfileIndex = ProfileTools.indexAfterRemoval(currentProfileIndex, index)
        // The saved layout names each tab's profile by row: saved now, with
        // the moved rows, so a relaunch before the next save restores each
        // tab with its own profile.
        appRoot.saveSessionState()
        profileRemoved(index)
        return null
    }

    /// Saves `profileString` as profile `index`, as Settings' Update does.
    function updateProfileString(index, profileString) {
        profilesList.setProperty(index, "obj_string", profileString)
        storeCustomProfiles()
        storage.setSetting("_MODIFIED_BUILTINS", composeModifiedBuiltinsString())
    }

    /// Saves the settings as they are now to the profile in use, as Settings'
    /// Update and Save to Profile do; they are its own again, not changed.
    function saveToCurrentProfile() {
        if (currentProfileIndex < 0) return
        var s = composeProfileString()
        updateProfileString(currentProfileIndex, s)
        _profileSnapshot = s
    }

    /// Renames custom profile `index`; the default follows it. Tabs keep it:
    /// they hold its index.
    function renameProfile(index, newName) {
        var wasDefault = profilesList.get(index).text === defaultProfileName
        profilesList.setProperty(index, "text", newName)
        storeCustomProfiles()
        if (wasDefault) setDefaultProfile(index)
    }

    function isBuiltinProfileModified(index) {
        var profile = profilesList.get(index)
        if (!profile.builtin) return false
        var original = builtinProfileDefaults[profile.text]
        return original !== undefined && original !== profile.obj_string
    }

    function resetBuiltinProfile(index) {
        var profile = profilesList.get(index)
        if (!profile.builtin) return
        var original = builtinProfileDefaults[profile.text]
        if (original !== undefined) {
            profilesList.setProperty(index, "obj_string", original)
            storage.setSetting("_MODIFIED_BUILTINS", composeModifiedBuiltinsString())
        }
    }

    function appendCustomProfile(name, profileString) {
        // Add separator before first custom profile
        var hasCustom = false
        for (var i = 0; i < profilesList.count; i++) {
            if (!profilesList.get(i).builtin) { hasCustom = true; break }
        }
        if (!hasCustom) {
            profilesList.append({"text": "----Custom", "obj_string": "", "builtin": false})
        }
        profilesList.append({
                                "text": name,
                                "obj_string": profileString,
                                "builtin": false
                            })
        Qt.callLater(sendProfileList)
    }

    // PROFILES ///////////////////////////////////////////////////////////////
    property ListModel profilesList: ListModel {
        ListElement {
            text: "CRT Plus"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#000000",
                "bloom": 1,
                "brightness": 0.5,
                "burnIn": 0.3,
                "chromaColor": 0,
                "contrast": 0.8,
                "flickering": 0,
                "fontColor": "#0ccc68",
                "fontName": "DEPARTURE_MONO_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 0,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#d4d4d4",
                "frameShininess": 0,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 0.8,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Cupertino Color"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#212734",
                "bloom": 0,
                "brightness": 0.5,
                "burnIn": 0,
                "chromaColor": 0,
                "contrast": 1,
                "flickering": 0,
                "fontColor": "#e6e6e6",
                "fontName": "Menlo",
                "fontSource": 1,
                "fontWidth": 1,
                "lineSpacing": 0,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 4,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "terminalColorScheme": "CupertinoColor",
                "preserveAnsiColors": true,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0.4,
                "frameColor": "#212734",
                "frameShininess": 0,
                "solidFrameColor": true,
                "flatFrame": true,
                "highImpedance": false,
                "fontScaling": 0.8,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "256 Color VGA"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#000000",
                "bloom": 0.15,
                "brightness": 0.55,
                "burnIn": 0.1,
                "chromaColor": 1,
                "contrast": 0.85,
                "flickering": 0,
                "fontColor": "#c0c0c0",
                "fontName": "IBM_VGA_8x16",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0.5,
                "screenCurvature": 0.042,
                "screenRadius": 0.1,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.2017,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0.5776,
                "frameColor": "#ffffff",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Amber"
            obj_string: '{"backgroundColor":"#000000","fontColor":"#ff8100","flickering":0,"horizontalSync":0,"staticNoise":0,"chromaColor":0.2,"saturationColor":0.2,"screenCurvature":0,"glowingLine":0,"burnIn":0.3,"bloom":0.6,"rasterization":0,"jitter":0,"rgbShift":0,"brightness":0.5,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"TERMINESS_SCALED","fontSource":0,"fontWidth":0.9,"lineSpacing":0.1,"margin":0.3,"blinkingCursor":true,"frameSize":0,"screenRadius":0,"frameColor":"#cfcfcf","frameShininess":0,"solidFrameColor":false,"flatFrame":false,"fontScaling":0.8,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "Amstrad CPC"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#00005c",
                "bloom": 0.4,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 0,
                "contrast": 0.7,
                "flickering": 0,
                "fontColor": "#ffff54",
                "fontName": "BIGBLUE_TERMINAL_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.6486,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#6967da",
                "frameShininess": 0,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Apple ]["
            obj_string: '{"backgroundColor":"#001100","fontColor":"#4dff6b","flickering":0,"horizontalSync":0.2,"staticNoise":0,"chromaColor":0,"saturationColor":0,"screenCurvature":0.1056,"glowingLine":0,"burnIn":0.3,"bloom":0.3,"rasterization":1,"jitter":0,"rgbShift":0,"brightness":0.5,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"APPLE_II_SCALED","fontSource":0,"fontWidth":1.25,"lineSpacing":0.1,"margin":0,"blinkingCursor":true,"frameSize":0.2,"screenRadius":0.3,"frameColor":"#ffffff","frameShininess":0.8,"solidFrameColor":false,"flatFrame":false,"fontScaling":1,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "Atari 400"
            obj_string: '{"backgroundColor":"#0f1f5a","fontColor":"#8ed6ff","flickering":0,"horizontalSync":0,"staticNoise":0,"chromaColor":0,"saturationColor":0,"screenCurvature":0.1052,"glowingLine":0,"burnIn":0.2,"bloom":0.1,"rasterization":1,"jitter":0,"rgbShift":0,"brightness":0.6,"contrast":0.9,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"ATARI_400_SCALED","fontSource":0,"fontWidth":1,"lineSpacing":0.1,"margin":0.2,"blinkingCursor":false,"frameSize":0.4,"screenRadius":0.2,"frameColor":"#cccccc","frameShininess":0.3,"solidFrameColor":false,"flatFrame":false,"fontScaling":1,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "Boring"
            obj_string: '{
                "ambientLight": 0.1,
                "backgroundColor": "#000000",
                "bloom": 0.5,
                "brightness": 0.5,
                "burnIn": 0.05,
                "chromaColor": 1,
                "contrast": 0.8,
                "flickering": 0.0,
                "fontColor": "#ffffff",
                "fontName": "JETBRAINS_MONO",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.1,
                "horizontalSync": 0,
                "jitter": 0.0,
                "rasterization": 4,
                "rgbShift": 0,
                "saturationColor": 0.0,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.0,
                "windowOpacity": 1.0,
                "margin": 0.0,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#c0c0c0",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Commodore 64"
            obj_string: '{"backgroundColor":"#3b3b8f","fontColor":"#a9a7ff","flickering":0,"horizontalSync":0,"staticNoise":0,"chromaColor":0,"saturationColor":0,"screenCurvature":0,"glowingLine":0,"burnIn":0.1,"bloom":0.4,"rasterization":1,"jitter":0,"rgbShift":0,"brightness":0.6,"contrast":0.7,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"COMMODORE_64_SCALED","fontSource":0,"fontWidth":1,"lineSpacing":0.1,"margin":0.3,"blinkingCursor":true,"frameSize":1,"screenRadius":0,"frameColor":"#6967da","frameShininess":0,"solidFrameColor":true,"flatFrame":true}'
            builtin: true
        }
        ListElement {
            text: "Commodore PET"
            obj_string: '{"backgroundColor":"#000000","fontColor":"#ffffff","flickering":0.2,"horizontalSync":0.2,"staticNoise":0.2,"chromaColor":0,"saturationColor":0,"screenCurvature":0.2027,"glowingLine":0.3,"burnIn":0.4,"bloom":0.4,"rasterization":1,"jitter":0.15,"rgbShift":0,"brightness":0.5,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"COMMODORE_PET_SCALED","fontSource":0,"fontWidth":1.25,"lineSpacing":0.1,"margin":0.2,"blinkingCursor":false,"frameSize":0.5,"screenRadius":0.3,"frameColor":"#000000","frameShininess":0.6,"solidFrameColor":false,"flatFrame":false,"fontScaling":1,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "Commodore VIC-20"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#f8f8f8",
                "bloom": 0.4,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 0,
                "contrast": 0.7,
                "flickering": 0,
                "fontColor": "#4533f5",
                "fontName": "COMMODORE_64_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 1,
                "frameColor": "#b1fcfe",
                "frameShininess": 0,
                "solidFrameColor": true,
                "flatFrame": true,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Deep Blue"
            obj_string: '{"backgroundColor":"#000000","fontColor":"#7fb4ff","flickering":0,"horizontalSync":0.1,"staticNoise":0,"chromaColor":1,"saturationColor":0.2,"screenCurvature":0.1993,"glowingLine":0,"burnIn":0.3,"bloom":0.6,"rasterization":0,"jitter":0.2,"rgbShift":0,"brightness":0.5,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"BIGBLUE_TERMINAL_SCALED","fontSource":0,"fontWidth":1,"lineSpacing":0.1,"margin":0.3,"blinkingCursor":false,"frameSize":0.1,"screenRadius":0.1,"frameColor":"#ffffff","frameShininess":0.9,"solidFrameColor":false,"flatFrame":false,"fontScaling":1,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "E-Ink"
            obj_string: '{
                "ambientLight": 0.6,
                "backgroundColor": "#f2f2ec",
                "bloom": 0.0,
                "brightness": 1.0,
                "burnIn": 0.6,
                "chromaColor": 0,
                "contrast": 0.5,
                "flickering": 0.0,
                "fontColor": "#101010",
                "fontName": "HACK",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.0,
                "horizontalSync": 0.0,
                "jitter": 0.0,
                "rasterization": 4,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.0,
                "windowOpacity": 1,
                "margin": 0.1,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#cdcdcd",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Ghost Terminal"
            obj_string: '{
                "ambientLight": 0.3,
                "backgroundColor": "#0b1014",
                "bloom": 0.3,
                "brightness": 0.6,
                "burnIn": 0.2,
                "chromaColor": 0,
                "contrast": 0.5,
                "flickering": 0.0,
                "fontColor": "#a6b3c0",
                "fontName": "JETBRAINS_MONO",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.1,
                "horizontalSync": 0.0,
                "jitter": 0.0,
                "rasterization": 4,
                "rgbShift": 0.0,
                "saturationColor": 0.0,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.1,
                "windowOpacity": 0.7,
                "margin": 0.1,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#a7a7a7",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "IBM 3278 Reborn"
            obj_string: '{
                "ambientLight": 0.2,
                "backgroundColor": "#000000",
                "bloom": 0.2,
                "brightness": 0.5,
                "burnIn": 0.5,
                "chromaColor": 0,
                "contrast": 0.8,
                "flickering": 0,
                "fontColor": "#3cff7a",
                "fontName": "IBM_3278",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 4,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.0,
                "windowOpacity": 1,
                "margin": 0.1,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#ffffff",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "IBM VGA 8x16"
            obj_string: '{
                "ambientLight": 0.2,
                "backgroundColor": "#000000",
                "bloom": 0.2,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 0.5,
                "contrast": 1.0,
                "flickering": 0.1,
                "fontColor": "#c0c0c0",
                "fontName": "IBM_VGA_8x16",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.1,
                "horizontalSync": 0.0,
                "jitter": 0.0,
                "rasterization": 1,
                "rgbShift": 0.1,
                "saturationColor": 0,
                "screenCurvature": 0.3,
                "screenRadius": 0.1,
                "staticNoise": 0.0,
                "windowOpacity": 1,
                "margin": 0.2,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0.1,
                "frameColor": "#ffffff",
                "frameShininess": 0.3,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Monochrome Green"
            obj_string: '{
                "ambientLight": 0.3,
                "backgroundColor": "#000000",
                "bloom": 0.5,
                "brightness": 0.5,
                "burnIn": 0.3,
                "chromaColor": 0.0,
                "contrast": 0.8,
                "flickering": 0.1,
                "fontColor": "#0ccc68",
                "fontName": "DEPARTURE_MONO_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.2,
                "horizontalSync": 0.1,
                "jitter": 0.2,
                "rasterization": 0,
                "rgbShift": 0,
                "saturationColor": 0.0,
                "screenCurvature": 0.3,
                "screenRadius": 0.2,
                "staticNoise": 0.1,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0.1,
                "frameColor": "#d4d4d4",
                "frameShininess": 0.1,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Mother Ship 6000"
            obj_string: '{
                "ambientLight": 0.15,
                "backgroundColor": "#020c07",
                "bloom": 0.7,
                "brightness": 0.55,
                "burnIn": 0.5,
                "chromaColor": 0,
                "contrast": 0.85,
                "flickering": 0.12,
                "fontColor": "#7dffb0",
                "fontName": "TERMINESS_SCALED",
                "fontSource": 0,
                "fontWidth": 1.15,
                "lineSpacing": 0.2,
                "glowingLine": 0.2,
                "horizontalSync": 0.08,
                "jitter": 0.15,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0.25,
                "screenRadius": 0.35,
                "staticNoise": 0.12,
                "windowOpacity": 1,
                "margin": 0.5,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0.4,
                "frameColor": "#cfc8b4",
                "frameShininess": 0.15,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "slowPrinting": true,
                "slowPrintingSpeed": 60,
                "slowPrintingLongest": 6,
                "printingSound": true,
                "printingSoundVolume": 0.7,
                "printingSoundName": "computer",
                "promptSound": "buzz",
                "thinkingMessages": "MOTHER IS THINKING. STAND BY…\\nINQUIRY RECEIVED. THINKING…\\nTHINKING. CREW MAY REMAIN CALM…\\nTHINKING. DO NOT WAKE THE CREW…\\nTHINKING. PROBABLY NOT HOSTILE…",
                "compactingMessage": "COMPACTING MEMORY. STAND BY…",
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "MSX"
            obj_string: '{"backgroundColor":"#2038ec","fontColor":"#ffffff","flickering":0,"horizontalSync":0,"staticNoise":0,"chromaColor":0,"saturationColor":0,"screenCurvature":0,"glowingLine":0,"burnIn":0,"bloom":0,"rasterization":4,"jitter":0,"rgbShift":0,"brightness":0.6,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"MSX","fontSource":0,"fontWidth":0.9,"lineSpacing":0.1,"margin":0.2,"blinkingCursor":false,"cursorShape":0,"cursorCharacter":"","frameSize":0.4,"screenRadius":0.201,"frameColor":"#cccccc","frameShininess":0,"solidFrameColor":false,"flatFrame":false,"fontScaling":0.8,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "MSX2"
            obj_string: '{"backgroundColor":"#2038ec","fontColor":"#ffffff","flickering":0,"horizontalSync":0,"staticNoise":0,"chromaColor":0,"saturationColor":0,"screenCurvature":0,"glowingLine":0,"burnIn":0,"bloom":0,"rasterization":4,"jitter":0,"rgbShift":0,"brightness":0.6,"contrast":0.8,"highImpedance":false,"ambientLight":0,"windowOpacity":1,"fontName":"MSX","fontSource":0,"fontWidth":0.9,"lineSpacing":0.1,"margin":0.2,"blinkingCursor":false,"cursorShape":0,"cursorCharacter":"","frameSize":1,"screenRadius":0,"frameColor":"#268bd2","frameShininess":0,"solidFrameColor":true,"flatFrame":true,"fontScaling":0.8,"useCustomCommand":false,"customCommand":"","editorCommand":"","remoteEditorCommand":"","promptCharacters":"$, #, %, >"}'
            builtin: true
        }
        ListElement {
            text: "Neon Cyan"
            obj_string: '{
                "ambientLight": 0.1,
                "backgroundColor": "#001018",
                "bloom": 0.6,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 1,
                "contrast": 0.9,
                "flickering": 0.1,
                "fontColor": "#52f7ff",
                "fontName": "IOSEVKA",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.2,
                "horizontalSync": 0.0,
                "jitter": 0.1,
                "rasterization": 4,
                "rgbShift": 0.0,
                "saturationColor": 0.6,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.1,
                "windowOpacity": 0.8,
                "margin": 0.1,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#c3c3c3",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Plasma"
            obj_string: '{
                "ambientLight": 0.1,
                "backgroundColor": "#070014",
                "bloom": 0.7,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 1,
                "contrast": 0.8,
                "flickering": 0.1,
                "fontColor": "#ff9bd6",
                "fontName": "FIRA_CODE",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0.2,
                "horizontalSync": 0.0,
                "jitter": 0.1,
                "rasterization": 4,
                "rgbShift": 0.1,
                "saturationColor": 0.8,
                "screenCurvature": 0,
                "screenRadius": 0.0,
                "staticNoise": 0.1,
                "windowOpacity": 1.0,
                "margin": 0.1,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 0,
                "frameColor": "#d0d0d0",
                "frameShininess": 0.2,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Sharp X1"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#000000",
                "bloom": 0.4,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 0,
                "contrast": 0.7,
                "flickering": 0,
                "fontColor": "#ffffff",
                "fontName": "COZETTE_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 1,
                "frameColor": "#000000",
                "frameShininess": 0,
                "solidFrameColor": true,
                "flatFrame": true,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "Tandy TRS-80"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#75fb4c",
                "bloom": 0.4,
                "brightness": 0.6,
                "burnIn": 0.1,
                "chromaColor": 0,
                "contrast": 0.7,
                "flickering": 0,
                "fontColor": "#1b450e",
                "fontName": "DEPARTURE_MONO_SCALED",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 1,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": true,
                "cursorShape": 0,
                "cursorCharacter": "",
                "frameSize": 1,
                "frameColor": "#201509",
                "frameShininess": 0,
                "solidFrameColor": true,
                "flatFrame": true,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
        ListElement {
            text: "ZX81"
            obj_string: '{
                "ambientLight": 0,
                "backgroundColor": "#ffffff",
                "bloom": 0,
                "brightness": 0.7,
                "burnIn": 0,
                "chromaColor": 0,
                "contrast": 0.9,
                "flickering": 0.04,
                "fontColor": "#000000",
                "fontName": "MSX",
                "fontSource": 0,
                "fontWidth": 1,
                "lineSpacing": 0.1,
                "glowingLine": 0,
                "horizontalSync": 0,
                "jitter": 0,
                "rasterization": 4,
                "rgbShift": 0,
                "saturationColor": 0,
                "screenCurvature": 0,
                "screenRadius": 0,
                "staticNoise": 0,
                "windowOpacity": 1,
                "margin": 0.3,
                "blinkingCursor": false,
                "cursorShape": 0,
                "cursorCharacter": "K",
                "frameSize": 0,
                "frameColor": "#ffffff",
                "frameShininess": 0,
                "solidFrameColor": false,
                "flatFrame": false,
                "highImpedance": false,
                "fontScaling": 1,
                "useCustomCommand": false,
                "customCommand": "",
                "editorCommand": "",
                "remoteEditorCommand": "",
                "promptCharacters": "$, #, %, >"
            }'
            builtin: true
        }
    }

    function getProfileIndexByName(name) {
        for (var i = 0; i < profilesList.count; i++) {
            if (profilesList.get(i).text === name)
                return i
        }
        return -1
    }

    function getProfileIndexByString(profileString) {
        for (var i = 0; i < profilesList.count; i++) {
            if (profilesList.get(i).obj_string === profileString)
                return i
        }
        return -1
    }

    Component.onCompleted: {
        // Manage the arguments from the QML side.
        var args = Qt.application.arguments
        if (args.indexOf("--default-settings") === -1) {
            loadSettings()
        }

        loadCustomProfiles()

        // Snapshot built-in profiles for reset functionality
        var defaults = {}
        for (var bi = 0; bi < profilesList.count; bi++) {
            var bp = profilesList.get(bi)
            if (bp.builtin) {
                defaults[bp.text] = bp.obj_string
            }
        }
        builtinProfileDefaults = defaults

        // Apply any previously saved modifications to built-in profiles
        loadModifiedBuiltins()

        var profileStringPosition = args.indexOf("--profile-string")
        var profileArgPosition = args.indexOf("--profile")

        if (profileStringPosition !== -1 && profileStringPosition + 1 < args.length) {
            loadProfileString(args[profileStringPosition + 1])
        } else if (profileArgPosition !== -1) {
            var profileIndex = getProfileIndexByName(args[profileArgPosition + 1])
            if (profileIndex !== -1) {
                loadProfile(profileIndex)
            } else {
                console.log("Warning: selected profile is not valid; ignoring it")
            }
        } else if (defaultProfileName !== "") {
            var defaultIndex = getProfileIndexByName(defaultProfileName)
            if (defaultIndex !== -1) {
                loadProfile(defaultIndex)
            }
        }

        if (currentProfileIndex < 0) {
            currentProfileIndex = 0
        }

        // Connect all profile properties to revision counter for dirty tracking
        var profileProps = [
            "_backgroundColor", "_fontColor", "_frameColor", "flickering",
            "terminalColorScheme", "preserveAnsiColors",
            "horizontalSync", "staticNoise", "chromaColor", "saturationColor",
            "screenCurvature", "glowingLine", "burnIn", "bloom", "jitter",
            "rgbShift", "brightness", "contrast", "highImpedance", "ambientLight",
            "windowOpacity", "_margin", "_frameSize", "_frameTopBottom", "_screenRadius",
            "_frameShininess", "solidFrameColor", "flatFrame", "paneHeaderTitleColor", "paneHeaderTitleSpace",
            "blinkingCursor", "cursorShape", "cursorCharacter",
            "useCustomCommand", "customCommand",
            "editorCommand", "remoteEditorCommand", "promptCharacters",
            "slowPrinting", "slowPrintingSpeed", "slowPrintingLongest", "printingSound", "printingSoundVolume",
            "printingSoundName", "promptSound",
            "thinkingMessages", "compactingMessage"
        ]
        for (var pi = 0; pi < profileProps.length; pi++) {
            var sig = appSettings[profileProps[pi] + "Changed"]
            if (sig) sig.connect(function() { _profileRevision++ })
        }
        // Font properties are aliases to C++ FontManager — bracket notation
        // doesn't find their changed signals, so connect directly.
        var fontRevision = function() { _profileRevision++ }
        fontManager.rasterizationChanged.connect(fontRevision)
        fontManager.fontSourceChanged.connect(fontRevision)
        fontManager.fontNameChanged.connect(fontRevision)
        fontManager.fontWidthChanged.connect(fontRevision)
        fontManager.lineSpacingChanged.connect(fontRevision)
        fontManager.fontScalingChanged.connect(fontRevision)

        // Debounce-persist the general settings on any change. Mirrors the
        // profile-revision wiring above and uses the same appSettings[...] signal
        // lookup. Wired here — after loadSettings() — so the load-time property
        // assignments don't trigger a spurious save. Keep this list in sync with
        // composeSettingsString(); every key it writes must appear here.
        var settingsProps = [
            "effectsFrameSkip", "windowScaling", "showTerminalSize", "showMenubar",
            "bloomQuality", "burnInQuality", "autoRestoreSessions", "attentionChars",
            "confirmNoteDeletion", "lockRemotePanes", "aiMayAnswerPrompts", "aiNudges", "aiQuietNotice", "aiQuietNoticeSeconds", "orchestratorPaneLimit", "orchestratorRules", "aiToolsSetupOffered", "aiClaudeToolsAllowed", "aiClaudeUsageShown", "aiAnswerRules",
            "aiAnswerAutomatically", "aiMaySendToTabs", "aiMayCloseTabs", "aiMayCloseAnyTab", "aiAllowOutsideTools",
            "aiMayChangeProfiles", "aiMayRenameAny", "aiMaySetAudioInput", "autoAnswerPermissions", "autoAnswerMcp", "autoAnswerClaudeTrust", "scrollSpeed", "minimumColumns", "unfocusedPaneDim", "paneHeadersShown", "repliesLook", "repliesAtStart", "mutePrintingSounds", "mutePromptSounds", "soundsFromUnfocusedPanes",
            "repliesTextSize", "chatFrameSize", "chatFrameTopBottom", "chatFrameColor", "chatFrameShininess",
            "chatFrameSolid", "chatFrameFlat", "chatFrameRadius",
            "sidebarShown", "sidebarWidth", "tabBarWithSidebar", "sidebarColor", "sidebarOpacity",
            "sidebarUseProfileColors", "sidebarCardColor", "sidebarCardBorderColor",
            "sidebarCardSelectedBorderColor", "sidebarCardTitleColor", "sidebarCardTextColor", "sidebarSelectionStrength", "sidebarUnselectedTextOpacity", "sidebarSelectedBorderWidth", "sidebarShowSessionIcons",
            "sidebarCardSelectedColor", "sidebarPaneCardColor", "sidebarGroupColor", "sidebarGroupSelectedColor",
            "sidebarGroupBorderColor", "sidebarGroupSelectedBorderColor", "sidebarGroupSelectedBorderProfile",
            "sidebarFrameSize", "sidebarFrameTopBottom", "sidebarFrameColor", "sidebarFrameShininess",
            "sidebarFrameSolid", "sidebarFrameFlat", "sidebarFrameRadius", "translucentWhenInactive", "inactiveTerminalOpacity",
            "browserLastPort", "simulatorLastDevice", "androidLastDevice", "androidAudioInputs", "simulatorPaneTheme", "simulatorIdleShutdownMinutes",
            "simulatorFrameSize", "simulatorFrameTopBottom", "simulatorFrameColor", "simulatorFrameShininess",
            "simulatorFrameSolid", "simulatorFrameFlat", "simulatorFrameRadius",
            "browserBlockAds", "browserOpensLinks", "filePaneOpensFiles",
            "fileFrameSize", "fileFrameTopBottom", "fileFrameColor", "fileFrameShininess",
            "fileFrameSolid", "fileFrameFlat", "fileFrameRadius",
            "fileGroupThemes", "fileGroupBackgrounds", "fileGroupCustomBackgrounds",
            "webFrameSize", "webFrameTopBottom", "webFrameColor", "webFrameShininess",
            "webFrameSolid", "webFrameFlat", "webFrameRadius", "webToolbarTheme", "webHomePage", "webDefaultZoom",
            "webSearchEngine", "webPrivate",
            "autoAnswerPhrases"
        ].concat(_speechSettings)
        for (var sp = 0; sp < settingsProps.length; sp++) {
            var ssig = appSettings[settingsProps[sp] + "Changed"]
            if (ssig) ssig.connect(function() { _settingsSaveTimer.restart() })
        }

        // Configure the in-process matcher from the stored list, then re-push on
        // every edit. Direct, not Qt.callLater: no daemon dependency, and it must
        // be in effect BEFORE initializedSettings() triggers session restore.
        pushAutoAnswerPhrases()
        autoAnswerPhrasesChanged.connect(pushAutoAnswerPhrases)
        sessionManager.setAutoAnswerMcp(autoAnswerMcp)
        sessionManager.setAutoAnswerClaudeTrust(autoAnswerClaudeTrust)
        // Loaded or as shipped, then each change.
        pushSpeechSettings()
        for (var sk = 0; sk < _speechSettings.length; sk++)
            appSettings[_speechSettings[sk] + "Changed"].connect(pushSpeechSettings)
        // The WIRE push is deferred; the matcher push above must not be.
        autoAnswerPhrasesChanged.connect(function() { Qt.callLater(sendAutoAnswerPhrases) })

        // Take initial snapshot after all loading is complete
        _profileSnapshot = composeProfileString()

        initializedSettings()

        // Send initial profile list to daemon (may silently fail if not
        // connected yet — the reconnected signal is the reliable path).
        Qt.callLater(sendProfileList)
        sessionManager.daemonReconnected.connect(sendProfileList)
        // Cold start, and again after a relink: the daemon drops its stored copy
        // when the last local client disconnects, so reconnecting must re-push.
        Qt.callLater(sendAutoAnswerPhrases)
        sessionManager.daemonReconnected.connect(sendAutoAnswerPhrases)

        // Re-push the profile list whenever a remote client attaches. The
        // daemon forwards its STORED list to a freshly-attached remote only
        // when that copy is NON-empty. For a
        // long-lived shared session the stored copy can be empty at the
        // remote's attach time — the Mac's other push triggers (startup,
        // daemon-reconnect, profile edits) all fire on the LOCAL link and can
        // miss a remote that connects mid-session, so the remote's profile
        // menu comes up empty. Pushing here (the daemon then re-broadcasts to
        // already-authenticated remotes) guarantees the list reaches them.
        remoteAccessBackend.remoteClientCountChanged.connect(function() {
            if (remoteAccessBackend.remoteClientCount > 0) {
                Qt.callLater(sendProfileList)
                Qt.callLater(sendAutoAnswerPhrases)
            }
        })
    }

    // VARS ///////////////////////////////////////////////////////////////////
    property Label _sampleLabel: Label {
        text: "100%"
    }
    property real labelWidth: _sampleLabel.width
}
