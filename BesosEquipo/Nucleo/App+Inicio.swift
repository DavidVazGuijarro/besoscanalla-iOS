import Foundation

extension App {
    // MARK: - Registrar el móvil y PIN

    func registrar() {
        nueva("Registrar este móvil", nil)
        texto("Con el usuario de un administrador. Solo se hace una vez.", 16, Color_.claro)
        let usuario = campo("Usuario o correo", .usuario)
        let clave = campo("Contraseña", .clave)
        let sitio = pantalla.elementos.count
        let codigo = Campo("Código de verificación", .numero)
        boton("Registrar", Color_.rojo, {
            if self.ocupado { return }
            self.ocupado = true
            let c: [String: Any] = ["usuario": usuario.texto.trimmingCharacters(in: .whitespaces), "clave": clave.texto,
                                    "codigo": codigo.texto.trimmingCharacters(in: .whitespaces), "movil": self.dispositivo.nombre]
            let aqui = self.numero
            self.dispositivo.fuera(0) {
                var datos = J(nil)
                var fallo: FalloApi? = nil
                do { datos = try self.api.llamar("registrar", c) }
                catch let e as FalloApi { fallo = e }
                catch { fallo = .sinRed("") }
                self.dispositivo.dentro {
                    self.ocupado = false
                    if let f = fallo {
                        if case .rechazo(let m, _, let pide) = f {
                            if pide && aqui == self.numero && !self.pantalla.elementos.contains(where: { if case .campo(let x) = $0 { return x === codigo }; return false }) {
                                self.pantalla.elementos.insert(.campo(codigo), at: sitio)
                            }
                            self.aviso(m)
                        } else {
                            self.aviso("Sin conexión con " + self.api.base)
                        }
                    } else {
                        self.api.token = datos["token"].s
                        self.guardar("token", self.api.token)
                        if datos["hay_pin"].b { self.inicio() } else { self.crearPin() }
                    }
                    self.cambio()
                }
            }
        })
        boton("Servidor: " + api.base.replacingOccurrences(of: "https://", with: ""), Color_.fondo, {
            self.preguntar("Dirección de la web (sin https)", .usuario) { t in
                if t.isEmpty { return }
                var h = t.replacingOccurrences(of: "^https?://", with: "", options: .regularExpression)
                h = h.replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
                self.api.base = "https://" + h
                self.guardar("web", self.api.base)
                self.registrar()
            }
        })
    }

    func crearPin() {
        nueva("PIN maestro", nil)
        texto("De 6 a 8 cifras. Es el mismo en todos los móviles: solo para los responsables del festival.", 18, Color_.claro)
        let uno = campo("PIN maestro", .pin)
        let dos = campo("Repite el PIN", .pin)
        boton("Guardar", Color_.rojo, {
            if self.ocupado { return }
            if uno.texto != dos.texto { self.aviso("Los dos PIN no coinciden"); return }
            self.pedir("pin_crear", ["pin": uno.texto], { _ in self.inicio() })
        })
    }

    /// Ha olvidado el PIN maestro: se pone otro con usuario y contraseña de administrador.
    func restablecerPin() {
        nueva("Nuevo PIN maestro", { self.inicio() })
        texto("Con el usuario y la contraseña de un administrador.", 16, Color_.claro)
        let usuario = campo("Usuario o correo", .usuario)
        let clave = campo("Contraseña", .clave)
        let codigo = campo("Código de verificación (si lo tienes activado)", .numero)
        let uno = campo("PIN nuevo (6 a 8 cifras)", .pin)
        let dos = campo("Repite el PIN nuevo", .pin)
        boton("Guardar", Color_.rojo, {
            if self.ocupado { return }
            if uno.texto != dos.texto { self.aviso("Los dos PIN no coinciden"); return }
            self.pedir("pin_restablecer", ["usuario": usuario.texto.trimmingCharacters(in: .whitespaces), "clave": clave.texto,
                                           "codigo": codigo.texto.trimmingCharacters(in: .whitespaces), "pin": uno.texto], { _ in
                self.aviso("PIN maestro cambiado")
                self.inicio()
            })
        })
    }

