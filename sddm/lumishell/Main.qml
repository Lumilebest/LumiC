import QtQuick
import QtQuick.Effects
import "."

// Écran de connexion LumiShell : le verrou du shell (modules/lock) au
// centre, les îlots de la barre en haut ou en bas. SDDM crée une vue par
// écran ; le formulaire n'apparaît que sur l'écran principal.
Rectangle {
    id: root
    width: 1920
    height: 1080
    color: Theme.bg

    // SDDM fixe primaryScreen à la création de la vue : si l'écran principal est
    // débranché ensuite, le dernier écran restant reprend le formulaire
    readonly property bool primary: typeof primaryScreen === "undefined" || primaryScreen || Qt.application.screens.length === 1
    onPrimaryChanged: refocus()
    readonly property var loc: Qt.locale(Theme.str("locale", "fr_FR"))
    readonly property string position: Theme.str("position", "center")
    // preview.sh : montre aussi ce que le mode test de SDDM désactive
    readonly property bool preview: Theme.flag("preview", false)
    readonly property bool barBottom: Theme.str("barPosition", "top") === "bottom"

    property var users: []        // [{ name, label, needsPassword }]
    property var sessions: []     // [nom, …]
    property int userIndex: 0
    property int sessionIndex: 0
    readonly property var user: users[userIndex] ?? null

    property string status: ""    // "", busy, fail, ok
    property string message: ""

    function login() {
        if (status === "busy" || status === "ok") return;
        const name = user ? user.name : userField.text.trim();
        if (name === "") { userField.grab(); return; }
        // Entrée à vide : pas de tentative, elle compterait pour faillock
        if (password.text === "" && (!user || user.needsPassword)) return;
        if (preview) { fail("Aperçu : pas de connexion"); return; }
        status = "busy";
        message = "";
        sddm.login(name, password.text, sessionIndex);
    }
    function fail(text) {
        status = "fail";
        if (message === "") message = text;
        password.text = "";
        shake.restart();
        refocus();
    }
    // SDDM ne répond rien quand il refuse la session (fichier .desktop cassé) :
    // sans ce délai, le champ resterait bloqué
    Timer {
        interval: 30000
        running: root.status === "busy"
        onTriggered: root.fail("Pas de réponse : réessaie ou change de session")
    }
    function refocus() { if (primary) (user ? password : userField).grab(); }
    function openUserMenu() {
        if (users.length > 1)
            menu.open(userLabel, "Utilisateur", users.map(u => u.label), userIndex,
                      i => { userIndex = i; password.text = ""; message = ""; status = ""; });
    }
    function openSessionMenu() {
        menu.open(sessionButton, "Session", sessions, sessionIndex, i => sessionIndex = i);
    }
    function openKeyboardMenu() {
        menu.open(keyboardButton, "Clavier", keyboard.layouts.map(l => l.longName),
                  keyboard.currentLayout, i => keyboard.currentLayout = i);
    }

    Connections {
        target: sddm
        function onLoginSucceeded() { root.status = "ok"; }
        function onLoginFailed() { root.fail("Mot de passe incorrect"); }
        function onInformationMessage(message) { root.message = message; }
    }

    // Les modèles de SDDM ne se lisent que par délégué : on les recopie.
    Instantiator {
        id: userReader
        model: userModel
        delegate: QtObject {
            readonly property string name: model.name
            readonly property string label: model.realName || model.name
            readonly property bool needsPassword: model.needsPassword !== false
        }
    }
    Instantiator {
        id: sessionReader
        model: sessionModel
        delegate: QtObject { readonly property string name: model.name }
    }
    Component.onCompleted: {
        const us = [], ss = [];
        for (let i = 0; i < userReader.count; i++) us.push(userReader.objectAt(i));
        for (let i = 0; i < sessionReader.count; i++) ss.push(sessionReader.objectAt(i).name);
        users = us;
        sessions = ss;
        userIndex = Math.max(0, userModel.lastIndex);
        sessionIndex = Math.max(0, sessionModel.lastIndex);
        refocus();
    }

    // --- Fond ---
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: Theme.bg }
            GradientStop { position: 1; color: Theme.bgAlt }
        }
    }
    Image {
        id: wall
        anchors.fill: parent
        // sans carte graphique (rendu logiciel) MultiEffect n'existe pas : image nette
        visible: GraphicsInfo.api === GraphicsInfo.Software
        asynchronous: true
        fillMode: Image.PreserveAspectCrop
        sourceSize: Qt.size(root.width, root.height)
        // toujours l'image du dossier de réglages, jamais une adresse libre
        source: Theme.flag("showWallpaper", true) && Theme.str("wallpaperFile", "") !== "" ? Theme.dataUrl + "/wallpaper.jpg" : ""
    }
    MultiEffect {
        anchors.fill: parent
        source: wall
        opacity: wall.status === Image.Ready ? 1 : 0
        blurEnabled: Theme.flag("blur", true)
        blur: Theme.num("blurAmount", 1, 0, 1)
        blurMax: 64
        Behavior on opacity { enabled: Theme.animations; NumberAnimation { duration: 400 } }
    }
    Rectangle { anchors.fill: parent; color: Theme.bg; opacity: Theme.num("dim", 0.45, 0, 1) }

    MouseArea { anchors.fill: parent; onPressed: root.refocus() }

    // --- Colonne centrale ---
    Column {
        id: form
        spacing: 28
        anchors.verticalCenter: parent.verticalCenter
        x: root.position === "left" ? root.width * 0.08
         : root.position === "right" ? root.width * 0.92 - width
         : (root.width - width) / 2
        opacity: root.status === "ok" ? 0 : 1
        Behavior on opacity { enabled: Theme.animations; NumberAnimation { duration: 250 } }

        Column {
            visible: Theme.flag("showClock", true)
            anchors.horizontalCenter: parent.horizontalCenter
            spacing: 4
            Label {
                id: clock
                property date now: new Date()
                anchors.horizontalCenter: parent.horizontalCenter
                text: now.toLocaleTimeString(root.loc, Theme.str("timeFormat", "HH:mm"))
                font.pixelSize: Theme.num("clockSize", 96, 8, 240)
                font.bold: true
                Timer { interval: 1000; running: true; repeat: true; onTriggered: clock.now = new Date() }
            }
            Label {
                anchors.horizontalCenter: parent.horizontalCenter
                text: clock.now.toLocaleDateString(root.loc, Theme.str("dateFormat", "dddd d MMMM"))
                color: Theme.textDim
                font.pixelSize: 20
            }
        }

        Label {
            visible: root.primary && text !== ""
            anchors.horizontalCenter: parent.horizontalCenter
            text: Theme.str("welcome", "")
            font.pixelSize: 20
        }

        // Utilisateur : cliquable seulement s'il y en a plusieurs
        BarButton {
            id: userLabel
            visible: root.primary && root.user !== null && (Theme.flag("showUser", true) || root.users.length > 1)
            anchors.horizontalCenter: parent.horizontalCenter
            enabled: root.users.length > 1
            icon: "󰀄"
            textSize: 15
            idleColor: Theme.textDim
            label: root.user ? root.user.label + (root.users.length > 1 ? "  󰅀" : "") : ""
            active: menu.anchorItem === userLabel
            onActivated: root.openUserMenu()
        }

        // Aucun utilisateur listé par SDDM : saisie du nom
        Field {
            id: userField
            visible: root.primary && root.user === null
            anchors.horizontalCenter: parent.horizontalCenter
            placeholder: "󰀄  Utilisateur"
            onAccepted: password.grab()
        }

        Field {
            id: password
            visible: root.primary
            anchors.horizontalCenter: parent.horizontalCenter
            secret: true
            placeholder: root.status === "busy" ? "Vérification…" : "󰌾  " + Theme.str("placeholder", "Mot de passe")
            edge: root.status === "fail" ? Theme.danger : root.status === "busy" ? Theme.accent3 : Theme.accent
            readOnly: root.status === "busy"
            onEdited: if (text !== "" && root.status === "fail") { root.status = ""; root.message = ""; }
            onAccepted: root.login()

            property real shakeX: 0
            transform: Translate { x: password.shakeX }
            SequentialAnimation {
                id: shake
                NumberAnimation { target: password; property: "shakeX"; to: -14; duration: 50 }
                NumberAnimation { target: password; property: "shakeX"; to: 14; duration: 80 }
                NumberAnimation { target: password; property: "shakeX"; to: -8; duration: 70 }
                NumberAnimation { target: password; property: "shakeX"; to: 0; duration: 50 }
            }
        }

        Label {
            visible: root.primary
            anchors.horizontalCenter: parent.horizontalCenter
            height: 18
            text: root.message !== "" ? root.message : keyboard.capsLock ? "󰪛  Verr. Maj activé" : " "   // jamais vide : la colonne sauterait
            color: root.message !== "" ? Theme.danger : Theme.warning
            font.pixelSize: 14
        }
    }

    // --- Barre ---
    Item {
        visible: root.primary && Theme.flag("showBar", true)
        anchors { left: parent.left; right: parent.right; margins: 6 }
        height: 40
        y: root.barBottom ? parent.height - height - 5 : 5

        Island {
            anchors.left: parent.left
            // jamais d'après le visible des enfants : il dépend de celui de l'îlot
            visible: showSession || showHost
            readonly property bool showSession: Theme.flag("showSession", true) && root.sessions.length > 0
            readonly property bool showHost: Theme.flag("showHost", false)
            id: leftIsland
            BarButton {
                id: sessionButton
                visible: leftIsland.showSession
                icon: "󰖲"
                label: root.sessions[root.sessionIndex] ?? ""
                active: menu.anchorItem === sessionButton
                onActivated: root.openSessionMenu()
            }
            BarButton {
                id: hostLabel
                visible: leftIsland.showHost
                enabled: false
                icon: "󰍹"
                label: sddm.hostName
            }
        }

        Island {
            anchors.right: parent.right
            id: rightIsland
            readonly property bool showKeyboard: Theme.flag("showKeyboard", true) && keyboard.layouts.length > 0
            readonly property bool suspend: Theme.flag("showPower", true) && (sddm.canSuspend || root.preview)
            readonly property bool reboot: Theme.flag("showPower", true) && (sddm.canReboot || root.preview)
            readonly property bool off: Theme.flag("showPower", true) && (sddm.canPowerOff || root.preview)
            readonly property bool ask: Theme.flag("confirmPower", true)
            visible: showKeyboard || suspend || reboot || off
            BarButton {
                id: keyboardButton
                visible: rightIsland.showKeyboard
                enabled: keyboard.layouts.length > 1
                icon: "󰌌"
                label: visible ? (keyboard.layouts[keyboard.currentLayout]?.shortName ?? "").toUpperCase() : ""
                active: menu.anchorItem === keyboardButton
                onActivated: root.openKeyboardMenu()
            }
            BarButton { visible: rightIsland.suspend; icon: "󰤄"; onActivated: sddm.suspend() }
            BarButton { visible: rightIsland.reboot; icon: "󰜉"; confirmLabel: rightIsland.ask ? "Redémarrer ?" : ""; onActivated: sddm.reboot() }
            BarButton { id: offButton; visible: rightIsland.off; icon: "󰐥"; confirmLabel: rightIsland.ask ? "Éteindre ?" : ""; onActivated: sddm.powerOff() }
        }
    }

    Menu { id: menu; onClosed: root.refocus() }
}
