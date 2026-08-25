import AVKit
import SwiftUI

struct AirPlayRouteButton: View {
    var body: some View {
        VStack(spacing: 7) {
            AirPlayRoutePicker()
                .frame(width: 34, height: 20)
            Text("AirPlay")
                .font(.caption2.weight(.medium))
                .lineLimit(1)
        }
        .foregroundStyle(.primary)
        .frame(maxWidth: .infinity)
        .frame(height: 64)
        .background(DriftTheme.surface, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(DriftTheme.hairline))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("listen.airplay")
    }
}

private struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = UIColor.label
        picker.activeTintColor = UIColor(DriftTheme.sage)
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = UIColor.label
        uiView.activeTintColor = UIColor(DriftTheme.sage)
    }
}