    func olvidar() {
        api.token = ""
        seccion = ""
        nombre = ""
        enTurno = false
        vaciarPedido()
        titular = ""
        for k in ["token", "seccion", "puesto", "titular", "admin", "apoyo"] { guardar(k, nil) }
        esAdmin = false
        enApoyo = false
        recordarPin(false)
        soltarPersona()
    }

    func guardarSeccion(_ d: J) {
        if d["puesto"].s != nombre {
            cola.olvidarSaldos()
            saldosDe = .distantPast
            guardar("carta", nil)
        }
        banderas(d)
        seccion = d["seccion"].s
        nombre = d["puesto"].s
        enTurno = false
        bloqueado = d["bloqueado"].b
        vaciarPedido()
        guardar("seccion", seccion)
        guardar("puesto", nombre)
    }

    // MARK: - Pantalla de inicio

    func inicio() {
        recargaFuera = nil
        let trabajo = seccion == "venta" || seccion == "puerta" || seccion == "recargas"
        if enPausa {
            pantallaDescanso()
        } else if !persona.isEmpty && !avisoVisto {
            avisoUbicacion()
        } else if trabajo && persona.isEmpty {
            ficharPantalla()
        } else if seccion == "venta" {
            puesto()
        } else if seccion == "puerta" {
            abrirPuerta()
        } else if seccion == "recargas" {
            if enTurno || enApoyo { recargas() } else { turno() }
        } else {
            let admin = seccion == "admin"
            nueva(admin ? "Administración" : "Móvil de reserva", nil, identidad: "inicio")
            texto(admin ? "Móvil de los responsables del festival." : "Listo para ponerlo donde haga falta.", 18, Color_.claro)
            if admin {
                pantalla.turno = true
                pantalla.elementos.append(.mosaico(tarjetasAdmin()))
            }
            boton(admin ? "Entrar en modo admin" : "Elegir sección", Color_.rojo, { self.cambiarSeccion() })
            if admin { boton(sol ? "Volver al modo oscuro" : "Modo sol", Color_.fondo, { self.cambiarTema { self.inicio() } }) }
            botonRecargar({ self.inicio() })
            botonGuias({ self.inicio() })
            let t = persona.isEmpty ? (titular.isEmpty ? "Fichar" : "Fichar (\(titular) en descanso)") : "Mi jornada: \(persona)"
            boton(t, Color_.gris, {
                if self.persona.isEmpty { self.ficharPantalla() } else { self.miJornada() }
            })
        }
    }

    /// Lo del administrador, en tarjetas con el número de cosas que esperan.
    func tarjetasAdmin() -> [Boton] {
        var t: [Boton] = []
        func pon(_ i: Icono, _ titulo: String, _ color: UInt32, _ n: Int, _ al: @escaping () -> Void) {
            t.append(Boton(titulo: titulo, color: color, icono: i, tamano: 16, cuantos: n, tocar: al))
        }
        pon(.vaso, "Entrar en un puesto", Color_.verde, 0) { self.pantallaApoyo() }
        pon(.ayuda, "Peticiones de ayuda", ayudas.isEmpty ? Color_.gris : Color_.rojo, ayudas.count) { self.pantallaAyudas() }
        pon(.chat, "Chats", sinLeer > 0 ? Color_.azul : Color_.gris, sinLeer) { self.abrirChats() }
        pon(.bolsa, "Balance del festival", Color_.gris, 0) { self.ficha("balance", nil, { self.inicio() }) }
        pon(.bolsa, "Ventas y reparto", Color_.gris, 0) { self.ficha("reparto", nil, { self.inicio() }) }
        pon(.ajustes, "Móviles y batería", pocaBateria.isEmpty ? Color_.gris : Color_.rojo, pocaBateria.count) { self.pantallaMoviles() }
        if !pocoStock.isEmpty { pon(.caja, "Queda poco", Color_.ambar, pocoStock.count) { self.pantallaStock() } }
        pon(.lista, "Anuncios", Color_.gris, 0) { self.abrirAnuncios() }
        pon(.etiqueta, "Vales de consumo", Color_.gris, 0) { self.vales() }
        pon(.tarjeta, "Consultar saldo de una pulsera", Color_.gris, 0) { self.consultarSaldo { self.inicio() } }
        return t
    }

