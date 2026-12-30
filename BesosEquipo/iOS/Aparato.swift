import AVFoundation
import AudioToolbox
import CoreLocation
import CoreNFC
import UIKit

/// Preferencias del móvil.
final class Preferencias: Almacen {
    func leer(_ k: String) -> String? { UserDefaults.standard.string(forKey: "bc." + k) }
    func guardar(_ k: String, _ v: String?) {
        if let v = v { UserDefaults.standard.set(v, forKey: "bc." + k) } else { UserDefaults.standard.removeObject(forKey: "bc." + k) }
    }
}

/// Colas y copias sin conexión: un archivo por clave, escrito de una vez para que no quede a medias.
final class Archivos: Almacen, @unchecked Sendable {
    private let carpeta: URL
    init(_ nombre: String) {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        carpeta = base.appendingPathComponent(nombre, isDirectory: true)
        try? FileManager.default.createDirectory(at: carpeta, withIntermediateDirectories: true)
    }
    func leer(_ k: String) -> String? { try? String(contentsOf: carpeta.appendingPathComponent(k + ".json"), encoding: .utf8) }
    func guardar(_ k: String, _ v: String?) {
        let f = carpeta.appendingPathComponent(k + ".json")
        if let v = v { try? v.write(to: f, atomically: true, encoding: .utf8) } else { try? FileManager.default.removeItem(at: f) }
    }
}

/// Todo lo que solo existe en el iPhone.
final class Aparato: NSObject, Dispositivo, CLLocationManagerDelegate, NFCTagReaderSessionDelegate {
    private let colas = [DispatchQueue(label: "bc.principal"), DispatchQueue(label: "bc.detras")]
    private let gps = CLLocationManager()
    private var ultima: CLLocation?
    private var quiereUbicacion = false
    private var sesion: NFCTagReaderSession?
    private var alLeer: ((String) -> Void)?

    override init() {
        super.init()
        gps.delegate = self
        gps.desiredAccuracy = kCLLocationAccuracyNearestTenMeters
        UIDevice.current.isBatteryMonitoringEnabled = true
    }

