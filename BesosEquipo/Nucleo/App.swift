import Foundation

/// La app entera: qué se ve y qué pasa al tocar. Una sola pantalla que se redibuja,
/// igual que la de Android, para que las dos se comporten igual.
final class App {
    static let web = "https://besoscanalla.com"

    let dispositivo: Dispositivo
    let pref: Almacen
    let api: Api
    let puerta: Puerta
    let cola: Cola

    var pantalla = Pantalla()
    var numero = 0                      // cambia cada vez que se pinta una pantalla nueva
    var dialogo: Dialogo? = nil
    var alarmaClave = ""                // petición de ayuda que está sonando
    var alarmaConfirmando = false
    var mensaje = ""                    // aviso breve que se quita solo
    private var numeroMensaje = 0
    var cambio: () -> Void = {}

    var sol = false
    var vueltas = 0
    var intentada = 0
    var saldosDe = Date.distantPast
    var bateria = 100
    var cargando = false
    var sinRelevo = ""                  // quién está marcando un descanso sin relevo
    var prueba = false                  // modo prueba: hay pulseras inventadas
    var seccion = "", nombre = ""       // nombre del puesto
    var bloqueado = false, enTurno = false
    var persona = "", desde = ""        // quién ha fichado en este móvil
    var titular = ""                    // dueño del móvil que está en descanso
    var avisoVisto = false, puedeRecargar = false
    var pinRecordado = false               // este móvil ya no pide el PIN maestro
    var numeroTrabajador = ""
    var trabajadoS = 0, descansoS = 0      // jornada abierta
    var horasDesde = Date()
    var esAdmin = false, enApoyo = false   // móvil de administración; y si está echando una mano en un puesto
    var ultimaTxn = "", ultimaRecarga = ""   // para deshacer una recarga mal apuntada
    var ultimaConTarjeta = false
    var ultimaHora = Date.distantPast
    var recargaFuera: (() -> Void)? = nil   // recargando desde un móvil que no es de recargas
    var porEnviar: [[String: Any]] = []     // mensajes y avisos que aún no han salido
    var enviandoBuzon = false
    var enCurso: [J] = [], misAyudas: [J] = []
    var ocupado = false
    var sinRedHasta = Date.distantPast  // tras un corte, la puerta usa la lista guardada sin hacer esperar
    var haciendo = ""
    var esperando: ((String) -> Void)? = nil
    var ultimoQr = "", ultimoQrCuando = Date.distantPast

    // Chat, ayuda y novedades
    var canales: [J] = [], ayudas: [J] = [], descansos: [J] = [], pocoStock: [J] = [], pocaBateria: [J] = [], sinSenal: [J] = []
    var ultimos: [String: J] = [:]
    var enCarta = 0, enChat = 0
    var canalAbierto = "", marcaCarta = "", categoria = ""
    var conVales = false
    var anuncioAbierto = ""
    var ultimoVisto = 0

    // Pedido del puesto
    var productos: [J] = []
    var cajaAbierta = J(nil)
    var pedido: [String: Int] = [:]
    var ordenPedido: [String] = []

    init(_ dispositivo: Dispositivo, pref: Almacen, puerta: Almacen, ventas: Almacen) {
        self.dispositivo = dispositivo
        self.pref = pref
        self.puerta = Puerta(puerta)
        self.cola = Cola(ventas)
        api = Api(pref.leer("web") ?? App.web)
        api.token = pref.leer("token") ?? ""
        sol = pref.leer("sol") == "1"
        seccion = pref.leer("seccion") ?? ""
        esAdmin = pref.leer("admin").map { $0 == "1" } ?? (seccion == "admin")
        enApoyo = pref.leer("apoyo") == "1"
        pinRecordado = pref.leer("pin_recordado") == "1"
        nombre = pref.leer("puesto") ?? ""
        persona = pref.leer("persona") ?? ""
        titular = pref.leer("titular") ?? ""
        desde = pref.leer("desde") ?? ""
        avisoVisto = pref.leer("aviso") == "1"
        puedeRecargar = pref.leer("recargas") == "1"
        porEnviar = (J.leer(pref.leer("buzon") ?? "").v as? [[String: Any]]) ?? []
        prueba = pref.leer("prueba") == "1"
    }

