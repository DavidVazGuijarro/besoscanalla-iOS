import SwiftUI
import UIKit

/// Une la lógica de la app con SwiftUI: cada vez que cambia algo, se vuelve a pintar.
final class Tienda: ObservableObject {
    let app: App
    private var relojes: [Timer] = []

    init() {
        app = App(Aparato(), pref: Preferencias(), puerta: Archivos("puerta"), ventas: Archivos("ventas"))
        app.cambio = { [weak self] in self?.objectWillChange.send() }
        app.arrancar()
    }

    /// Con la app a la vista: envíos pendientes, ubicación, novedades y chat.
    func activar() {
        parar()
        UIApplication.shared.isIdleTimerDisabled = true
        app.ubicar()
        app.cada15()
        func cada(_ s: Double, _ f: @escaping (App) -> Void) {
            relojes.append(Timer.scheduledTimer(withTimeInterval: s, repeats: true) { [app] _ in f(app) })
        }
        cada(5) { $0.cada5() }
        cada(15) { $0.cada15() }
        cada(30) { $0.cada30() }
        cada(60) { $0.cada60() }
    }

    func parar() {
        relojes.forEach { $0.invalidate() }
        relojes = []
    }
}

@main
struct BesosEquipoApp: SwiftUI.App {
    @StateObject private var tienda = Tienda()
    @Environment(\.scenePhase) private var fase

    var body: some Scene {
        WindowGroup {
            Principal()
                .environmentObject(tienda)
                .onAppear { tienda.activar() }
                .onChange(of: fase) { f in
                    if f == .active { tienda.activar() } else if f == .background { tienda.parar() }
                }
        }
    }
}
