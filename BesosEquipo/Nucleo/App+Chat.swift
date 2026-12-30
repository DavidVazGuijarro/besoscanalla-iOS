import Foundation

extension App {
    // MARK: - Chat

    var sinLeer: Int {
        canales.filter { c in
            let id = c["id"].s
            return (ultimos[id]?.i ?? 0) > (Int(pref.leer("leido_" + id) ?? "") ?? 0)
        }.count
    }

    func volverDelChat() -> () -> Void {
        { if self.seccion == "venta" && !self.persona.isEmpty && !self.productos.isEmpty { self.carta() } else { self.inicio() } }
    }

    func abrirChats() {
        pedir("novedades", nil, { d in
            self.leerNovedades(d)
            if self.canales.count == 1 { self.chat(self.canales[0], self.volverDelChat()) } else { self.listaChats() }
        })
    }

    func listaChats() {
        nueva("Chats", volverDelChat())
        if canales.isEmpty { texto("Este móvil no tiene ningún chat.", 18, Color_.suave) }
        func peso(_ id: String) -> Int { (pidenAyuda(id).isEmpty ? 0 : 1_000_000_000) + (ultimos[id]?.i ?? 0) }
        for c in canales.sorted(by: { peso($0["id"].s) > peso($1["id"].s) }) {
            let id = c["id"].s
            let nuevo = (ultimos[id]?.i ?? 0) > (Int(pref.leer("leido_" + id) ?? "") ?? 0)
            let pide = !pidenAyuda(id).isEmpty
            opcion(.chat, c["nombre"].s + (pide ? "  · pide ayuda" : (nuevo ? "  · nuevo" : "")), pide ? Color_.rojo : (nuevo ? Color_.verde : Color_.gris), {
                self.chat(c, { self.listaChats() })
            })
        }
    }

    /// Peticiones abiertas (sin coger o en camino) del chat indicado; solo en administración.
    func pidenAyuda(_ canal: String) -> [J] { (ayudas + enCurso).filter { $0["canal"].s == canal } }

    /// Desde el propio chat se contesta a la petición de ayuda.
    private func responderAyuda(_ a: J, _ c: J, _ volver: @escaping () -> Void) -> [Fila] {
        var botones = [("Resuelto", "ayuda_resuelta")]
        if !a["estado"].s.hasPrefix("Va ") { botones = [("Voy yo", "ayuda_atender"), ("Leído", "ayuda_leida")] + botones }
        return [
            Fila(piezas: [.texto(a["motivo"].s + " · " + a["estado"].s)], alto: 30),
            Fila(piezas: botones.map { x in
                .boton(Boton(titulo: x.0, color: x.1 == "ayuda_atender" ? Color_.verde : Color_.gris, tamano: 14, tocar: {
                    if self.ocupado { return }
                    self.pedir(x.1, ["id": a["id"].s], { _ in
                        self.pedir("novedades", nil, { n in
                            self.leerNovedades(n)
                            self.chat(c, volver)
                        })
                    })
                }))
            }, alto: 48)]
    }

    func chat(_ c: J, _ volver: @escaping () -> Void) {
        canalAbierto = c["id"].s
        nueva(c["nombre"].s, volver, identidad: "chat-" + canalAbierto)
        enChat = numero
        ultimoVisto = 0
        pantalla.abajo = true
        let e = Campo("Escribe un mensaje", .frase)
        pantalla.barra = [
            Fila(piezas: ["Voy", "Hecho", "Recibido", "Espera 5 min"].map { r in
                .boton(Boton(titulo: r, color: Color_.gris, tamano: 14, tocar: { self.escribir(r, nil) }))
            }, alto: 48),
            Fila(piezas: [.campo(e), .boton(Boton(titulo: "Enviar", color: Color_.verde, tocar: {
                self.escribir(e.texto.trimmingCharacters(in: .whitespacesAndNewlines), e)
            }), ancho: 100)], alto: 56)]
        pantalla.barra = pidenAyuda(canalAbierto).prefix(2).flatMap { responderAyuda($0, c, volver) } + pantalla.barra
        let aqui = numero
        pedir("chat_leer", ["canal": canalAbierto], { d in
            if aqui != self.numero { return }
            self.pintarMensajes(d)
            if self.ultimoVisto == 0 { self.texto("Todavía no hay mensajes.", 16, Color_.suave) }
            self.pintarPorSalir()
        })
    }

    func escribir(_ t: String, _ e: Campo?) {
        if t.isEmpty { return }
        e?.texto = ""
        meterEnBuzon("chat_enviar", ["canal": canalAbierto, "texto": t, "ref": Api.ref()])
        pintarPorSalir()
    }

    // MARK: - Lo pendiente de salir

