import SwiftUI
import WidgetKit

@main
struct SaveroSoffieWidgetBundle: WidgetBundle {
    var body: some Widget {
        CouplePulseWidget()
        CoupleOverviewWidget()
        InstantPhotoWidget()
        CoupleLockScreenWidget()
        if #available(iOS 18.0, *) {
            IsiHatiControl()
            ChatPasanganControl()
            PetaLiveControl()
        }
    }
}