    func arrancar() {
        leerBateria()
        if api.token.isEmpty {
            registrar()
        } else {
            inicio()
            pedir("sesion", nil, { d in
                // Si desde el panel se ha quitado el puesto, se vuelve a la pantalla de elegir
                let cambia = d["seccion"].s != self.seccion || self.nombreDe(d) != self.persona || d["titular"].s != self.titular
                self.guardarPersona(d)
                self.leerPrueba(d)
                if cambia {
                    self.guardarSeccion(d)
                    self.inicio()
                }
            }, sinRed: { self.aviso("Sin conexión") })
        }
        cambio()
    }

    /// Todo lo que toca la persona pasa por aquí, para que la pantalla se entere.
    func tocar(_ f: () -> Void) {
        f()
        cambio()
    }

    // MARK: - Piezas de pantalla

    func nueva(_ titulo: String, _ volver: (() -> Void)?, identidad: String? = nil) {
        if !titulo.isEmpty { haciendo = "Pantalla: " + titulo }
        numero += 1
        if esperando != nil { dispositivo.dejarDeLeer() }
        esperando = nil
        var p = Pantalla()
        p.identidad = identidad ?? "p\(numero)"
        p.titulo = titulo
        p.volver = volver ?? (titulo.isEmpty || titulo == "Cobrando..." ? nil : salidaPrincipal())
        let quien = persona.isEmpty ? "" : persona + (cubriendo ? " (cubre a \(titular))" : "")
        p.sub = seccion == "venta" && !nombre.isEmpty && titulo != nombre ? nombre + (quien.isEmpty ? "" : " · ") + quien : quien
        pantalla = p
        pintarAvisos()
    }

    /// A dónde lleva la flecha en las pantallas principales: a administración, si el móvil puede.
    func salidaPrincipal() -> (() -> Void)? {
        let puesto = ["venta", "puerta", "recargas"].contains(seccion)
        if !enApoyo && !(pinRecordado && puesto) { return nil }
        return {
            if !self.pedido.isEmpty { self.aviso("Cobra o vacía el pedido antes de salir") }
            else if self.enApoyo { self.salirApoyo() }
            else { self.cambiarSeccion() }
        }
    }

    func leerHoras(_ d: J) {
        let p = d["persona"]
        numeroTrabajador = p["numero"].s
        trabajadoS = p["trabajado"].i
        descansoS = p["descanso"].i
        horasDesde = Date()
    }

    var lineaHoras: String {
        if persona.isEmpty || numeroTrabajador.isEmpty { return "" }
        func d(_ s: Int) -> String { let m = s / 60; return m < 60 ? "\(m) min" : "\(m / 60) h \(m % 60) min" }
        return "Nº \(numeroTrabajador) · Trabajado \(d(trabajadoS + Int(Date().timeIntervalSince(horasDesde)))) · Descanso \(d(descansoS))"
    }

    func atras() {
        if ocupado { return }
        pantalla.volver?()
    }