    /// Cambian los números de las tarjetas sin mover la pantalla.
    func refrescarMosaico() {
        guard let i = pantalla.elementos.firstIndex(where: { if case .mosaico = $0 { return true }; return false }) else { return }
        pantalla.elementos[i] = .mosaico(tarjetasAdmin())
    }

    /// Quien tiene permiso puede recargar desde cualquier móvil del festival.
    func botonRecargar(_ volver: @escaping () -> Void) {
        if !puedeRecargar || persona.isEmpty || seccion == "recargas" { return }
        opcion(.tarjeta, "Recargar una pulsera", Color_.gris, {
            self.recargaFuera = volver
            self.recargas()
        })
    }

    /// Desde administración se entra en cualquier puesto, sin fichar, para echar una mano.
    func pantallaApoyo() {
        pedir("apoyo_puestos", nil, { d in
            self.nueva("Entrar en un puesto", { self.inicio() })
            self.texto("Sigues siendo un móvil de administración: la alarma y todos los chats siguen activos.", 16, Color_.suave)
            for p in d["puestos"].a {
                let barra = p["tipo"].s == "barra" || p["tipo"].s == "vip"
                self.opcion(barra ? .vaso : .bolsa, p["nombre"].s, Color_.gris, { self.apoyar(["seccion": "venta", "puesto": p["id"].s]) })
            }
            self.opcion(.entrada, "Entradas", Color_.gris, { self.apoyar(["seccion": "puerta"]) })
            self.opcion(.tarjeta, "Recargas", Color_.gris, { self.apoyar(["seccion": "recargas"]) })
        })
    }

    func apoyar(_ c: [String: Any]) {
        if ocupado { return }
        pedir("apoyo", c, { d in
            self.guardarSeccion(d)
            self.guardarPersona(d)
            self.inicio()
        })
    }

    func salirApoyo() {
        if cola.pendientes > 0 {
            aviso("Hay ventas sin enviar. Espera a tener conexión.")
            enviarVentas()
        } else if seccion == "puerta" && puerta.pendientes > 0 {
            aviso("Hay accesos sin enviar. Envíalos antes de salir.")
            actualizarPuerta(true)
        } else {
            apoyar(["seccion": ""])
        }
    }

    func pie() {
        if enApoyo { boton("Volver a administración", Color_.ambar, { self.salirApoyo() }) }
        if seccion != "venta" { botonRecargar({ self.inicio() }) }   // en la barra ya sale arriba, en «Más»
        if !persona.isEmpty && seccion != "venta" {
            opcion(.chat, sinLeer > 0 ? "Chat (hay mensajes nuevos)" : "Chat", Color_.gris, { self.abrirChats() })
            if !esAdmin { opcion(.ayuda, "Pedir ayuda", Color_.gris, { self.pedirAyuda() }) }
        }
        botonGuias({ self.inicio() })
        boton(sol ? "Volver al modo oscuro" : "Modo sol", Color_.fondo, { self.cambiarTema { self.inicio() } })
        if !persona.isEmpty && !enApoyo { opcion(.persona, "Descanso o salida", Color_.gris, { self.miJornada() }) }
        if !enApoyo { boton("Modo admin", Color_.fondo, { self.cambiarSeccion() }) }
    }

    // MARK: - Fichaje

    func nombreDe(_ d: J) -> String { d["persona"]["nombre"].s }

    func recordarPin(_ si: Bool) {
        pinRecordado = si
        guardar("pin_recordado", si ? "1" : "0")
    }

    func banderas(_ d: J) {
        if d["pin_recordado"].hay { recordarPin(d["pin_recordado"].b) }
        esAdmin = d["admin"].b
        enApoyo = d["apoyo"].b
        guardar("admin", esAdmin ? "1" : "0")
        guardar("apoyo", enApoyo ? "1" : "0")
    }

