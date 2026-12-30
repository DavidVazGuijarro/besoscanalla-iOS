import Foundation

extension App {
    // MARK: - Puerta

    func abrirPuerta() {
        escanear()
        actualizarPuerta(false)
    }

    /// Envía lo pendiente y descarga la lista, sin tapar la cámara.
    /// callado: la de cada minuto, que va por detrás y no avisa si no hay red.
    func actualizarPuerta(_ avisar: Bool, callado: Bool = false) {
        dispositivo.fuera(callado ? 1 : 0) {
            var t = ""
            var baja = false, sinRed = false
            do {
                let avisos = try self.puerta.enviar(self.api)
                let pedida = Date()
                self.puerta.cargar(try self.api.llamar("puerta_lista")["entradas"].a, pedida: pedida)
                t = !avisos.isEmpty ? "Revisar:\n" + avisos : (avisar ? "Lista al día: \(self.puerta.entradas) entradas" : "")
            } catch {
                if case FalloApi.rechazo(_, let http, _) = error { baja = http == 401 }
                sinRed = !baja
                t = baja ? "Este móvil ya no está registrado"
                    : (callado ? "" : "Sin conexión: se usa la lista guardada (\(self.puerta.entradas) entradas)")
            }
            self.dispositivo.dentro {
                if baja {   // la cola de accesos se conserva
                    self.olvidar()
                    self.aviso(t)
                    self.registrar()
                } else {
                    if !sinRed { self.sinRedHasta = .distantPast }
                    if !t.isEmpty { self.aviso(t) }
                }
                self.cambio()
            }
        }
    }

    func escanear() {
        nueva("Lee la entrada", nil, identidad: "escanear\(numero)")
        pantalla.turno = true
        texto("Apunta al QR para ponerle la pulsera, o lee la que ya lleve", 16, Color_.claro)
        if puerta.pendientes > 0 { texto("\(puerta.pendientes) accesos sin enviar", 16, 0xFFFFC14D) }
        esperando = { uid in self.volverAEntrar(uid) }
        pantalla.elementos.append(.escaner)
        if dispositivo.hayNFC { opcion(.tarjeta, "Leer pulsera", Color_.verde, { self.leer() }) }
        boton("Escribir el número de entrada", Color_.gris, {
            self.preguntar("Número de entrada", .codigo) { t in
                if !t.isEmpty { self.entrada(Puerta.idDeQr(t.uppercased())) }
            }
        })
        boton("Consultar saldo de una pulsera", Color_.gris, { self.consultarSaldo { self.escanear() } })
        boton("Enviar pendientes y actualizar lista", Color_.gris, { self.actualizarPuerta(true) })
        pie()
    }

    /// Lo que ve la cámara. Se ignora el mismo código repetido en los siguientes segundos.
    func qrLeido(_ qr: String) {
        if ocupado || dialogo != nil { return }
        if qr == ultimoQr && Date().timeIntervalSince(ultimoQrCuando) < 3 { return }
        ultimoQr = qr
        ultimoQrCuando = Date()
        tocar { entrada(Puerta.idDeQr(qr)) }
    }

    func volverAEntrar(_ uid: String) {
        let otra = { self.escanear() }
        if Date() < sinRedHasta { pulseraAqui(uid, otra); return }
        pedir("pulsera_puerta", ["pulsera": uid], { d in
            if !d["id"].s.isEmpty { self.puerta.marcar(d["id"].s, uid) }
            self.resultado(d["valida"].b, d["mensaje"].s, (d["nombre"].s + "\n" + d["tipo"].s).trimmingCharacters(in: .newlines), otra)
        }, sinRed: {
            self.sinRedHasta = Date().addingTimeInterval(30)
            self.pulseraAqui(uid, otra)
        })
    }

