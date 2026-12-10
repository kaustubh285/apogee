import CoreAudio
import SwiftUI

struct AudioTab: View {
    @ObservedObject var audio: AudioController

    var body: some View {
        VStack(spacing: 8) {
            VolumeRow(audio: audio)
            HStack(alignment: .top, spacing: 8) {
                Panel(title: "Output") {
                    DeviceList(devices: audio.outputs, selected: audio.defaultOutput) { audio.selectOutput($0) }
                }
                Panel(title: "Input") {
                    DeviceList(devices: audio.inputs, selected: audio.defaultInput) { audio.selectInput($0) }
                }
                Panel(title: "Headphones") { HeadphoneList(audio: audio) }
            }
        }
        .onAppear { audio.setVisible(true) }
        .onDisappear { audio.setVisible(false) }
    }
}

private struct VolumeRow: View {
    @ObservedObject var audio: AudioController

    var body: some View {
        HStack(spacing: 10) {
            Button {
                audio.setMuted(!audio.isMuted)
            } label: {
                Image(systemName: speakerSymbol)
                    .font(.system(size: 13))
                    .frame(width: 22)
                    .contentTransition(.symbolEffect(.replace))
            }
            .buttonStyle(.plain)
            .disabled(!audio.canToggleMute)
            .help(audio.isMuted ? "Unmute" : "Mute")

            if let volume = audio.volume {
                Slider(
                    value: Binding(get: { Double(volume) }, set: { audio.setVolume(Float($0)) }),
                    in: 0...1,
                    onEditingChanged: { audio.isEditingVolume = $0 }
                )
                .controlSize(.small)
                .tint(.white)
                .opacity(audio.isMuted ? 0.45 : 1)
                Text(verbatim: "\(Int((volume * 100).rounded()))%")
                    .font(.system(size: 11, weight: .medium).monospacedDigit())
                    .foregroundStyle(.white.opacity(0.7))
                    .frame(width: 34, alignment: .trailing)
            } else {
                Text(verbatim: "This output has no software volume")
                    .font(.system(size: 11))
                    .foregroundStyle(.white.opacity(0.45))
                Spacer()
            }
        }
        .padding(.horizontal, 10)
        .frame(height: 34)
        .tileBackground()
    }

    private var speakerSymbol: String {
        guard !audio.isMuted, let volume = audio.volume else {
            return audio.isMuted ? "speaker.slash.fill" : "speaker.fill"
        }
        switch volume {
        case 0: return "speaker.fill"
        case ..<0.34: return "speaker.wave.1.fill"
        case ..<0.67: return "speaker.wave.2.fill"
        default: return "speaker.wave.3.fill"
        }
    }
}

private struct DeviceList: View {
    let devices: [AudioController.Device]
    let selected: AudioDeviceID
    let select: (AudioDeviceID) -> Void

    var body: some View {
        if devices.isEmpty { EmptyRow(text: "None") }
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 2) {
                ForEach(devices) { device in
                    let isSelected = device.id == selected
                    Button {
                        select(device.id)
                    } label: {
                        HStack(spacing: 6) {
                            Image(systemName: device.symbol).frame(width: 14)
                            Text(verbatim: device.name).lineLimit(1).truncationMode(.tail)
                            Spacer(minLength: 2)
                            if isSelected {
                                Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                            }
                        }
                        .font(.system(size: 11))
                        .padding(.vertical, 3)
                        .padding(.horizontal, 4)
                        .background(RoundedRectangle(cornerRadius: 5).fill(isSelected ? Color.white.opacity(0.1) : .clear))
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.white.opacity(isSelected ? 1 : 0.7))
                }
            }
        }
    }
}

private struct HeadphoneList: View {
    @ObservedObject var audio: AudioController

    var body: some View {
        if audio.headphones.isEmpty { EmptyRow(text: "No paired headphones") }
        ScrollView(.vertical, showsIndicators: false) {
            VStack(alignment: .leading, spacing: 6) {
                ForEach(audio.headphones) { item in
                    HStack(spacing: 6) {
                        Image(systemName: item.symbol)
                            .frame(width: 14)
                            .foregroundStyle(.white.opacity(item.isConnected ? 1 : 0.5))
                        VStack(alignment: .leading, spacing: 1) {
                            Text(verbatim: item.name).lineLimit(1).truncationMode(.tail)
                            if let battery = item.battery {
                                Text(verbatim: battery)
                                    .font(.system(size: 9).monospacedDigit())
                                    .foregroundStyle(.white.opacity(0.5))
                            }
                        }
                        Spacer(minLength: 2)
                        if audio.busyHeadphones.contains(item.id) {
                            ProgressView().controlSize(.mini)
                        } else {
                            Button(item.isConnected ? "Disconnect" : "Connect") {
                                audio.toggleConnection(item)
                            }
                            .buttonStyle(.plain)
                            .font(.system(size: 10, weight: .medium))
                            .padding(.horizontal, 7)
                            .padding(.vertical, 3)
                            .background(Capsule().fill(Color.white.opacity(item.isConnected ? 0.08 : 0.16)))
                        }
                    }
                    .font(.system(size: 11))
                }
            }
        }
    }
}