    var nombre: String {
        var s = utsname()
        uname(&s)
        let modelo = withUnsafeBytes(of: &s.machine) { String(decoding: $0.prefix { $0 != 0 }, as: UTF8.self) }
        return "Apple \(UIDevice.current.model) \(modelo)"
    }
    var sistema: String { "iOS " + UIDevice.current.systemVersion }
    var version: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "" }

    // MARK: - Pulseras

    var hayNFC: Bool { NFCTagReaderSession.readingAvailable }

    func leerPulsera(_ al: @escaping (String) -> Void) {
        sesion?.invalidate()
        alLeer = al
        sesion = NFCTagReaderSession(pollingOption: [.iso14443, .iso15693], delegate: self, queue: DispatchQueue.main)
        sesion?.alertMessage = "Acerca la pulsera a la parte de arriba del iPhone"
        sesion?.begin()
    }

    func dejarDeLeer() {
        sesion?.invalidate()
        sesion = nil
        alLeer = nil
    }

    func tagReaderSessionDidBecomeActive(_ session: NFCTagReaderSession) {}

    func tagReaderSession(_ session: NFCTagReaderSession, didInvalidateWithError error: Error) {
        if session === sesion { sesion = nil }
    }

    func tagReaderSession(_ session: NFCTagReaderSession, didDetect tags: [NFCTag]) {
        guard let tag = tags.first else { return }
        session.connect(to: tag) { error in
            if error != nil {
                session.restartPolling()
                return
            }
            let datos: Data
            switch tag {
            case .miFare(let t): datos = t.identifier
            case .iso7816(let t): datos = t.identifier
            // Android lo entrega al revés: se le da la vuelta para que la misma pulsera valga en los dos
            case .iso15693(let t): datos = Data(t.identifier.reversed())
            case .feliCa(let t): datos = t.currentIDm
            @unknown default:
                session.invalidate(errorMessage: "Pulsera no reconocida")
                return
            }
            let uid = datos.map { String(format: "%02X", $0) }.joined()
            session.alertMessage = "Leída"
            session.invalidate()
            DispatchQueue.main.async { self.alLeer?(uid) }
        }
    }

    // MARK: - Avisos

    func vibrar(_ ms: Int) {
        if ms >= 400 { AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
        else { UIImpactFeedbackGenerator(style: ms >= 80 ? .heavy : .light).impactOccurred() }
    }

    func sonar(_ bien: Bool) { AudioServicesPlaySystemSound(bien ? 1057 : 1073) }

    private var sirena: AVAudioPlayer?
    private var vibrando: Timer?

    /// Suena aunque el iPhone esté en silencio; el volumen es el que tenga puesto.
    func alarma(_ si: Bool) {
        sirena?.stop(); sirena = nil
        vibrando?.invalidate(); vibrando = nil
        if !si { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        try? AVAudioSession.sharedInstance().setActive(true)
        sirena = try? AVAudioPlayer(data: Aparato.tono)
        sirena?.numberOfLoops = -1
        sirena?.volume = 1
        sirena?.play()
        AudioServicesPlaySystemSound(kSystemSoundID_Vibrate)
        vibrando = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { _ in AudioServicesPlaySystemSound(kSystemSoundID_Vibrate) }
    }

    /// Un segundo de pitido agudo intermitente, en WAV, hecho aquí para no llevar archivos.
    private static let tono: Data = {
        let hz = 22050
        var d = Data()
        func n32(_ v: Int) { var x = UInt32(v).littleEndian; d.append(Data(bytes: &x, count: 4)) }
        func n16(_ v: Int) { var x = UInt16(truncatingIfNeeded: v).littleEndian; d.append(Data(bytes: &x, count: 2)) }
        d.append(Data("RIFF".utf8)); n32(36 + hz * 2); d.append(Data("WAVEfmt ".utf8))
        n32(16); n16(1); n16(1); n32(hz); n32(hz * 2); n16(2); n16(16)
        d.append(Data("data".utf8)); n32(hz * 2)
        for i in 0..<hz {
            let suena = (i * 8 / hz) % 2 == 0
            n16(suena ? ((i * 1760 * 2 / hz) % 2 == 0 ? 30000 : -30000) : 0)
        }
        return d
    }()

    func bateria() -> (nivel: Int, cargando: Bool) {
        let n = UIDevice.current.batteryLevel
        let e = UIDevice.current.batteryState
        return (n < 0 ? -1 : Int(n * 100), e == .charging || e == .full)
    }

    // MARK: - Ubicación (solo fichado y con el aviso leído, y con la app abierta)

    func ubicar(_ si: Bool) {
        quiereUbicacion = si
        if !si {
            gps.stopUpdatingLocation()
            ultima = nil
            return
        }
        if gps.authorizationStatus == .notDetermined { gps.requestWhenInUseAuthorization() }
        gps.startUpdatingLocation()
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        if quiereUbicacion { manager.startUpdatingLocation() }
    }

    func locationManager(_ manager: CLLocationManager, didUpdateLocations locations: [CLLocation]) {
        ultima = locations.last ?? ultima
    }

    func locationManager(_ manager: CLLocationManager, didFailWithError error: Error) {}

    var posicion: (lat: Double, lon: Double, precision: Int)? {
        guard let l = ultima else { return nil }
        return (l.coordinate.latitude, l.coordinate.longitude, Int(l.horizontalAccuracy))
    }

    func abrirWeb(_ url: String) {
        if let u = URL(string: url) { UIApplication.shared.open(u) }
    }

    func abrirMapa(_ lat: Double, _ lon: Double) {
        if let u = URL(string: "http://maps.apple.com/?ll=\(lat),\(lon)&q=\(lat),\(lon)") { UIApplication.shared.open(u) }
    }

    // MARK: - Hilos

    func despues(_ segundos: Double, _ f: @escaping () -> Void) {
        DispatchQueue.main.asyncAfter(deadline: .now() + segundos, execute: f)
    }
    func fuera(_ cual: Int, _ trabajo: @escaping () -> Void) { colas[cual].async(execute: trabajo) }
    func dentro(_ f: @escaping () -> Void) { DispatchQueue.main.async(execute: f) }
}
