import SwiftUI

struct TrackingView: View {
    @EnvironmentObject var sleepDataManager: SleepDataManager
    @EnvironmentObject var toastManager: ToastManager
    @EnvironmentObject var soundCatalogService: SoundCatalogService
    @EnvironmentObject var soundPlaybackManager: SoundPlaybackManager

    @StateObject private var trackingViewModel = TrackingViewModel()
    @State private var selectedTab = 0

    var body: some View {
        TabView(selection: $selectedTab) {
            SleepTrackingView(
                sleepDataManager: sleepDataManager,
                toastManager: toastManager
            )
            .tabItem {
                Label("Seguiment", systemImage: "waveform.path.ecg")
            }
            .tag(0)

            SleepHelpView()
                .tabItem {
                    Label("Ajuda del son", systemImage: "moon.zzz.fill")
                }
                .tag(1)

            SleepHistoryView()
                .tabItem {
                    Label("Històric", systemImage: "clock.arrow.circlepath")
                }
                .tag(2)

            InsightsView()
                .tabItem {
                    Label("Anàlisi", systemImage: "chart.bar.fill")
                }
                .tag(3)

            SettingsView()
                .tabItem {
                    Label("Configuració", systemImage: "gear")
                }
                .tag(4)

            ProfileView()
                .tabItem {
                    Label("Perfil", systemImage: "person.fill")
                }
                .tag(5)
                .environmentObject(trackingViewModel)
        }
        .animation(.easeInOut(duration: 0.3), value: selectedTab)
        .onReceive(trackingViewModel.$shouldStopTracking) { shouldStop in
            if shouldStop {
                print("⚠️ El tracking hauria de parar!")
            }
        }
        .environmentObject(trackingViewModel)
        .environmentObject(toastManager)
    }
}
