pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Services.UPower

// UPower natif pour la batterie + PowerProfiles natif pour le profil
// énergétique (plus besoin de powerprofilesctl en CLI). Si aucune
// batterie n'est présente (desktop fixe), hasBattery reste false et le
// module bar/panel adapte son affichage pour ne montrer que le profil.
// Expose aussi les périphériques avec batterie (souris, clavier, casque
// Bluetooth) détectés par UPower via HID++/BlueZ.

Singleton {
    id: root

    property bool hasBattery: UPower.displayDevice?.isLaptopBattery ?? false
    // UPower.displayDevice.percentage est exposé par Quickshell en 0.0-1.0
    // (comme healthPercentage), pas en 0-100 malgré le nom DBus d'origine.
    // Affichait 1% au lieu de 100% avant cette correction.
    property real percentage: (UPower.displayDevice?.percentage ?? 0) * 100
    property bool charging: UPower.displayDevice?.state === UPowerDeviceState.Charging
    // branchée au secteur, même pleine ou en pause de charge (≠ charging)
    readonly property bool plugged: !UPower.onBattery
    readonly property bool full: plugged && (UPower.displayDevice?.state === UPowerDeviceState.FullyCharged || percentage >= 99.5)
    readonly property string stateLabel: charging ? "en charge" : full ? "branchée, pleine" : plugged ? "branchée" : "sur batterie"
    // icône au niveau réel, par paliers de 10 %
    readonly property string icon: (plugged ? ["󰢟", "󰢜", "󰂆", "󰂇", "󰂈", "󰢝", "󰂉", "󰢞", "󰂊", "󰂋", "󰂅"]
                                            : ["󰂎", "󰁺", "󰁻", "󰁼", "󰁽", "󰁾", "󰁿", "󰂀", "󰂁", "󰂂", "󰁹"])[Math.max(0, Math.min(10, Math.round(percentage / 10)))]
    property real timeToEmpty: UPower.displayDevice?.timeToEmpty ?? 0   // secondes
    property real timeToFull: UPower.displayDevice?.timeToFull ?? 0
    // displayDevice est un agrégat sans donnée d'usure : on lit la vraie batterie
    readonly property var _cell: UPower.devices.values.find(d => d.isLaptopBattery && d.healthPercentage > 0) ?? null
    property real health: _cell ? (_cell.healthPercentage <= 1 ? _cell.healthPercentage * 100 : _cell.healthPercentage) : 0   // 0 = inconnue
    property real energyRate: UPower.displayDevice?.changeRate ?? 0     // Watts (UPowerDevice.changeRate)

    // --- Profil énergétique (API native PowerProfiles) ---
    property string activeProfile: PowerProfiles.profile === PowerProfile.PowerSaver ? "power-saver"
                                  : PowerProfiles.profile === PowerProfile.Performance ? "performance"
                                  : "balanced"
    readonly property bool hasPerformanceProfile: PowerProfiles.hasPerformanceProfile
    property var availableProfiles: hasPerformanceProfile
        ? ["power-saver", "balanced", "performance"]
        : ["power-saver", "balanced"]

    function setProfile(profile) {
        PowerProfiles.profile = profile === "power-saver" ? PowerProfile.PowerSaver
                               : profile === "performance" ? PowerProfile.Performance
                               : PowerProfile.Balanced;
    }

    // --- Périphériques avec batterie (souris, clavier, casque BT...) ---
    readonly property var peripherals: UPower.devices.values.filter(d =>
        !d.isLaptopBattery && d.type !== UPowerDeviceType.LinePower && d.powerSupply !== true
        && [UPowerDeviceType.Mouse, UPowerDeviceType.Keyboard, UPowerDeviceType.Headset,
            UPowerDeviceType.Headphones, UPowerDeviceType.BluetoothGeneric
           ].includes(d.type)
    )

    function peripheralIcon(type) {
        if (type === UPowerDeviceType.Mouse) return "󰍽";
        if (type === UPowerDeviceType.Keyboard) return "󰌌";
        if (type === UPowerDeviceType.Headset || type === UPowerDeviceType.Headphones) return "󰋋";
        return "󰂯";
    }
}