    /// Tiras bajo la cabecera: sin enviar, batería, ayuda, stock y mensajes.
    func pintarAvisos() {
        if pantalla.sinCabecera { return }
        refrescarMosaico()
        var t: [Tira] = []
        if prueba { t.append(Tira(texto: "MODO PRUEBA: estos cobros no son de verdad", color: Color_.morado, tocar: nil)) }
        if cola.pendientes > 0 { t.append(Tira(texto: "\(cola.pendientes) ventas sin enviar", color: Color_.ambar, tocar: nil)) }
        if bateria <= 20 && !cargando { t.append(Tira(texto: "Batería al \(bateria) %: pon el móvil a cargar", color: Color_.rojo, tocar: nil)) }
        if !porEnviar.isEmpty { t.append(Tira(texto: "\(porEnviar.count) mensajes sin enviar: saldrán solos al haber cobertura", color: Color_.ambar, tocar: nil)) }
        for a in misAyudas where a["estado"].s != "Resuelto" {
            t.append(Tira(texto: "Tu aviso: \(a["motivo"].s) · \(a["estado"].s)", color: Color_.azul, tocar: { self.pedirAyuda() }))
        }
        for a in ayudas {
            t.append(Tira(texto: "AYUDA \(a["donde"].s): \(a["motivo"].s)", color: Color_.rojo, tocar: { self.pantallaAyudas() }))
        }
        if let x = sinSenal.first {
            let mas = sinSenal.count > 1 ? " y \(sinSenal.count - 1) más" : ""
            t.append(Tira(texto: "SIN SEÑAL: \(x["donde"].s) (\(x["minutos"].i) min)\(mas)", color: Color_.rojo, tocar: { self.pantallaMoviles() }))
        }
        if let d = descansos.first {
            let mas = descansos.count > 1 ? " y \(descansos.count - 1) más" : ""
            t.append(Tira(texto: "Descanso largo: \(d["nombre"].s) (\(d["minutos"].i) min)\(mas)", color: Color_.ambar, tocar: nil))
        }
        if let b = pocaBateria.first {
            let mas = pocaBateria.count > 1 ? " y \(pocaBateria.count - 1) más" : ""
            t.append(Tira(texto: "Batería baja: \(b["donde"].s) \(b["bateria"].i) %\(mas)", color: Color_.rojo, tocar: { self.pantallaMoviles() }))
        }
        if let x = pocoStock.first {
            let mas = pocoStock.count > 1 ? " y \(pocoStock.count - 1) más" : ""
            t.append(Tira(texto: "Queda poco: \(x["nombre"].s) (\(x["donde"].s)) " + (x["minutos"].hay ? "para \(x["minutos"].i) min" : "quedan \(x["quedan"].i)") + mas, color: Color_.ambar, tocar: { self.pantallaStock() }))
        }
        if enChat != numero && sinLeer > 0 && (!persona.isEmpty || esAdmin) {
            t.append(Tira(texto: "Mensajes nuevos en el chat", color: Color_.azul, tocar: { self.abrirChats() }))
        }
        pantalla.avisos = t
    }

    @discardableResult
    func texto(_ t: String, _ tam: Int, _ color: UInt32 = Color_.texto, centrado: Bool = false) -> Int {
        pantalla.elementos.append(.texto(t, tam: tam, color: color, centrado: centrado))
        return pantalla.elementos.count - 1
    }

    func boton(_ t: String, _ color: UInt32, _ al: @escaping () -> Void) {
        pantalla.elementos.append(.boton(Boton(titulo: t, color: color, tamano: color == Color_.fondo ? 15 : 18, tocar: al)))
    }

    func botonConLetra(_ t: String, _ color: UInt32, _ letra: UInt32, _ al: @escaping () -> Void) {
        pantalla.elementos.append(.boton(Boton(titulo: t, color: color, colorTexto: letra, tocar: al)))
    }

    /// Fila de menú: icono a la izquierda.
    func opcion(_ icono: Icono, _ t: String, _ color: UInt32, _ al: @escaping () -> Void) {
        pantalla.elementos.append(.boton(Boton(titulo: t, color: color, icono: icono, tocar: al)))
    }

    func campo(_ pista: String, _ tipo: TipoCampo) -> Campo {
        let c = Campo(pista, tipo)
        pantalla.elementos.append(.campo(c))
        return c
    }

    /// Teclado numérico propio, grande; el número se ve tapado.
    func teclado(_ pista: String) -> Campo { campo(pista, .teclado) }

    func fila(_ piezas: [Pieza], _ alto: Int) {
        pantalla.elementos.append(.fila(Fila(piezas: piezas, alto: alto)))
    }

    func filaImporte(_ que: String, _ centimos: Int) {
        pantalla.elementos.append(.importe(que, centimos))
    }

    func aviso(_ t: String) {
        mensaje = t
        numeroMensaje += 1
        let n = numeroMensaje
        dispositivo.despues(3.5) {
            if n == self.numeroMensaje {
                self.mensaje = ""
                self.cambio()
            }
        }
    }

    /// Pantalla completa en verde o rojo, con sonido. Si ha ido bien sigue sola.
    func resultado(_ bien: Bool, _ grande: String, _ detalle: String, _ seguir: @escaping () -> Void) {
        nueva("", seguir)
        pantalla.sinCabecera = true
        pantalla.avisos = []
        pantalla.fondo = bien ? Color_.verde : Color_.rojo
        pantalla.centrada = true
        pantalla.elementos.append(.icono(bien ? .bien : .mal, tam: 120, color: Color_.blancoFijo))
        texto(grande, 34, Color_.blancoFijo, centrado: true)
        texto(detalle, 22, Color_.blancoFijo, centrado: true)
        boton(bien ? "Seguir" : "Volver", 0x55000000, seguir)
        dispositivo.vibrar(bien ? 120 : 600)
        dispositivo.sonar(bien)
        if bien {
            let aqui = numero
            dispositivo.despues(2.5) {
                if aqui == self.numero && !self.ocupado { self.tocar(seguir) }
            }
        }
    }

