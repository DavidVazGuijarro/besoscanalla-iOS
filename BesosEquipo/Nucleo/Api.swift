import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// Un JSON tal como llega del servidor, con valores por defecto si algo falta.
struct J {
    let v: Any?
    init(_ v: Any?) { self.v = v }

    subscript(_ k: String) -> J { J((v as? [String: Any])?[k]) }

    var hay: Bool { v != nil && !(v is NSNull) }
    var s: String {
        if let t = v as? String { return t }
        if let n = v as? NSNumber { return n.stringValue }
        return ""
    }
    var i: Int {
        if let n = v as? NSNumber { return n.intValue }
        if let t = v as? String { return Int(t) ?? 0 }
        return 0
    }
    var d: Double {
        if let n = v as? NSNumber { return n.doubleValue }
        if let t = v as? String { return Double(t) ?? 0 }
        return 0
    }
    var b: Bool {
        if let n = v as? NSNumber { return n.boolValue }
        return (v as? String) == "true"
    }
    var a: [J] { (v as? [Any])?.map { J($0) } ?? [] }
    var o: [String: J] { (v as? [String: Any])?.mapValues { J($0) } ?? [:] }
    /// Para volver a enviarlo o guardarlo.
    var texto: String {
        guard let v = v, JSONSerialization.isValidJSONObject(v),
              let d = try? JSONSerialization.data(withJSONObject: v, options: [.sortedKeys]) else { return "" }
        return String(data: d, encoding: .utf8) ?? ""
    }
    static func leer(_ t: String) -> J {
        J(t.data(using: .utf8).flatMap { try? JSONSerialization.jsonObject(with: $0) })
    }
}

/// El servidor ha contestado que no (rechazo), o no se ha podido hablar con él (sinRed).
enum FalloApi: Error {
    case rechazo(msg: String, http: Int, pideCodigo: Bool)
    case sinRed(String)

    var mensaje: String {
        switch self {
        case .rechazo(let m, _, _): return m
        case .sinRed(let m): return m
        }
    }
}

private final class SinSaltos: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(nil)   // una wifi con página de acceso no debe recibir la llave del móvil
    }
}

private final class Respuesta: @unchecked Sendable {
    var datos: Data?
    var http = 0
    var error: Error?
}

/// Habla con la web. Las llamadas esperan: se hacen siempre fuera del hilo de la pantalla.
final class Api: @unchecked Sendable {
    var base: String
    var token = ""
    var bateria = -1   // se envía con cada petición para verla en el panel
    private let sesion: URLSession

    init(_ base: String) {
        self.base = base
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 12
        c.timeoutIntervalForResource = 20
        sesion = URLSession(configuration: c, delegate: SinSaltos(), delegateQueue: nil)
    }

    static func ref() -> String { UUID().uuidString.lowercased() }

    @discardableResult
    func llamar(_ accion: String, _ cuerpo: [String: Any]? = nil) throws -> J {
        guard let url = URL(string: base + "/festival/php/app_api.php?action=" + accion) else {
            throw FalloApi.sinRed("Dirección no válida")
        }
        var p = URLRequest(url: url)
        p.httpMethod = "POST"
        p.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if !token.isEmpty { p.setValue(token, forHTTPHeaderField: "X-BC-Token") }
        if bateria >= 0 { p.setValue(String(bateria), forHTTPHeaderField: "X-BC-Bateria") }
        p.httpBody = (try? JSONSerialization.data(withJSONObject: cuerpo ?? [:])) ?? Data("{}".utf8)

        let r = Respuesta()
        let espera = DispatchSemaphore(value: 0)
        sesion.dataTask(with: p) { d, resp, e in
            r.datos = d
            r.http = (resp as? HTTPURLResponse)?.statusCode ?? 0
            r.error = e
            espera.signal()
        }.resume()
        espera.wait()

        if let e = r.error { throw FalloApi.sinRed(e.localizedDescription) }
        let j = J(r.datos.flatMap { try? JSONSerialization.jsonObject(with: $0) })
        // Una respuesta que no es la nuestra se trata como falta de conexión
        guard j["ok"].hay else { throw FalloApi.sinRed("El servidor no ha respondido bien (\(r.http))") }
        if !j["ok"].b {
            if r.http >= 500 { throw FalloApi.sinRed(j["msg"].s) }
            throw FalloApi.rechazo(msg: j["msg"].s.isEmpty ? "No se ha podido completar" : j["msg"].s, http: r.http, pideCodigo: j["codigo"].b)
        }
        return j["data"]
    }
}