    /// Se guarda y sale solo, en orden, cuando hay red; la referencia evita que se repita.
    func meterEnBuzon(_ accion: String, _ cuerpo: [String: Any]) {
        porEnviar.append(["accion": accion, "cuerpo": cuerpo])
        guardarBuzon()
        enviarBuzon()
    }

    func guardarBuzon() { guardar("buzon", J(porEnviar).texto) }

    func pintarPorSalir() {
        if enChat != numero { return }
        quitarPorSalir()
        for x in porEnviar {
            let c = J(x)["cuerpo"]
            if c["canal"].s == canalAbierto {
                pantalla.elementos.append(.globo(cabecera: "Enviando...", texto: c["texto"].s, admin: false))
            }
        }
    }

    private func quitarPorSalir() {
        pantalla.elementos.removeAll { if case .globo(let c, _, _) = $0 { return c == "Enviando..." }; return false }
    }

    func enviarBuzon() {
        if enviandoBuzon || porEnviar.isEmpty || api.token.isEmpty { return }
        enviandoBuzon = true
        let x = J(porEnviar[0])
        let accion = x["accion"].s
        let cuerpo = (porEnviar[0]["cuerpo"] as? [String: Any]) ?? [:]
        dispositivo.fuera(1) {
            var datos = J(nil)
            var error = "", guardarlo = false
            do { datos = try self.api.llamar(accion, cuerpo) }
            catch FalloApi.rechazo(let m, let http, _) {
                // Sin registrar, sin fichar o sin turno: se guarda hasta que se pueda
                if [401, 423, 428, 429].contains(http) { guardarlo = true } else { error = m }
            }
            catch { guardarlo = true }
            self.dispositivo.dentro {
                self.enviandoBuzon = false
                if guardarlo || self.porEnviar.isEmpty { self.pintarAvisos(); self.cambio(); return }
                self.porEnviar.removeFirst()
                self.guardarBuzon()
                self.entregado(accion, J(cuerpo), datos, error)
                self.pintarPorSalir()
                self.pintarAvisos()
                self.cambio()
                self.enviarBuzon()
            }
        }
    }

    private func entregado(_ accion: String, _ cuerpo: J, _ d: J, _ error: String) {
        if !error.isEmpty {
            aviso("No se ha enviado: " + error)
        } else if accion == "ayuda_pedir" {
            if d["repetido"].i == 1 { aviso("Ya has avisado. Espera unos segundos."); return }
            // Mi propio aviso no cuenta como mensaje sin leer
            if !d["canal"].s.isEmpty { guardar("leido_" + d["canal"].s, String(d["ultimo"].i)) }
            aviso("Aviso enviado. Te diremos quién lo lee.")
            cada15()
        } else if enChat == numero && cuerpo["canal"].s == canalAbierto {
            quitarPorSalir()
            pintarMensajes(d)
        }
    }

    func pintarMensajes(_ d: J) {
        var hay = false
        for m in d["mensajes"].a where m["n"].i > ultimoVisto {
            if !hay && ultimoVisto == 0 {
                pantalla.elementos.removeAll { if case .texto(let t, _, _, _) = $0 { return t == "Todavía no hay mensajes." }; return false }
            }
            ultimoVisto = m["n"].i
            hay = true
            let donde = m["donde"].s
            pantalla.elementos.append(.globo(cabecera: m["quien"].s + (donde.isEmpty ? "" : " · " + donde) + " · " + m["hora"].s,
                                             texto: m["texto"].s, admin: m["admin"].b))
        }
        if hay { guardar("leido_" + canalAbierto, String(ultimoVisto)) }
    }

    /// Cada 5 segundos, mientras hay un chat abierto.
    func cada5() {
        if enChat != numero || api.token.isEmpty { return }
        let aqui = numero
        let c: [String: Any] = ["canal": canalAbierto, "desde": ultimoVisto]
        dispositivo.fuera(1) {
            guard let d = try? self.api.llamar("chat_leer", c) else { return }
            self.dispositivo.dentro {
                if aqui == self.numero {
                    self.pintarMensajes(d)
                    self.cambio()
                }
            }
        }
    }

    // MARK: - Ayuda

