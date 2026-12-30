import Foundation

extension App {
    // MARK: - Modo admin (PIN)

    func pedirPin(_ titulo: String, _ al: @escaping (String) -> Void) {
        if pinRecordado { al(""); return }
        teclearPin(titulo, al)
    }

    /// Para mover dinero se teclea siempre, aunque el móvil lo recuerde.
    func teclearPin(_ titulo: String, _ al: @escaping (String) -> Void) {
        preguntar(titulo, .pin) { t in if !t.isEmpty { al(t) } }
    }

    func cambiarSeccion() {
        if ocupado { return }
        if cola.pendientes > 0 {
            aviso("Hay ventas sin enviar. Espera a tener conexión.")
            enviarVentas()
            return
        }
        if seccion == "puerta" && puerta.pendientes > 0 {
            aviso("Hay accesos sin enviar. Envíalos antes de cambiar.")
            actualizarPuerta(true)
            return
        }
        if pinRecordado { abrirAdmin(""); return }
        nueva("Modo admin", { self.inicio() })
        let pin = teclado("PIN maestro")
        var recordar = false
        let casilla = pantalla.elementos.count
        func pintarCasilla() {
            let b = Elemento.boton(Boton(titulo: "Recordar PIN maestro en este móvil: " + (recordar ? "Sí" : "No"),
                                         color: recordar ? Color_.verde : Color_.gris, tocar: { recordar.toggle(); pintarCasilla() }))
            if casilla < pantalla.elementos.count { pantalla.elementos[casilla] = b } else { pantalla.elementos.append(b) }
        }
        pintarCasilla()
        boton("Entrar", Color_.rojo, { if !self.ocupado { self.abrirAdmin(pin.texto, recordar) } })
        boton("He olvidado el PIN", Color_.fondo, { self.restablecerPin() })
    }

    func abrirAdmin(_ pin: String, _ recordar: Bool = false) {
        pedir("secciones", ["pin": pin, "recordar": recordar], { d in
            if recordar { self.recordarPin(true) }
            self.menu(pin, d["puestos"].a)
        })
    }

    func menu(_ pin: String, _ puestos: [J]) {
        nueva("¿Qué va a hacer este móvil?", { self.inicio() })
        texto("Modo admin", 16, Color_.claro)
        opcion(.entrada, "Entradas", Color_.gris, { self.elegir(["pin": pin, "seccion": "puerta"]) })
        opcion(.vaso, "Barra", Color_.gris, { self.elegirPuesto(pin, puestos, "barra") })
        opcion(.bolsa, "Food truck", Color_.gris, { self.elegirPuesto(pin, puestos, "foodtruck") })
        opcion(.bolsa, "Merch", Color_.gris, { self.elegirPuesto(pin, puestos, "merch") })
        opcion(.tarjeta, "Recargas", Color_.gris, { self.elegir(["pin": pin, "seccion": "recargas"]) })
        opcion(.ajustes, "Móvil de administración", Color_.gris, { self.elegir(["pin": pin, "seccion": "admin"]) })
        opcion(.caja, "Dejar en reserva", Color_.gris, { self.elegir(["pin": pin, "seccion": "reserva"]) })
        texto("Herramientas de administrador", 16, Color_.claro)
        opcion(.etiqueta, "Comisiones", Color_.gris, { self.comisiones(["pin": pin]) })
        opcion(.etiqueta, "Ofertas por aprobar", Color_.gris, { self.revisarOfertas(pin, "", false) })
        opcion(.candado, "Cerrar o abrir los precios", Color_.gris, { self.cartasAdmin(pin, nil) })
        if !persona.isEmpty || !titular.isEmpty {
            boton("Liberar este móvil (\(titular.isEmpty ? persona : titular))", Color_.gris, {
                self.confirmar("¿Dejar este móvil libre? La jornada de la persona sigue abierta.") {
                    self.pedir("liberar", ["pin": pin], { _ in
                        self.soltarPersona()
                        self.titular = ""
                        self.guardar("titular", nil)
                        self.aviso("Móvil libre")
                        self.inicio()
                    })
                }
            })
        }
        opcion(.persona, "Quién está trabajando", Color_.gris, { self.personalAhora(pin) })
        opcion(.lista, "Resumen en directo", Color_.gris, { self.resumen(pin, puestos) })
        opcion(.caja, "Cierre de caja", Color_.gris, { self.ficha("cierres", ["pin": pin], { self.abrirAdmin(pin) }) })
        opcion(.lista, "Horas del equipo", Color_.gris, { self.ficha("horas_equipo", ["pin": pin], { self.abrirAdmin(pin) }) })
        boton("Cambiar una pulsera perdida", Color_.gris, { self.reemitir(pin, puestos) })
        if pinRecordado { boton("Olvidar el PIN en este móvil", Color_.gris, {
            self.pedir("pin_olvidar", nil, { _ in
                self.recordarPin(false)
                self.aviso("Este móvil volverá a pedir el PIN")
                self.inicio()
            })
        }) }
        boton("Dar de baja este móvil", Color_.fondo, {
            self.confirmar("Para volver a usarlo habrá que registrarlo otra vez. ¿Darlo de baja?") {
                self.pedir("desvincular", ["pin": pin], { _ in
                    self.olvidar()
                    self.registrar()
                })
            }
        })
    }