    /// Sin conexión: la pulsera se busca en la lista descargada y el acceso se apunta para enviarlo luego.
    func pulseraAqui(_ uid: String, _ otra: @escaping () -> Void) {
        let d = puerta.verPulsera(uid)
        let quien = (d["nombre"].s + "\n" + d["tipo"].s).trimmingCharacters(in: .newlines)
        if !d["valida"].b { resultado(false, d["mensaje"].s, quien, otra); return }
        puerta.encolar(Api.ref(), d["id"].s, uid)
        resultado(true, "Puede pasar", (quien + "\nSin conexión: guardado en el móvil").trimmingCharacters(in: .newlines), otra)
    }

    func entrada(_ id: String) {
        let aqui = numero
        if Date() < sinRedHasta {
            mostrarEntrada(id, puerta.ver(id), true)
            return
        }
        pedir("entrada_ver", ["qr": id], { d in
            if aqui == self.numero { self.mostrarEntrada(id, d, false) }
        }, sinRed: {
            self.sinRedHasta = Date().addingTimeInterval(30)
            if aqui == self.numero { self.mostrarEntrada(id, self.puerta.ver(id), true) }
        })
    }

    func mostrarEntrada(_ id: String, _ d: J, _ sinRed: Bool) {
        let otra = { self.escanear() }
        let quien = (d["nombre"].s + "\n" + d["tipo"].s).trimmingCharacters(in: .newlines)
        if !d["valida"].b {
            resultado(false, d["mensaje"].s, quien + "\n" + id, otra)
            return
        }
        nueva(sinRed ? "Entrada válida (sin conexión)" : "Entrada válida", otra)
        pantalla.fondo = Color_.verde
        dispositivo.vibrar(80)
        texto(quien, 22, Color_.blancoFijo)
        let suya = d["pulsera"].s   // puesta desde casa: se entra con esa
        texto(suya.isEmpty ? "Acerca la pulsera nueva al móvil" : "Ya tiene pulsera: que acerque la suya", 26, Color_.blancoFijo)
        esperarPulsera(sola: true, escribir: false) { uid in
            if !suya.isEmpty && uid != suya {
                self.resultado(false, "Esa no es su pulsera", "Si la ha perdido, que un admin se la cambie.", otra)
                return
            }
            self.acceso(id, uid, sinRed)
        }
    }

    func acceso(_ id: String, _ uid: String, _ sinRed: Bool) {
        let ref = Api.ref()
        let otra = { self.escanear() }
        let guardarAqui = {
            if self.puerta.pulseraDeOtro(uid, id) {
                self.resultado(false, "Pulsera repetida", "Ya está puesta a otra persona. Usa otra.", otra)
                return
            }
            self.puerta.encolar(ref, id, uid)
            self.resultado(true, "Adelante", "Guardado en el móvil. Se enviará al volver la conexión.", otra)
        }
        if sinRed { guardarAqui(); return }
        pedir("entrada_vincular", ["ref": ref, "ticket_id": id, "pulsera": uid], { _ in
            self.puerta.marcar(id, uid)
            self.resultado(true, "Adelante", "Pulsera puesta", otra)
        }, sinRed: guardarAqui)
    }

    // MARK: - Recargas

    func recargas() {
        let fuera = seccion != "recargas" ? recargaFuera : nil
        nueva(fuera != nil ? "Recargar pulsera" : "Recargas y saldo", fuera, identidad: "recargas")
        pantalla.turno = fuera == nil
        texto("Acerca la pulsera al móvil", 28)
        esperarPulsera(sola: false) { uid in self.monedero(uid) }
        if !ultimaTxn.isEmpty && Date().timeIntervalSince(ultimaHora) < 15 * 60 {
            boton("Deshacer la última recarga (\(ultimaRecarga))", Color_.gris, { self.deshacerRecarga({ self.recargas() }) })
        }
        if fuera != nil { return }
        boton("Mi caja de hoy", Color_.gris, { self.ficha("cierre", nil, { self.recargas() }) })
        if !enApoyo { boton("Terminar turno", Color_.gris, {
            if self.ocupado { return }
            self.pedir("turno_fin", nil, { _ in
                self.enTurno = false
                self.turno()
            })
        }) }
        pie()
    }