    func pedirAyuda() {
        nueva("Pedir ayuda", volverDelChat())
        texto("El aviso llega a los móviles de administración con tu puesto y tu nombre.", 16, Color_.suave)
        for m in ["Emergencia médica", "Pelea o agresión", "Fuego"] {
            boton(m, Color_.rojo, {
                self.confirmar("¿Avisar de: \(m)? Si hay peligro, llama además al 112.") { self.enviarAyuda(m) }
            })
        }
        boton("Falta producto", Color_.gris, { self.faltaProducto() })
        for m in ["Problema con un cliente", "Falla el móvil o las pulseras", "Que venga un responsable"] {
            boton(m, Color_.gris, { self.enviarAyuda(m) })
        }
        boton("Otra cosa", Color_.gris, {
            self.preguntar("¿Qué pasa?", .frase) { t in if !t.isEmpty { self.enviarAyuda(t) } }
        })
        if !misAyudas.isEmpty { texto("Tus avisos", 16, Color_.suave) }
        for a in misAyudas {
            texto("\(a["hora"].s) · \(a["motivo"].s)\n\(a["estado"].s)", 18)
            if a["estado"].s != "Resuelto" { boton("Resuelto", Color_.verde, { self.resolver(a["id"].s, false) }) }
        }
    }

    func faltaProducto() {
        nueva("¿Qué falta?", { self.pedirAyuda() })
        var que = seccion == "venta" ? productos.map { $0["nombre"].s } : []
        que += ["Barril", "Hielo", "Vasos", "Cambio"]
        for x in que { boton(x, Color_.gris, { self.enviarAyuda("Falta producto: " + x) }) }
        boton("Otra cosa", Color_.gris, {
            self.preguntar("¿Qué falta?", .frase) { t in if !t.isEmpty { self.enviarAyuda("Falta producto: " + t) } }
        })
    }

    func enviarAyuda(_ motivo: String) {
        aviso("Enviando el aviso...")
        volverDelChat()()
        meterEnBuzon("ayuda_pedir", ["motivo": motivo, "ref": Api.ref()])
    }

    func resolver(_ id: String, _ admin: Bool) {
        if ocupado { return }
        pedir("ayuda_resuelta", ["id": id], { _ in
            self.pedir("novedades", nil, { d in
                self.leerNovedades(d)
                if admin { self.pantallaAyudas() } else { self.pedirAyuda() }
            })
        })
    }

    func pantallaAyudas() {
        nueva("Peticiones de ayuda", { self.inicio() }, identidad: "ayudas")
        if ayudas.isEmpty && enCurso.isEmpty { texto("Nadie está pidiendo ayuda.", 18, Color_.suave) }
        for a in ayudas { fichaAyuda(a, cogida: false) }
        if !enCurso.isEmpty { texto("Ya va alguien", 16, Color_.suave) }
        for a in enCurso { fichaAyuda(a, cogida: true) }
        boton("Historial de incidencias (PDF)", Color_.fondo, {
            self.pedir("incidencias", nil, { d in self.dispositivo.abrirWeb(self.api.base + d["pdf"].s) })
        })
    }

    private func fichaAyuda(_ a: J, cogida: Bool) {
        let id = a["id"].s
        let urgente = !cogida && a["urgente"].b
        texto((urgente ? "URGENTE · " : "") + "\(a["donde"].s): \(a["motivo"].s)", 20, urgente ? Color_.rojo : Color_.texto)
        texto("\(a["persona"].s) · \(a["hora"].s) · \(a["estado"].s)", 15, Color_.suave)
        if !cogida {
            boton("Voy yo", Color_.verde, { self.atenderAyuda("ayuda_atender", id) })
            boton("Leído", Color_.gris, { self.atenderAyuda("ayuda_leida", id) })
        }
        if a["lat"].hay { boton("Ver en el mapa", Color_.gris, { self.dispositivo.abrirMapa(a["lat"].d, a["lon"].d) }) }
        boton("Resuelto", Color_.fondo, { self.resolver(id, true) })
    }

    private func atenderAyuda(_ accion: String, _ id: String) {
        if ocupado { return }
        pedir(accion, ["id": id], { _ in
            self.pedir("novedades", nil, { d in
                self.leerNovedades(d)
                self.pantallaAyudas()
            })
        })
    }

    // MARK: - Novedades

    func leerNovedades(_ d: J) {
        canales = d["canales"].a
        ultimos = d["chat"].o
        ayudas = d["ayuda"].a
        enCurso = d["en_curso"].a
        misAyudas = d["mis_ayudas"].a
        descansos = d["descansos"].a
        pocoStock = d["stock"].a
        pocaBateria = d["baterias"].a
        sinSenal = d["sin_senal"].a
        if d["anuncio"]["id"].hay { mostrarAnuncio(d["anuncio"]) }
        vigilarAlarma()
    }

    // MARK: - Alarma de ayuda (móviles de administración)