    /// grupo: barra, foodtruck o merch.
    func grupo(_ tipo: String) -> String {
        if tipo == "merch" { return "merch" }
        return tipo == "barra" || tipo == "vip" ? "barra" : "foodtruck"
    }

    func elegirPuesto(_ pin: String, _ puestos: [J], _ cual: String) {
        nueva(cual == "merch" ? "Puesto de merch" : cual == "barra" ? "Barra" : "Food truck", { self.menu(pin, puestos) })
        for p in puestos where grupo(p["tipo"].s) == cual {
            boton("\(p["nombre"].s)  (\(p["moviles"].i)/10 móviles)", Color_.gris, {
                self.elegir(["pin": pin, "seccion": "venta", "puesto": p["id"].s])
            })
        }
        boton("Crear puesto nuevo", Color_.rojo, {
            self.preguntar("Nombre del puesto", .frase) { t in
                if !t.isEmpty { self.elegir(["pin": pin, "seccion": "venta", "nuevo": t, "tipo": cual]) }
            }
        })
    }

    func pct(_ v: Double) -> String {
        (v == v.rounded() ? String(Int(v)) : String(v).replacingOccurrences(of: ".", with: ",")) + " %"
    }

    func comisiones(_ c: [String: Any]) {
        let pin = c["pin"] as? String ?? ""
        pedir("comisiones", c, { d in
            self.nueva("Comisiones", { self.abrirAdmin(pin) })
            self.boton("General: " + self.pct(d["general"].d), Color_.rojo, {
                self.preguntar("Comisión general (%)", .decimal) { t in
                    if !t.isEmpty { self.comisiones(["pin": pin, "general": t]) }
                }
            })
            self.texto("Toca un puesto para ponerle una comisión distinta. Las barras son del festival y no tienen.", 16, Color_.claro)
            for p in d["puestos"].a {
                self.boton("\(p["nombre"].s): \(self.pct(p["pct"].d))" + (p["propia"].b ? " (propia)" : ""), Color_.gris, {
                    self.preguntar("\(p["nombre"].s): % (vacío = la general)", .decimal) { t in
                        self.comisiones(["pin": pin, "puesto": p["id"].s, "propia": t])
                    }
                })
            }
        })
    }

    func revisarOfertas(_ pin: String, _ id: String, _ aprobar: Bool) {
        pedir("ofertas_revisar", ["pin": pin, "id": id, "aprobar": aprobar], { d in
            self.nueva("Ofertas", { self.abrirAdmin(pin) })
            let l = d["ofertas"].a
            if l.isEmpty { self.texto("No hay ofertas.", 18, Color_.claro) }
            for o in l {
                let pendiente = o["estado"].s == "pendiente"
                self.texto(o["texto"].s + (pendiente ? "" : "  (aprobada)"), 18)
                if pendiente { self.boton("Aprobar", Color_.verde, { self.revisarOfertas(pin, o["id"].s, true) }) }
                self.boton(pendiente ? "Rechazar" : "Cancelar oferta", Color_.gris, { self.revisarOfertas(pin, o["id"].s, false) })
            }
        })
    }