    func guardarPersona(_ d: J) {
        banderas(d)
        let p = d["persona"]
        persona = nombreDe(d)
        if !persona.isEmpty && !enApoyo { guardar("pausa", "") }
        desde = p["desde"].s
        avisoVisto = p["aviso"].b
        titular = d["titular"].s
        puedeRecargar = p["recargas"].b
        leerHoras(d)
        guardar("persona", persona)
        guardar("titular", titular)
        guardar("desde", desde)
        guardar("aviso", avisoVisto ? "1" : "0")
        guardar("recargas", puedeRecargar ? "1" : "0")
        ubicar()
        guardarGuias()
    }

    func ubicar() { dispositivo.ubicar(!persona.isEmpty && avisoVisto && !enApoyo) }

    func soltarPersona() {
        persona = ""
        enTurno = false
        vaciarPedido()
        guardar("persona", nil)
        dispositivo.ubicar(false)
    }

    /// Hay un descanso sin relevo en marcha en este móvil.
    var enPausa: Bool { persona.isEmpty && !titular.isEmpty && titular == (pref.leer("pausa") ?? "") }

    /// Este móvil es de otra persona que está en descanso.
    var cubriendo: Bool { !titular.isEmpty && titular != persona }

    func pantallaDescanso() {
        nueva("En descanso", nil)
        texto(titular, 28)
        texto("Desde las " + (pref.leer("pausa_desde") ?? ""), 18, Color_.claro)
        let n = teclado("Introduce tu DNI")
        boton("Volver del descanso", Color_.verde, { self.entrar(n.texto) })
        boton("Que me releve otra persona", Color_.gris, {
            self.guardar("pausa", "")
            self.ficharPantalla()
        })
        botonGuias({ self.inicio() })
        boton("Modo admin", Color_.fondo, { self.cambiarSeccion() })
    }

    func entrar(_ numeroPersona: String) {
        if ocupado { return }
        vaciarPedido()
        pedir("fichar", ["numero": numeroPersona], { d in
            self.guardarPersona(d)
            self.guardarSeccion(d)
            self.enTurno = self.puedeRecargar
            self.aviso("\(self.persona), fichado desde las \(self.desde)")
            self.inicio()
        })
    }

    func ficharPantalla() {
        if enPausa { pantallaDescanso(); return }
        nueva("Fichar", seccion == "admin" || seccion.isEmpty ? { self.inicio() } : nil)
        if !titular.isEmpty {
            texto("\(titular) está en descanso.", 22)
            texto("Si vas a cubrirle, ficha con tu DNI. Si eres \(titular), ficha con el tuyo para volver.", 17, Color_.claro)
        } else {
            texto("Introduce tu DNI para empezar.", 18, Color_.claro)
        }
        let n = teclado("Introduce tu DNI")
        boton(titular.isEmpty ? "Fichar entrada" : "Fichar", Color_.verde, { self.entrar(n.texto) })
        botonGuias({ self.inicio() })
        boton("Modo admin", Color_.fondo, { self.cambiarSeccion() })
    }

    /// Información previa obligatoria antes de tratar la ubicación.
    func avisoUbicacion() {
        nueva("Antes de empezar", nil)
        texto("\(persona), mientras estés fichado:\n\n"
            + "- Este móvil envía su ubicación al festival, para saber dónde está el equipo. Solo se guarda la última posición.\n\n"
            + "- Se registran tu hora de entrada y salida y lo que haces con el móvil (ventas, recargas, accesos).\n\n"
            + "Al fichar la salida se deja de enviar la ubicación. El registro de jornada se conserva 4 años. "
            + "Responsable: Associació Cultural Besòs Canalla. Puedes pedirle acceder a tus datos, corregirlos, limitarlos o suprimirlos. Tus horas están en Mi jornada, Ver mis horas.", 17)
        boton("He leído el aviso", Color_.verde, {
            if self.ocupado { return }
            self.pedir("aviso_ok", nil, { _ in
                self.avisoVisto = true
                self.guardar("aviso", "1")
                self.ubicar()
                self.inicio()
            })
        })
    }