    /// Suena hasta que este móvil confirma, o hasta que otro coge el aviso. Si insisten, vuelve a sonar.
    func vigilarAlarma() {
        let confirmadas = pref.leer("oidas") ?? ""
        // Las ayudas (solo administración) y, detrás, los descansos pasados que le toca avisar a este móvil
        let lista = (esAdmin ? ayudas : []) + descansos.filter { $0["avisar"].b }
        func clave(_ a: J) -> String { a["id"].s + ":" + String(a["vez"].i) }
        if !alarmaClave.isEmpty && !lista.contains(where: { clave($0) == alarmaClave }) {
            dispositivo.alarma(false)
            if alarmaAbierta(dialogo?.titulo ?? "") { dialogo = nil }
            alarmaClave = ""
        }
        let sonando = !alarmaClave.isEmpty
        guard let a = lista.first(where: { sonando ? clave($0) == alarmaClave : !confirmadas.contains("|" + clave($0) + "|") }) else { return }
        // Si otra ventana ha tapado la de ayuda, se vuelve a poner
        if sonando && (dialogo != nil || alarmaConfirmando) { return }
        let id = a["id"].s, marca = clave(a)
        if !sonando { alarmaClave = marca; dispositivo.alarma(true) }
        if a["avisar"].b {
            dialogo = Dialogo(titulo: "Fin del descanso", mensaje: "\(a["nombre"].s) lleva \(a["minutos"].i) min de descanso.", opciones: [
                OpcionDialogo(titulo: "Enterado", tocar: {
                    self.dispositivo.alarma(false)
                    self.recordarOida(marca)
                    self.alarmaClave = ""
                    self.vigilarAlarma()
                })])
            return
        }
        let clase = a["emergencia"].b ? "EMERGENCIA" : (a["urgente"].b ? "URGENTE" : "AYUDA")
        dialogo = Dialogo(titulo: "\(clase) \(a["donde"].s)", mensaje: "\(a["motivo"].s)\n\(a["persona"].s) · \(a["hora"].s)", opciones: [
            OpcionDialogo(titulo: "Voy yo", tocar: { self.confirmarAlarma("ayuda_atender", id, marca) }),
            OpcionDialogo(titulo: "Leído", tocar: { self.confirmarAlarma("ayuda_leida", id, marca) })])
    }

    private func alarmaAbierta(_ t: String) -> Bool {
        t == "Fin del descanso" || t.hasPrefix("AYUDA ") || t.hasPrefix("URGENTE ") || t.hasPrefix("EMERGENCIA ")
    }

    private func recordarOida(_ marca: String) {
        guardar("oidas", String(((pref.leer("oidas") ?? "") + "|" + marca + "|").suffix(2000)))
    }

    /// Se calla al pulsar. Si la confirmación no llega al servidor, volverá a sonar.
    func confirmarAlarma(_ accion: String, _ id: String, _ marca: String) {
        dispositivo.alarma(false)
        alarmaConfirmando = true
        dispositivo.fuera(1) {
            var error = "", llego = true
            do { _ = try self.api.llamar(accion, ["id": id]) }
            catch FalloApi.rechazo(let m, _, _) { error = m }
            catch { llego = false }
            self.dispositivo.dentro {
                self.alarmaConfirmando = false
                if llego {
                    self.recordarOida(marca)
                } else {
                    error = "Sin conexión: la confirmación no ha llegado."
                }
                if !error.isEmpty { self.aviso(error) }
                self.alarmaClave = ""
                if llego { self.vigilarAlarma() }
                self.cambio()
            }
        }
    }

    func sonarAviso() {
        dispositivo.vibrar(400)
        dispositivo.sonar(true)
    }

    /// Cada 15 segundos: chat, ayuda, descansos y si la carta ha cambiado.
    func cada15() {
        if api.token.isEmpty { return }
        dispositivo.fuera(1) {
            guard let d = try? self.api.llamar("novedades") else { return }
            self.dispositivo.dentro {
                let habia = self.ayudas.count, leer = self.sinLeer, mudos = self.sinSenal.count
                self.leerNovedades(d)
                if self.ayudas.count > habia || self.sinLeer > leer || self.sinSenal.count > mudos { self.sonarAviso() }
                self.pintarAvisos()
                self.enviarBuzon()
                let m = d["carta"].s
                if !m.isEmpty && m != self.marcaCarta && self.enCarta == self.numero && !self.ocupado { self.actualizarCarta() }
                self.cambio()
            }
        }
    }

    /// Otro móvil ha cambiado la carta (agotado, precio u oferta): se repinta sin perder el pedido.
    func actualizarCarta() {
        let aqui = numero
        dispositivo.fuera(1) {
            guard let d = try? self.api.llamar("venta_datos") else { return }
            self.dispositivo.dentro {
                if aqui != self.numero || self.ocupado { return }
                self.cargarCarta(d)
                self.guardar("carta", d.texto)
                self.carta()
                self.cambio()
            }
        }
    }
}
