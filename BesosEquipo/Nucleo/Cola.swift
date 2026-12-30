import Foundation

/// Dónde se guardan las cosas: en el iPhone son archivos y preferencias; en las pruebas, memoria.
protocol Almacen: AnyObject {
    func leer(_ clave: String) -> String?
    func guardar(_ clave: String, _ valor: String?)
}

/// La puerta sin conexión: copia de las entradas y cola de accesos pendientes de enviar.
final class Puerta: @unchecked Sendable {
    private let almacen: Almacen
    private let candado = NSRecursiveLock()
    private var lista: [String: [String: Any]] = [:]
    private var cola: [[String: Any]] = []
    private var recientes: [(id: String, pulsera: String, cuando: Date)] = []   // marcado hace poco

    init(_ a: Almacen) {
        almacen = a
        if let l = a.leer("lista") { lista = J.leer(l).v as? [String: [String: Any]] ?? [:] }
        if let c = a.leer("cola") { cola = J.leer(c).v as? [[String: Any]] ?? [] }
    }

    /// El QR puede ser el número de entrada o una dirección que lo lleva.
    static func idDeQr(_ qr: String) -> String {
        if let r = qr.range(of: "[?&]id=[^&]+", options: .regularExpression) {
            return String(qr[r].drop { $0 != "=" }.dropFirst()).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return qr.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private func candando<T>(_ f: () -> T) -> T { candado.lock(); defer { candado.unlock() }; return f() }

    var entradas: Int { candando { lista.count } }
    var pendientes: Int { candando { cola.count } }

    /// pedida: cuándo se pidió la lista. Lo marcado después puede no venir en ella y se vuelve a marcar.
    func cargar(_ entradas: [J], pedida: Date = .distantFuture) {
        candando {
            var nueva: [String: [String: Any]] = [:]
            for e in entradas { if let d = e.v as? [String: Any] { nueva[e["id"].s] = d } }
            lista = nueva
            for c in cola { marcarSinGuardar(J(c)["id"].s, J(c)["pulsera"].s) }
            recientes.removeAll { $0.cuando < pedida }
            for r in recientes { marcarSinGuardar(r.id, r.pulsera) }
            guardarLista()
        }
    }

    func ver(_ id: String) -> J {
        candando {
            var r: [String: Any] = ["id": id]
            guard let d = lista[id] else {
                r["valida"] = false; r["mensaje"] = "No está en la lista descargada"; return J(r)
            }
            let e = J(d)
            r["nombre"] = e["nombre"].s; r["tipo"] = e["tipo"].s; r["pulsera"] = e["pulsera"].s
            if e["estado"].s == "cancelado" { r["valida"] = false; r["mensaje"] = "Entrada cancelada" }
            else if e["estado"].s == "usado" { r["valida"] = false; r["mensaje"] = "Entrada ya usada" }
            else { r["valida"] = true; r["mensaje"] = "Entrada válida" }
            return J(r)
        }
    }

    /// Leer una pulsera sin conexión: se busca en la lista descargada.
    func verPulsera(_ uid: String) -> J {
        candando {
            guard let id = lista.first(where: { J($0.value)["pulsera"].s == uid })?.key else {
                return J(["valida": false, "mensaje": "Pulsera sin entrada"] as [String: Any])
            }
            var r = ver(id).v as? [String: Any] ?? [:]
            if r["mensaje"] as? String == "Entrada ya usada" { r["mensaje"] = "Ya ha entrado" }
            return J(r)
        }
    }

    private func marcarSinGuardar(_ id: String, _ pulsera: String) {
        guard var e = lista[id] else { return }
        e["estado"] = "usado"
        if !pulsera.isEmpty { e["pulsera"] = pulsera }
        lista[id] = e
    }

    func marcar(_ id: String, _ pulsera: String) {
        candando {
            marcarSinGuardar(id, pulsera)
            recientes.append((id, pulsera, Date()))
            guardarLista()
        }
    }

    private func guardarLista() { almacen.guardar("lista", J(lista).texto) }
    private func guardarCola() { almacen.guardar("cola", J(cola).texto) }

    func encolar(_ ref: String, _ id: String, _ pulsera: String) {
        candando {
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "yyyy-MM-dd HH:mm:ss"
            cola.append(["ref": ref, "id": id, "pulsera": pulsera, "ts": f.string(from: Date())])
            guardarCola()
        }
        marcar(id, pulsera)
    }

    /// ¿Esta pulsera es de otra entrada? (en la lista, o puesta sin conexión y sin enviar)
    func pulseraDeOtro(_ pulsera: String, _ id: String) -> Bool {
        candando {
            cola.contains { J($0)["pulsera"].s == pulsera && J($0)["id"].s != id }
                || lista.contains { $0.key != id && J($0.value)["pulsera"].s == pulsera }
        }
    }

    /// Envía lo pendiente. Devuelve los avisos que hay que enseñar (accesos dobles, etc.).
    func enviar(_ api: Api) throws -> String {
        var avisos: [String] = []
        while pendientes > 0 {
            let lote = candando { Array(cola.prefix(100)) }
            let hechas = try api.llamar("puerta_sync", ["items": lote])["hechas"].a
            if hechas.isEmpty { break }
            let refs = Set(hechas.map { $0["ref"].s })
            candando {
                cola.removeAll { refs.contains(J($0)["ref"].s) }
                guardarCola()
            }
            for h in hechas where !h["aviso"].s.isEmpty { avisos.append(h["id"].s + ": " + h["aviso"].s) }
        }
        return avisos.joined(separator: "\n")
    }
}

/// Cobrar cuando se cae la conexión: con la última copia de saldos, un máximo por pulsera y otro
/// por móvil. Las ventas se guardan aquí y se envían solas al volver la red.
final class Cola: @unchecked Sendable {
    private let almacen: Almacen
    private let candado = NSRecursiveLock()
    private var regla = J(nil)
    private var saldos: [String: Any] = [:]
    private var cola: [[String: Any]] = []

    init(_ a: Almacen) {
        almacen = a
        if let c = a.leer("cola") { cola = J.leer(c).v as? [[String: Any]] ?? [] }
        if let r = a.leer("regla") { regla = J.leer(r) }
        if let s = a.leer("saldos") { saldos = J.leer(s).v as? [String: Any] ?? [:] }
    }

    private func candando<T>(_ f: () -> T) -> T { candado.lock(); defer { candado.unlock() }; return f() }

    func configurar(_ r: J) {
        candando { regla = r; almacen.guardar("regla", r.texto) }
    }
    var activo: Bool { candando { regla["activo"].b } }

    func cargarSaldos(_ s: J) {
        candando {
            saldos = s.v as? [String: Any] ?? [:]
            almacen.guardar("saldos", J(saldos).texto)
        }
    }
    /// Al cambiar de puesto, la copia de saldos ya no vale (el regalo no se acepta en todos).
    func olvidarSaldos() { cargarSaldos(J(nil)) }

    var pendientes: Int { candando { cola.count } }

    private func pendiente(_ pulsera: String?) -> Int {
        cola.map { J($0) }.filter { pulsera == nil || $0["pulsera"].s == pulsera }.reduce(0) { $0 + $1["total"].i }
    }

    /// "" si se puede cobrar sin conexión; si no, el motivo.
    func puede(_ pulsera: String, _ importe: Int) -> String {
        candando {
            if !regla["activo"].b { return "Sin conexión no se puede cobrar" }
            guard let s = saldos[pulsera] else { return "Esta pulsera no está en la copia guardada" }
            let ya = pendiente(pulsera)
            if ya + importe > regla["tope"].i { return "Sin conexión hay un máximo de \(regla["tope"].i / 100) € por pulsera" }
            if ya + importe > J(s).i { return "No le llega el saldo" }
            if pendiente(nil) + importe > regla["tope_movil"].i { return "Este móvil tiene demasiadas ventas sin enviar. Busca cobertura." }
            return ""
        }
    }

    func encolar(_ ref: String, _ pulsera: String, _ importe: Int, _ lineas: [[String: Any]]) {
        candando {
            cola.append(["ref": ref, "pulsera": pulsera, "total": importe, "lineas": lineas])
            almacen.guardar("cola", J(cola).texto)
        }
    }

    /// Ajusta la copia cuando se cobra a una pulsera.
    func gastado(_ pulsera: String, _ importe: Int) {
        candando {
            guard let s = saldos[pulsera] else { return }
            saldos[pulsera] = max(0, J(s).i - importe)
            almacen.guardar("saldos", J(saldos).texto)
        }
    }

    /// Envía lo pendiente. Devuelve los céntimos que no se han podido cobrar.
    func enviar(_ api: Api) throws -> Int {
        var falta = 0
        while pendientes > 0 {
            let lote = candando { Array(cola.prefix(50)) }
            let hechas = try api.llamar("venta_sync", ["items": lote])["hechas"].a
            if hechas.isEmpty { break }
            let refs = Set(hechas.map { $0["ref"].s })
            falta += hechas.reduce(0) { $0 + $1["falta"].i }
            candando {
                for v in cola.map({ J($0) }) where refs.contains(v["ref"].s) { gastado(v["pulsera"].s, v["total"].i) }
                cola.removeAll { refs.contains(J($0)["ref"].s) }
                almacen.guardar("cola", J(cola).texto)
            }
        }
        return falta
    }
}