    /// Pantalla de PIN de la persona que va a recargar.
    func turno() {
        let fuera = seccion != "recargas" ? recargaFuera : nil
        nueva("Recargas: " + persona, fuera)
        let pin = teclado("Introduce tu DNI")
        boton("Entrar", Color_.rojo, {
            if self.ocupado { return }
            self.pedir("turno", ["pin": pin.texto], { _ in
                self.enTurno = true
                self.recargas()
            })
        })
        if fuera == nil { pie() }
    }

    func monedero(_ uid: String) {
        let volver = { self.recargas() }
        pedir("pulsera_ver", ["pulsera": uid], { d in
            self.nueva(d["nombre"].s, volver)
            self.texto(self.euros(d["saldo"].i + d["regalo"].i), 44)
            self.texto("¿Cuánto quiere recargar?", 18, Color_.claro)
            var piezas: [Pieza] = [5, 10, 20, 30, 50].map { e in
                Pieza.boton(Boton(titulo: "\(e) €", color: Color_.verde, tamano: 28, tocar: { self.recargar(uid, String(e), volver) }))
            }
            piezas.append(.boton(Boton(titulo: "Otra cantidad", color: Color_.gris, tocar: {
                self.preguntar("¿Cuántos euros?", .decimal) { t in if !t.isEmpty { self.recargar(uid, t, volver) } }
            })))
            for i in stride(from: 0, to: piezas.count, by: 2) { self.fila(Array(piezas[i..<i + 2]), 92) }
            if self.seccion != "recargas" { return }
            self.boton("Devolver el efectivo que sobra", Color_.gris, {
                self.confirmar("¿Devolver en efectivo lo que queda?") {
                    self.operacion("devolver", ["ref": Api.ref(), "pulsera": uid], { r in
                        self.resultado(true, r["msg"].s, "", volver)
                    }, volver)
                }
            })
        })
    }

    /// Segundo paso: cómo ha pagado. Pulsar el botón es la confirmación.
    func recargar(_ uid: String, _ tecleado: String, _ volver: @escaping () -> Void) {
        if ocupado { return }
        let cuanto = tecleado.replacingOccurrences(of: ".", with: ",")
        nueva("Recargar \(cuanto) €", { self.monedero(uid) })
        texto("\(cuanto) €", 44)
        texto("Cobra primero y pulsa cómo ha pagado.", 18, Color_.claro)
        for metodo in ["efectivo", "tarjeta"] {
            let tarjeta = metodo == "tarjeta"
            fila([.boton(Boton(titulo: tarjeta ? "Cobrado con tarjeta" : "Cobrado en efectivo", color: tarjeta ? Color_.azul : Color_.verde, tamano: 22, tocar: {
                self.operacion("recargar", ["ref": Api.ref(), "pulsera": uid, "importe": cuanto, "metodo": metodo], { d in
                    self.ultimaTxn = d["txn"].s
                    self.ultimaRecarga = "\(cuanto) €"
                    self.ultimaConTarjeta = tarjeta
                    self.ultimaHora = Date()
                    self.resultado(true, "Recargado \(cuanto) €", "Saldo " + self.euros(d["saldo"].i + d["regalo"].i), volver)
                }, volver)
            }))], 104)
        }
        texto("Con tarjeta: espera a que el datáfono diga que está aceptado.", 16, Color_.suave)
    }

    func deshacerRecarga(_ volver: @escaping () -> Void) {
        confirmar("¿Deshacer la recarga de \(ultimaRecarga)? " + (ultimaConTarjeta ? "Anula también el cobro en el datáfono." : "Devuélvele el dinero.")) {
            self.operacion("recarga_deshacer", ["ref": Api.ref(), "txn": self.ultimaTxn], { d in
                self.ultimaTxn = ""
                self.resultado(true, "Recarga deshecha", "Saldo " + self.euros(d["saldo"].i + d["regalo"].i), volver)
            }, volver)
        }
    }