    func confirmar(_ pregunta: String, _ si: @escaping () -> Void) {
        dialogo = Dialogo(titulo: pregunta, opciones: [OpcionDialogo(titulo: "Sí", tocar: si), OpcionDialogo(titulo: "No", tocar: nil)])
    }

    func preguntar(_ titulo: String, _ tipo: TipoCampo, _ al: @escaping (String) -> Void) {
        let c = Campo("", tipo)
        dialogo = Dialogo(titulo: titulo, campo: c, opciones: [
            OpcionDialogo(titulo: "Aceptar", tocar: { al(c.texto.trimmingCharacters(in: .whitespacesAndNewlines)) }),
            OpcionDialogo(titulo: "Cancelar", tocar: nil)])
    }

    func elegirDialogo(_ o: OpcionDialogo) {
        tocar {
            dialogo = nil
            o.tocar?()
        }
    }

    static func euros(_ c: Int) -> String {
        "\(c < 0 ? "-" : "")\(abs(c / 100)),\(String(format: "%02d", abs(c % 100))) €"
    }
    func euros(_ c: Int) -> String { App.euros(c) }

    func guardar(_ k: String, _ v: String?) { pref.guardar(k, v) }

    func leerPrueba(_ d: J) {
        if !d["prueba"].hay { return }
        prueba = d["prueba"].b
        guardar("prueba", prueba ? "1" : "0")
    }

    func cambiarTema(_ repintar: () -> Void) {
        sol = !sol
        guardar("sol", sol ? "1" : "0")
        repintar()
    }

    // MARK: - Conexión

    func pedir(_ accion: String, _ cuerpo: [String: Any]?, _ bien: @escaping (J) -> Void, sinRed: (() -> Void)? = nil) {
        if let r = haciendo.range(of: " · ") { haciendo = String(haciendo[..<r.lowerBound]) }
        haciendo += " · " + accion
        ocupado = true
        dispositivo.fuera(0) {
            var datos = J(nil)
            var fallo: FalloApi? = nil
            do { datos = try self.api.llamar(accion, cuerpo) }
            catch let e as FalloApi { fallo = e }
            catch { fallo = .sinRed(error.localizedDescription) }
            self.dispositivo.dentro {
                self.ocupado = false
                if let f = fallo { self.fallado(f, sinRed) } else { bien(datos) }
                self.cambio()
            }
        }
    }

    private func fallado(_ f: FalloApi, _ sinRed: (() -> Void)?) {
        switch f {
        case .rechazo(let m, let http, _):
            if http == 401 {
                olvidar()
                aviso(m)
                registrar()
            } else if http == 428 {
                soltarPersona()
                aviso(m)
                inicio()
            } else if http == 412 {
                recordarPin(false)   // se ha quitado desde el panel o se ha cambiado el PIN
                aviso(m)
                inicio()
            } else if http == 423 {
                enTurno = false
                turno()
            } else {
                resultado(false, "No se puede", m, { self.inicio() })
            }
        case .sinRed:
            if let s = sinRed { s() } else { aviso("Sin conexión. Inténtalo de nuevo.") }
        }
    }

    /// Operaciones con dinero: si se corta la conexión no se sabe si han llegado, así que se
    /// reintenta con la misma referencia y el servidor no la repite.
    func operacion(_ accion: String, _ cuerpo: [String: Any], _ bien: @escaping (J) -> Void, _ dejar: @escaping () -> Void) {
        pedir(accion, cuerpo, bien, sinRed: {
            self.dialogo = Dialogo(titulo: "Sin conexión",
                mensaje: "No se sabe si la operación ha llegado. Reintenta: no se cobrará ni recargará dos veces.",
                opciones: [
                    OpcionDialogo(titulo: "Reintentar", tocar: { self.operacion(accion, cuerpo, bien, dejar) }),
                    OpcionDialogo(titulo: "Dejarlo", tocar: {
                        self.aviso("Comprueba el saldo o la lista de ventas antes de repetir")
                        dejar()
                    })])
        })
    }