    /// cerrar == nil solo consulta cómo están.
    func cartasAdmin(_ pin: String, _ cerrar: Bool?) {
        var c: [String: Any] = ["pin": pin]
        if let x = cerrar { c["cerrar"] = x }
        pedir("cartas", c, { d in
            let cerradas = d["cerradas"].b
            self.nueva("Precios", { self.abrirAdmin(pin) })
            self.texto(cerradas ? "Cerrados: los puestos no pueden cambiar productos ni precios." : "Abiertos: cada puesto edita los suyos.", 18, Color_.claro)
            self.boton(cerradas ? "Abrir los precios" : "Cerrar los precios de todos los puestos", Color_.rojo, { self.cartasAdmin(pin, !cerradas) })
        })
    }

    func elegir(_ c: [String: Any]) {
        if ocupado { return }
        pedir("elegir", c, { d in
            self.guardarSeccion(d)
            self.inicio()
        })
    }

    func personalAhora(_ pin: String) {
        pedir("personal_ahora", ["pin": pin], { d in
            self.nueva("Trabajando ahora", { self.abrirAdmin(pin) })
            let l = d["personas"].a
            if l.isEmpty { self.texto("Nadie ha fichado.", 18, Color_.claro) }
            for p in l {
                let hay = p["lat"].hay
                let t = "\(p["nombre"].s)\n\(p["donde"].s) · desde las \(p["desde"].s)"
                    + (hay ? "\nVer en el mapa (hace \(p["hace"].i) min)" : "\nSin ubicación")
                self.boton(t, Color_.gris, { if hay { self.dispositivo.abrirMapa(p["lat"].d, p["lon"].d) } })
            }
        })
    }

    func resumen(_ pin: String, _ puestos: [J]) {
        nueva("Resumen en directo", { self.menu(pin, puestos) })
        let aqui = numero
        pedir("resumen", ["pin": pin], { d in
            if aqui != self.numero { return }
            self.texto("\(d["dentro"].i) de \(d["entradas"].i) dentro", 30)
            self.texto("Vendido: " + self.euros(d["vendido"].i), 26)
            for x in d["puestos"].a {
                self.texto(x["nombre"].s + "  " + self.euros(x["ventas"].i) + (x["abierto"].b ? "  · caja abierta" : ""), 18, Color_.claro)
            }
            self.boton("Actualizar", Color_.gris, { self.resumen(pin, puestos) })
        })
    }

    func reemitir(_ pin: String, _ puestos: [J]) {
        let volver = { self.menu(pin, puestos) }
        nueva("Cambiar pulsera", volver)
        let anterior = campo("Número de entrada o código de la pulsera perdida", .codigo)
        texto("Escríbelo y acerca la pulsera nueva. El saldo pasa a la nueva.", 18, Color_.claro)
        func nuevaPulsera(_ uid: String) {
            let a = anterior.texto.trimmingCharacters(in: .whitespaces).uppercased()
            if a.isEmpty {
                aviso("Escribe primero la entrada o la pulsera anterior")
                esperando = nuevaPulsera
                return
            }
            operacion("reemitir", ["pin": pin, "ref": Api.ref(), "anterior": a, "pulsera": uid], { d in
                self.resultado(true, "Pulsera cambiada", d["msg"].s, volver)
            }, volver)
        }
        esperarPulsera(sola: false, nuevaPulsera)
    }

    // MARK: - Vales de equipo y artistas

    func vales() {
        nueva("Vales de consumo", { self.inicio() })
        texto("Acerca la pulsera de quien los recibe", 24)
        esperarPulsera(sola: false) { uid in
            self.pedir("vale_ver", ["pulsera": uid], { d in self.valeDe(uid, d) })
        }
    }

    func valeDe(_ uid: String, _ d: J) {
        nueva("Vales de consumo", { self.vales() })
        texto("Le quedan \(d["quedan"].i) · ha usado \(d["usados"].i)", 24)
        let quien = campo("De quién es", .nombre)
        quien.texto = d["nombre"].s
        let cuantas = campo("Cuántos vales le quedan (0 para quitarlos)", .numero)
        boton("Guardar", Color_.verde, {
            let n = cuantas.texto.trimmingCharacters(in: .whitespaces)
            guard !self.ocupado, n.count <= 3, let v = Int(n) else { return }
            self.pedir("vale_dar", ["pulsera": uid, "nombre": quien.texto.trimmingCharacters(in: .whitespaces), "quedan": v], { d in
                self.aviso("Guardado: le quedan \(d["quedan"].i)")
                self.vales()
            })
        })
    }

