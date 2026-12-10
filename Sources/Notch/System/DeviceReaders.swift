import CoreAudio
import CoreWLAN
import Foundation
import IOBluetooth

// MARK: Wi-Fi

struct WiFiInfo {
    let poweredOn: Bool
    let connected: Bool
    /// dBm, e.g. -55. 0 when disconnected.
    let rssi: Int
    let transmitRateMbps: Double
    /// nil unless the app has Location permission (macOS hides SSIDs otherwise).
    let ssid: String?

    /// 0...3 bars.
    var bars: Int {
        guard connected else { return 0 }
        switch rssi {
        case (-60)...: return 3
        case (-70)...: return 2
        default: return 1
        }
    }

    var quality: String {
        guard connected else { return poweredOn ? "Not connected" : "Off" }
        switch rssi {
        case (-55)...: return "Excellent"
        case (-67)...: return "Good"
        case (-75)...: return "Fair"
        default: return "Weak"
        }
    }
}

enum WiFiReader {
    static func read() -> WiFiInfo? {
        guard let iface = CWWiFiClient.shared().interface() else { return nil }
        let rssi = iface.rssiValue()
        let rate = iface.transmitRate()
        return WiFiInfo(
            poweredOn: iface.powerOn(),
            connected: rssi != 0 && rate > 0,
            rssi: rssi,
            transmitRateMbps: rate,
            ssid: iface.ssid()
        )
    }
}

// MARK: Bluetooth

struct BluetoothDeviceInfo: Identifiable, Equatable {
    let id: String
    let name: String
    let symbol: String
}

enum BluetoothReader {
    /// Connected paired devices. Requires Bluetooth permission (prompted once).
    static func connectedDevices() -> [BluetoothDeviceInfo] {
        guard let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] else { return [] }
        return paired
            .filter { $0.isConnected() }
            .map { device in
                BluetoothDeviceInfo(
                    id: device.addressString ?? UUID().uuidString,
                    name: device.name ?? "Unknown device",
                    symbol: symbol(for: device)
                )
            }
            .sorted { $0.name < $1.name }
    }

    static var isPoweredOn: Bool {
        IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
    }

    private static func symbol(for device: IOBluetoothDevice) -> String {
        switch device.deviceClassMajor {
        case BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorAudio): return "headphones"
        case BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorPeripheral):
            // Minor class bit 0x10 = keyboard, 0x20 = pointing device.
            return device.deviceClassMinor & 0x20 != 0 ? "computermouse" : "keyboard"
        case BluetoothDeviceClassMajor(kBluetoothDeviceClassMajorPhone): return "iphone"
        default: return "dot.radiowaves.left.and.right"
        }
    }
}

// MARK: Audio output

struct AudioOutputInfo: Equatable {
    let name: String
    let symbol: String
}

enum AudioOutputReader {
    static func read() -> AudioOutputInfo? {
        var deviceID = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        guard AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &deviceID) == noErr,
              deviceID != 0 else { return nil }

        var name: Unmanaged<CFString>?
        size = UInt32(MemoryLayout<Unmanaged<CFString>?>.size)
        address.mSelector = kAudioObjectPropertyName
        guard AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &name) == noErr,
              let cfName = name?.takeRetainedValue() else { return nil }

        var transport: UInt32 = 0
        size = UInt32(MemoryLayout<UInt32>.size)
        address.mSelector = kAudioDevicePropertyTransportType
        AudioObjectGetPropertyData(deviceID, &address, 0, nil, &size, &transport)

        return AudioOutputInfo(name: cfName as String, symbol: symbol(forTransport: transport))
    }

    private static func symbol(forTransport transport: UInt32) -> String {
        switch transport {
        case kAudioDeviceTransportTypeBluetooth, kAudioDeviceTransportTypeBluetoothLE: return "headphones"
        case kAudioDeviceTransportTypeAirPlay: return "airplayaudio"
        case kAudioDeviceTransportTypeHDMI, kAudioDeviceTransportTypeDisplayPort: return "tv"
        case kAudioDeviceTransportTypeUSB: return "cable.connector"
        default: return "speaker.wave.2"
        }
    }
}