    /// Pide una pulsera: se acerca al móvil o, si falla, se escribe su código.
    /// En iPhone la lectura abre una ventana del sistema, así que solo se abre sola donde es lo único que se puede hacer.
    /// escribir: dejar teclear el código si no se lee. En la puerta no: hay que llevar la pulsera.
    func esperarPulsera(sola: Bool, escribir: Bool = true, _ al: @escaping (String) -> Void) {
        if !dispositivo.hayNFC { texto("Este móvil no tiene NFC: no puede leer pulseras.", 16, Color_.rojo) }
        esperando = al
        if dispositivo.hayNFC { opcion(.tarjeta, "Leer pulsera", Color_.verde, { self.leer() }) }
        if prueba {
            for (codigo, que) in [("PRUEBA1", "Pulsera de prueba con 50 €"), ("PRUEBA2", "Pulsera de prueba con 2 €"), ("PRUEBA3", "Pulsera de prueba sin saldo")] {
                opcion(.tarjeta, que, Color_.gris, {
                    if self.ocupado { return }
                    self.esperando = nil
                    al(codigo)
                })
            }
        }
        if escribir { boton("Escribir el código de la pulsera", Color_.gris, {
            self.preguntar("Código de la pulsera", .codigo) { t in
                if t.isEmpty { return }
                self.esperando = nil
                al(t.uppercased())
            }
        }) }
        if sola && dispositivo.hayNFC && !prueba { leer() }
    }

    func leer() {
        let aqui = numero
        dispositivo.leerPulsera { uid in
            if aqui != self.numero || self.ocupado { return }
            guard let quien = self.esperando else { return }
            self.esperando = nil
            self.dispositivo.vibrar(60)
            self.tocar { quien(uid) }
        }
    }

    // MARK: - Latidos (los mueve el aparato)

    /// Cada 30 segundos: enviar lo pendiente.
    func cada30() {
        if api.token.isEmpty { return }
        vueltas += 1
        // La puerta: la lista cada minuto, y lo pendiente en cuanto haya red
        if seccion == "puerta" && (vueltas % 2 == 0 || puerta.pendientes > 0) { actualizarPuerta(false, callado: true) }
        if cola.pendientes > 0 { enviarVentas() }
        enviarBuzon()
        if seccion == "venta" && cola.activo && Date().timeIntervalSince(saldosDe) > 300 { copiarSaldos() }
    }

    func leerBateria() {
        let b = dispositivo.bateria()
        if b.nivel < 0 { return }
        bateria = b.nivel
        cargando = b.cargando
        api.bateria = b.nivel
    }

    /// El permiso de recargas se puede dar o quitar en el panel con la jornada ya empezada.
    func mirarRecargas(_ d: J) {
        if d["pin_recordado"].hay { recordarPin(d["pin_recordado"].b) }
        let p = d["persona"]
        if p.hay && !persona.isEmpty { leerHoras(d) }
        if !p.hay || p["nombre"].s.isEmpty || enApoyo || persona.isEmpty || p["recargas"].b == puedeRecargar { return }
        puedeRecargar = p["recargas"].b
        guardar("recargas", puedeRecargar ? "1" : "0")
        aviso(puedeRecargar ? "Ya puedes recargar pulseras" : "Ya no tienes permiso de recargas")
    }

    /// Cada minuto: batería, posición y si desde el panel se ha cerrado la jornada.
    func cada60() {
        leerBateria()
        pintarAvisos()
        cambio()
        if api.token.isEmpty { return }
        let fichado = !persona.isEmpty && avisoVisto && !enApoyo
        var c: [String: Any] = [:]
        if fichado, let p = dispositivo.posicion { c = ["lat": p.lat, "lon": p.lon, "precision": p.precision] }
        dispositivo.fuera(0) {
            guard let d = try? self.api.llamar(fichado ? "ubicacion" : "sesion", c) else { return }
            self.dispositivo.dentro {
                if fichado && !self.ocupado && !self.persona.isEmpty && self.nombreDe(d).isEmpty {
                    self.soltarPersona()
                    self.titular = d["titular"].s
                    self.inicio()
                }
                self.leerPrueba(d)
                self.mirarRecargas(d)
                self.cambio()
            }
        }
    }
}