    // MARK: - Anuncios y stock

    func abrirAnuncios() {
        pedir("anuncios", nil, { d in self.listaAnuncios(d) })
    }

    func listaAnuncios(_ datos: J) {
        nueva("Anuncios", { self.inicio() })
        let grupos = datos["grupos"].a, plantillas = datos["plantillas"].a.map { $0.s }
        boton("Nuevo anuncio", Color_.rojo, {
            self.elegirDe("¿Para quién?", grupos.map { g in (g["nombre"].s, { self.textoDeAnuncio(g["id"].s, plantillas) }) })
        })
        for a in datos["anuncios"].a {
            let q = a["leidos"].a.map { $0.s }
            texto(a["texto"].s, 19)
            texto("\(a["hora"].s) · \(a["grupo"].s) · leído por \(q.count)" + (q.isEmpty ? "" : ": " + q.joined(separator: ", ")), 14, Color_.suave)
        }
    }

    func elegirDe(_ titulo: String, _ opciones: [(String, () -> Void)]) {
        dialogo = Dialogo(titulo: titulo, opciones: opciones.map { OpcionDialogo(titulo: $0.0, tocar: $0.1) }
            + [OpcionDialogo(titulo: "Cancelar", tocar: nil)])
    }

    func textoDeAnuncio(_ grupo: String, _ plantillas: [String]) {
        let escribir = ("Escribir otro", { () -> Void in
            self.preguntar("Texto del anuncio", .frase) { t in if !t.isEmpty { self.enviarAnuncio(grupo, t) } }
        })
        elegirDe("Anuncio", [escribir] + plantillas.map { p in (p, { () -> Void in self.enviarAnuncio(grupo, p) }) })
    }

    func enviarAnuncio(_ grupo: String, _ t: String) {
        pedir("anunciar", ["texto": t, "grupo": grupo], { d in self.listaAnuncios(d) })
    }

    func mostrarAnuncio(_ a: J) {
        let id = a["id"].s
        if id == anuncioAbierto { return }
        anuncioAbierto = id
        sonarAviso()
        dialogo = Dialogo(titulo: "Aviso de \(a["quien"].s) · \(a["hora"].s)", mensaje: a["texto"].s, opciones: [
            OpcionDialogo(titulo: "Leído", tocar: {
                self.dispositivo.fuera(1) {
                    _ = try? self.api.llamar("anuncio_leido", ["id": id])   // si no llega, volverá a salir
                    self.dispositivo.dentro { self.anuncioAbierto = "" }
                }
            })])
    }

    func pantallaMoviles() {
        if ocupado { return }
        pedir("moviles", nil, { d in
            self.nueva("Móviles y batería", { self.inicio() })
            let l = d["moviles"].a
            if l.isEmpty { self.texto("Ningún móvil ha enviado todavía su batería.", 18, Color_.suave) }
            for m in l {
                let hace = m["hace"].i
                let quien = m["quien"].s.isEmpty ? "" : m["quien"].s + " · "
                let sin = hace >= 5 ? " · sin señal desde hace " + (hace < 60 ? "\(hace) min" : "\(hace / 60) h \(hace % 60) min") : ""
                self.texto("\(m["bateria"].i) % · \(m["donde"].s)", 20, m["bateria"].i <= 20 ? Color_.rojo : Color_.texto)
                self.texto(quien + m["movil"].s + sin, 15, Color_.suave)
            }
            self.boton("Actualizar", Color_.gris, { self.pantallaMoviles() })
        })
    }

    func pantallaStock() {
        nueva("Queda poco", { self.inicio() })
        if pocoStock.isEmpty { texto("No falta nada.", 18, Color_.suave) }
        for x in pocoStock {
            texto("\(x["nombre"].s) · \(x["donde"].s)", 20)
            let ritmo = x["minutos"].hay ? ". Al ritmo actual, para unos \(x["minutos"].i) min" : ""
            texto((x["quedan"].i == 0 ? "Agotado" : "Quedan \(x["quedan"].i)") + ritmo, 16, 0xFFFFC14D)
        }
    }
}