    func miJornada() {
        nueva("Mi jornada", { self.inicio() })
        texto("Fichado desde las " + desde, 20)
        if cubriendo { texto("Estás cubriendo a \(titular).", 18, Color_.suave) }
        let n = teclado("Introduce tu DNI")
        // Quien está cubriendo a otro no se queda el móvil: solo puede descansar dejándolo libre
        if !cubriendo {
            opcion(.persona, "Descanso", Color_.verde, {
                if self.ocupado { return }
                self.sinRelevo = self.persona
                self.dejar("descanso", n.texto, "Descanso marcado")
            })
        }
        opcion(.girar, "Descanso con relevo", cubriendo ? Color_.verde : Color_.gris, {
            if self.ocupado { return }
            self.sinRelevo = ""
            self.dejar("descanso", n.texto, "Descanso marcado. El móvil queda libre para quien te cubra.")
        })
        if cubriendo {
            opcion(.persona, "Devolver el móvil a " + titular, Color_.gris, {
                self.dejar("devolver_movil", "", "Devuelve el móvil. Tu jornada sigue abierta.")
            })
        }
        opcion(.lista, "Ver mis horas", Color_.gris, { self.ficha("mis_horas", nil, { self.miJornada() }) })
        texto("Fin del día", 15, Color_.suave)
        botonConLetra("Fichar salida", Color_.gris, 0xFFFF6B6B, { self.dejar("salida", n.texto, "Salida fichada") })
    }

    /// Descanso, salida o devolver: el móvil queda sin nadie.
    func dejar(_ accion: String, _ numeroPersona: String, _ hecho: String) {
        if ocupado { return }
        if cola.pendientes > 0 {
            aviso("Hay ventas sin enviar. Espera a tener conexión.")
            enviarVentas()
            return
        }
        if seccion == "puerta" && puerta.pendientes > 0 {
            aviso("Hay accesos sin enviar. Envíalos antes de dejar el móvil.")
            actualizarPuerta(true)
            return
        }
        pedir(accion, ["numero": numeroPersona], { d in
            self.soltarPersona()
            self.titular = d["titular"].s
            // Descanso sin relevo: la app se queda esperando a la misma persona
            let pausa = accion == "descanso" && !self.sinRelevo.isEmpty && self.sinRelevo == self.titular
            self.sinRelevo = ""
            self.guardar("titular", self.titular)
            self.guardar("pausa", pausa ? self.titular : "")
            let f = DateFormatter()
            f.locale = Locale(identifier: "en_US_POSIX")
            f.dateFormat = "HH:mm"
            self.guardar("pausa_desde", f.string(from: Date()))
            self.aviso(hecho)
            if accion == "salida" && d["resumen"]["minutos"].hay { self.resumenTurno(d["resumen"]) } else { self.inicio() }
        })
    }

    /// Lo que ha hecho en la jornada, al fichar la salida.
    func resumenTurno(_ r: J) {
        nueva("Tu jornada", { self.inicio() })
        let m = r["minutos"].i
        texto("Trabajado: \(m / 60) h \(m % 60) min", 26)
        texto("Descanso: \(r["descanso"].i) min", 18, Color_.suave)
        if r["ventas"].i > 0 { filaImporte("\(r["ventas"].i) cobros", r["vendido"].i) }
        if r["recargas"].i > 0 { filaImporte("\(r["recargas"].i) recargas", r["recargado"].i) }
        if r["anuladas"].i > 0 { texto("\(r["anuladas"].i) ventas anuladas", 18) }
        if r["corregidas"].i > 0 { texto("\(r["corregidas"].i) ventas corregidas", 18) }
        if r["vales"].i > 0 { texto("\(r["vales"].i) vales servidos", 18) }
        if r["accesos"].i > 0 { texto("\(r["accesos"].i) accesos", 18) }
        boton("Cerrar", Color_.verde, { self.inicio() })
    }
}