    // MARK: - Consultar saldo

    /// Solo mirar lo que queda en una pulsera; no cobra ni cambia nada.
    func consultarSaldo(_ volver: @escaping () -> Void) {
        nueva("Consultar saldo", volver)
        texto("Acerca la pulsera al móvil", 28)
        esperarPulsera(sola: true) { uid in
            self.pedir("saldo_ver", ["pulsera": uid], { d in
                self.nueva("Saldo", volver)
                let regalo = d["regalo"].i
                if !d["nombre"].s.isEmpty { self.texto(d["nombre"].s, 20, Color_.claro) }
                self.texto(self.euros(d["saldo"].i + regalo), 52)
                if regalo > 0 { self.texto("\(self.euros(d["saldo"].i)) suyos y \(self.euros(regalo)) de regalo", 17, Color_.suave) }
                if self.esAdmin { self.boton("Regalar saldo", Color_.gris, { self.regalar(uid, volver) }) }
                self.pintarMovimientos(d["movimientos"], uid, volver)
                // Los botones van fijos abajo para no tener que bajar hasta el final
                self.pantalla.barra = [Fila(piezas: [
                    .boton(Boton(titulo: "Otra pulsera", color: Color_.gris, tocar: { self.consultarSaldo(volver) })),
                    .boton(Boton(titulo: "Volver", color: Color_.verde, tocar: volver))], alto: 68)]
            })
        }
    }

    /// Las últimas cosas que ha hecho la pulsera, lo más nuevo arriba.
    func pintarMovimientos(_ lista: J, _ uid: String, _ volver: @escaping () -> Void) {
        if !lista.hay { return }
        let l = lista.a
        texto(l.isEmpty ? "Sin movimientos todavía" : "Últimos movimientos", 16, Color_.suave)
        for m in l {
            let anulado = m["anulado"].b
            let importe = m["importe"].i
            let donde = m["donde"].s, detalle = m["detalle"].s
            pantalla.elementos.append(.movimiento(
                que: m["que"].s + (donde.isEmpty ? "" : " · " + donde),
                detalle: m["cuando"].s + (detalle.isEmpty ? "" : " · " + detalle),
                cuanto: (importe > 0 && !anulado ? "+" : "") + euros(importe),
                color: anulado ? Color_.suave : (importe < 0 ? Color_.texto : 0xFF5BD68A),
                tachado: anulado))
            let venta = m["id"].s, hasta = m["devolvible"].i
            if esAdmin && hasta > 0 {
                boton("Devolver (\(euros(hasta)))", Color_.fondo, { self.devolver(uid, venta, hasta, volver) })
            }
        }
    }

    /// La organización devuelve una venta, entera o en parte, cuando sea.
    func devolver(_ uid: String, _ venta: String, _ hasta: Int, _ volver: @escaping () -> Void) {
        teclearPin("PIN para devolver") { pin in
            self.preguntar("Euros a devolver (vacío: los \(self.euros(hasta)))", .decimal) { importe in
                self.preguntar("Motivo", .frase) { motivo in
                    self.operacionAdmin("admin_devolver", ["ref": Api.ref(), "pin": pin, "pulsera": uid, "txn": venta, "importe": importe, "motivo": motivo], volver)
                }
            }
        }
    }

    func regalar(_ uid: String, _ volver: @escaping () -> Void) {
        teclearPin("PIN para regalar") { pin in
            self.preguntar("Euros de regalo", .decimal) { importe in
                self.preguntar("Motivo", .frase) { motivo in
                    self.operacionAdmin("admin_regalar", ["ref": Api.ref(), "pin": pin, "pulsera": uid, "importe": importe, "motivo": motivo], volver)
                }
            }
        }
    }

    func operacionAdmin(_ accion: String, _ cuerpo: [String: Any], _ volver: @escaping () -> Void) {
        let otra = { self.consultarSaldo(volver) }
        operacion(accion, cuerpo, { d in self.resultado(true, d["msg"].s, "", otra) }, otra)
    }
}
