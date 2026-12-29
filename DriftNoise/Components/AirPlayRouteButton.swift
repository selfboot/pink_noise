import AVKit
import SwiftUI

struct AirPlayRouteButton: View {
    var body: some View {
        AirPlayRoutePicker()
            .frame(width: 44, height: 44)
            .accessibilityLabel(AppLocalization.string("AirPlay"))
            .accessibilityIdentifier("listen.airplay")
    }
}

private struct AirPlayRoutePicker: UIViewRepresentable {
    func makeUIView(context: Context) -> AVRoutePickerView {
        let picker = AVRoutePickerView()
        picker.prioritizesVideoDevices = false
        picker.tintColor = .label
        picker.activeTintColor = UIColor(DriftTheme.symbolColor(DriftTheme.sage))
        return picker
    }

    func updateUIView(_ uiView: AVRoutePickerView, context: Context) {
        uiView.tintColor = .label
        uiView.activeTintColor = UIColor(DriftTheme.symbolColor(DriftTheme.sage))
    }
}
