import Foundation

extension App {
    // MARK: - Puesto de venta

    func puesto() {
        nueva(nombre, nil)
        texto("Cargando productos...", 16, Color_.suave)
        pedir("venta_datos", nil, { d in
            self.cargarCarta(d)
            self.sinRedHasta = .distantPast
            self.guardar("carta", d.texto)
            self.carta()
            if self.cola.activo { self.copiarSaldos() }
        }, sinRed: {
            self.sinRedHasta = Date().addingTimeInterval(30)
            let guardada = self.pref.leer("carta") ?? ""
            if self.cola.activo && !guardada.isEmpty {
                self.cargarCarta(J.leer(guardada))
                self.carta()
                self.aviso("Sin conexión: cobros limitados")
                return
            }
            self.nueva(self.nombre, nil)
            self.texto("Sin conexión. Para vender hace falta conexión.", 20)
            self.boton("Reintentar", Color_.rojo, { self.inicio() })
            self.pie()
        })
    }

    func cargarCarta(_ d: J) {
        productos = d["productos"].a
        if d["puesto"].hay { nombre = d["puesto"].s }
        bloqueado = d["bloqueado"].b
        cajaAbierta = d["caja"]
        marcaCarta = d["marca"].s
        conVales = d["vales"].b
        cola.configurar(d["sin_red"])
        leerPrueba(d)
        pintarAvisos()
    }

    func copiarSaldos() {
        saldosDe = Date()
        dispositivo.fuera(0) {
            if let d = try? self.api.llamar("saldos") { self.cola.cargarSaldos(d["saldos"]) }
        }
    }

    func enviarVentas() {
        dispositivo.fuera(0) {
            var t = ""
            var ido = false
            do {
                let falta = try self.cola.enviar(self.api)
                if falta > 0 { t = "Enviado. Sin saldo para cobrar: " + App.euros(falta) }
                ido = true
            } catch {
                // siguen guardadas
            }
            self.dispositivo.dentro {
                if ido { self.sinRedHasta = .distantPast }
                if !t.isEmpty { self.aviso(t) }
                self.pintarAvisos()
                self.cambio()
            }
        }
    }

    // MARK: - Pedido

    func vaciarPedido() {
        pedido = [:]
        ordenPedido = []
    }

    func ponerPedido(_ id: String, _ n: Int) {
        if n <= 0 {
            pedido[id] = nil
            ordenPedido.removeAll { $0 == id }
        } else {
            if pedido[id] == nil { ordenPedido.append(id) }
            pedido[id] = n
        }
    }

    /// Igual que el servidor: lo que cuestan n unidades con la oferta en curso, si la hay.
    func importe(_ p: J, _ n: Int) -> Int {
        let precio = p["precio"].i
        let o = p["oferta"]
        if !o.hay { return precio * n }
        if o["tipo"].s == "2x1" { return precio * (n - n / 2) }
        if o["tipo"].s == "3x2" { return precio * (n - n / 3) }
        return min(precio, o["precio"].i) * n
    }

    func oferta(_ p: J) -> String {
        let o = p["oferta"]
        if !o.hay { return "" }
        return o["tipo"].s == "precio" ? "\nOferta " + euros(o["precio"].i) : "\nOferta " + o["tipo"].s
    }

    var total: Int {
        productos.reduce(0) { t, p in
            if let n = pedido[p["id"].s] { return t + importe(p, n) }
            return t
        }
    }

    // MARK: - Carta

    static let grupos = [
        ["cerveza", "caña", "birra", "clara", "mediana", "quinto", "estrella", "damm", "jarra"],
        ["agua"],
        ["refresco", "cola", "coca", "fanta", "tónica", "tonica", "zumo", "nestea", "aquarius", "redbull"],
        ["combinado", "cubata", "copa", "gin", "ron", "vodka", "whisky", "mojito", "vermut", "vino", "chupito"],
        ["bocata", "bocadillo", "hamburg", "burger", "pizza", "patatas", "taco", "nachos", "frankfurt", "menú", "menu"],
        ["camiseta", "sudadera", "gorra", "tote", "poster", "póster", "vinilo", "disco"]]

    /// Color e icono de la ficha según lo que parece ser el producto.
    func aspecto(_ n: String) -> (color: UInt32, icono: Icono) {
        let colores: [UInt32] = [0xFF8A6100, 0xFF14538A, 0xFF8A2C2C, 0xFF5B2A86, 0xFF1F6B3A, 0xFF2B4C7E]
        let iconos: [Icono] = [.jarra, .botella, .botella, .copa, .bocata, .camiseta]
        for w in n.lowercased().split(whereSeparator: { !$0.isLetter }).map(String.init) {
            for (g, claves) in App.grupos.enumerated() {
                for k in claves where k.count > 3 ? w.hasPrefix(k) : w == k { return (colores[g], iconos[g]) }
            }
        }
        return (0xFF33333F, .etiqueta)
    }

    func categoriaDe(_ p: J) -> String {
        let c = p["categoria"].s.trimmingCharacters(in: .whitespaces).lowercased()
        return c.isEmpty || c == "general" ? "otros" : c
    }

    func mayuscula(_ c: String) -> String { c.prefix(1).uppercased() + c.dropFirst() }

    func carta() {
        // Lo que se haya agotado o quitado sale del pedido
        for id in ordenPedido {
            let hay = productos.first { $0["id"].s == id }
            if hay == nil || hay!["agotado"].b { ponerPedido(id, 0) }
        }
        var categorias: [String] = []
        for p in productos where !categorias.contains(categoriaDe(p)) { categorias.append(categoriaDe(p)) }
        if !categorias.contains(categoria) || categorias.count < 2 { categoria = "" }

        nueva(nombre, nil, identidad: "carta-" + categoria)
        enCarta = numero
        pantalla.turno = true
        if categorias.count > 1 {
            for c in [""] + categorias {
                pantalla.pestanas.append(Boton(titulo: c.isEmpty ? "Todo" : mayuscula(c), color: categoria == c ? Color_.verde : Color_.gris, tamano: 16,
                                               tocar: { self.categoria = c; self.carta() }))
            }
        }
        if productos.isEmpty { texto("Todavía no hay productos. Añádelos en Más opciones, Productos y precios.", 18, Color_.suave) }
        var fichas: [Ficha] = []
        for p in productos {
            if !categoria.isEmpty && categoriaDe(p) != categoria { continue }
            let id = p["id"].s
            let agotado = p["agotado"].b
            let a = aspecto(p["nombre"].s)
            let detalle = agotado ? "AGOTADO" : euros(p["precio"].i) + oferta(p) + (p["quedan"].hay ? "\nQuedan \(p["quedan"].i)" : "")
            fichas.append(Ficha(id: id, titulo: p["nombre"].s + "\n" + detalle, color: agotado ? 0xFF6B6B73 : a.color, icono: a.icono, cuantos: pedido[id],
                tocar: {
                    if agotado { self.preguntarAgotado(p); return }
                    let n = self.pedido[id] ?? 0
                    if n < 50 { self.ponerPedido(id, n + 1) }
                    self.dispositivo.vibrar(20)
                    self.carta()
                },
                quitar: { self.ponerPedido(id, (self.pedido[id] ?? 0) - 1); self.carta() },
                mantener: { self.preguntarAgotado(p) }))
        }
        if !fichas.isEmpty { pantalla.elementos.append(.fichas(fichas)) }
        // Todo lo que se usa a menudo, abajo: al alcance del pulgar
        func rapido(_ i: Icono, _ t: String, _ al: @escaping () -> Void) -> Pieza {
            .boton(Boton(titulo: t, color: Color_.gris, icono: i, tamano: 13, tocar: al))
        }
        pantalla.barra = [
            Fila(piezas: [
                // Abajo solo lo urgente; lo demás, en «Más». En apoyo se sale con la flecha
                enApoyo ? rapido(.chat, "Chat") { self.abrirChats() } : rapido(.ayuda, "Ayuda") { self.pedirAyuda() },
                rapido(.mas, sinLeer > 0 ? "Más (chat nuevo)" : "Más") { self.menuPuesto() }], alto: 60),
            Fila(piezas: [
                .boton(Boton(titulo: "Vaciar", color: Color_.gris, activo: total > 0, tocar: { self.vaciarPedido(); self.carta() }), ancho: 100),
                .boton(Boton(titulo: "Cobrar " + euros(total), color: Color_.verde, tamano: 28, tocar: {
                    if self.total > 0 { self.cobrar() } else { self.aviso("El pedido está vacío") }
                }))], alto: 84)]
    }

    func preguntarAgotado(_ p: J) {
        if ocupado { return }
        let era = p["agotado"].b
        let n = p["nombre"].s
        confirmar(era ? "¿Vuelve a haber \(n)?" : "¿\(n) agotado? En las barras se marca para todas.") {
            self.agotar(p, !era) { self.carta() }
        }
    }

    func agotar(_ p: J, _ si: Bool, _ despues: @escaping () -> Void) {
        pedir("agotado", ["id": p["id"].s, "agotado": si], { d in
            self.productos = d["productos"].a
            despues()
        })
    }

    func pantallaAgotados() {
        nueva("Agotados", { self.carta() }, identidad: "agotados")
        texto("Toca un producto para marcarlo o quitarle la marca.", 16, Color_.suave)
        for p in productos {
            let fuera = p["agotado"].b
            boton(p["nombre"].s + (fuera ? "  · AGOTADO" : ""), fuera ? Color_.rojo : Color_.gris, {
                self.agotar(p, !fuera) { self.pantallaAgotados() }
            })
        }
    }

    func menuPuesto() {
        nueva("Más opciones", { self.carta() })
        opcion(.tarjeta, "Consultar saldo de una pulsera", Color_.gris, { self.consultarSaldo { self.menuPuesto() } })
        botonRecargar({ self.menuPuesto() })
        opcion(.chat, sinLeer > 0 ? "Chat (hay mensajes nuevos)" : "Chat", Color_.gris, { self.abrirChats() })
        opcion(.lista, "Ventas y anulaciones", Color_.gris, { self.ventas() })
        opcion(.caja, cajaAbierta.hay ? "Cerrar caja" : "Abrir caja", Color_.gris, { self.cambiarCaja() })
        opcion(.lista, "Cierre de caja de hoy", Color_.gris, { self.ficha("cierre", nil, { self.menuPuesto() }) })
        opcion(.etiqueta, "Productos y precios", Color_.gris, { self.abrirProductos() })
        opcion(.etiqueta, "Ofertas", Color_.gris, { self.ofertas("ofertas", [:]) })
        opcion(.mal, "Agotados", Color_.gris, { self.pantallaAgotados() })
        opcion(.sol, sol ? "Volver al modo oscuro" : "Modo sol", Color_.gris, { self.cambiarTema { self.menuPuesto() } })
        opcion(.girar, "Actualizar carta", Color_.gris, { self.vaciarPedido(); self.puesto() })
        pie()
    }

    // MARK: - Ofertas del puesto

    func ofertas(_ accion: String, _ c: [String: Any]) {
        pedir(accion, c, { d in
            self.nueva("Ofertas", { self.puesto() })
            self.texto("Las aprueba la organización y se activan solas a su hora. En las barras valen para todas.", 16, Color_.claro)
            self.boton("Proponer una oferta", Color_.rojo, { self.proponer() })
            for o in d["ofertas"].a {
                let e = o["estado"].s
                self.texto(o["texto"].s + "\n" + (e == "pendiente" ? "Esperando respuesta" : e == "aprobada" ? "Aprobada" : "Rechazada"),
                           18, e == "aprobada" ? 0xFF5FD98A : Color_.texto)
                if e == "pendiente" { self.boton("Retirar", Color_.gris, { self.ofertas("oferta_retirar", ["id": o["id"].s]) }) }
            }
        })
    }

    func proponer() {
        let volver = { self.ofertas("ofertas", [:]) }
        nueva("¿Qué producto?", volver)
        for p in productos {
            boton(p["nombre"].s + "  " + euros(p["precio"].i), Color_.gris, {
                self.nueva(p["nombre"].s, volver)
                self.boton("2x1", Color_.rojo, { self.horario(p, "2x1", "") })
                self.boton("3x2", Color_.rojo, { self.horario(p, "3x2", "") })
                self.boton("Precio especial", Color_.rojo, {
                    self.preguntar("Precio de oferta en euros", .decimal) { t in
                        if !t.isEmpty { self.horario(p, "precio", t) }
                    }
                })
            })
        }
    }

    /// Día y horas de la oferta, escritos a mano (2028-06-24 y 18:00).
    func horario(_ p: J, _ tipo: String, _ precio: String) {
        nueva(p["nombre"].s + " " + (tipo == "precio" ? precio + " €" : tipo), { self.proponer() })
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        texto("Día (año-mes-día)", 15, Color_.suave)
        let dia = campo("2028-06-24", .usuario)
        let luego = Date().addingTimeInterval(3600)   // desde la próxima hora en punto, dos horas
        let h = Calendar.current.component(.hour, from: luego)
        dia.texto = f.string(from: luego)
        texto("Desde (hora:minutos)", 15, Color_.suave)
        let de = campo("18:00", .usuario)
        de.texto = String(format: "%02d:00", h)
        texto("Hasta", 15, Color_.suave)
        let a = campo("20:00", .usuario)
        a.texto = String(format: "%02d:00", (h + 2) % 24)
        boton("Enviar para que la aprueben", Color_.verde, {
            if self.ocupado { return }
            self.ofertas("oferta_proponer", ["producto": p["id"].s, "tipo": tipo, "precio": precio, "dia": dia.texto, "de": de.texto, "a": a.texto])
        })
    }

    // MARK: - Productos del puesto

    func abrirProductos() {
        if !bloqueado { editarProductos(""); return }
        pedirPin("Precios cerrados. PIN maestro") { pin in self.editarProductos(pin) }
    }

    func editarProductos(_ pin: String) {
        pedir("productos_abrir", ["pin": pin], { d in self.listaProductos(pin, d["productos"].a) })
    }

    func listaProductos(_ pin: String, _ lista: [J]) {
        productos = lista
        vaciarPedido()
        nueva("Productos y precios", { self.carta() }, identidad: "productos")
        boton("Añadir producto", Color_.rojo, { self.producto(pin, nil) })
        for p in lista {
            boton(p["nombre"].s + "  " + euros(p["precio"].i), Color_.gris, { self.producto(pin, p) })
        }
    }

    /// Alta (p == nil) o cambio de un producto.
    func producto(_ pin: String, _ p: J?) {
        let n = Campo("Nombre", .frase), precio = Campo("Precio en euros", .decimal)
        let stock = Campo("Unidades que quedan (vacío: no contar)", .numero)
        if let p = p {
            n.texto = p["nombre"].s
            precio.texto = String(format: "%.2f", p["precio"].d / 100)
        }
        let habia = p.map { $0["stock"].hay ? $0["stock"].s : "" } ?? ""
        stock.texto = habia
        pintarProducto(pin, p, n, precio, stock, habia, p == nil ? "bebidas" : (p!["categoria"].hay ? p!["categoria"].s : "general"))
    }

    private func pintarProducto(_ pin: String, _ p: J?, _ n: Campo, _ precio: Campo, _ stock: Campo, _ habia: String, _ elegida: String) {
        nueva(p == nil ? "Producto nuevo" : "Cambiar producto", { self.listaProductos(pin, self.productos) }, identidad: "producto")
        pantalla.elementos.append(.campo(n))
        pantalla.elementos.append(.campo(precio))
        texto("Unidades que quedan (vacío: no contar)", 15, Color_.suave)
        pantalla.elementos.append(.campo(stock))
        texto("Categoría (pestaña en la carta)", 15, Color_.suave)
        let todas = ["bebidas", "combinados", "comida", "snack", "postre", "merch", "general"]
        var k = 0
        while k < todas.count {
            var piezas: [Pieza] = todas[k..<min(k + 3, todas.count)].map { c in
                .boton(Boton(titulo: c == "general" ? "Otros" : mayuscula(c), color: elegida == c ? Color_.verde : Color_.gris, tamano: 14,
                             tocar: { self.pintarProducto(pin, p, n, precio, stock, habia, c) }))
            }
            while piezas.count < 3 { piezas.append(.hueco) }
            fila(piezas, 52)
            k += 3
        }
        let vuelta: (J) -> Void = { d in self.listaProductos(pin, d["productos"].a) }
        boton("Guardar", Color_.verde, {
            if self.ocupado { return }
            var c: [String: Any] = ["pin": pin, "id": p?["id"].s ?? "", "nombre": n.texto.trimmingCharacters(in: .whitespaces),
                                    "precio": precio.texto.trimmingCharacters(in: .whitespaces), "categoria": elegida]
            let ahora = stock.texto.trimmingCharacters(in: .whitespaces)
            if ahora != habia { c["stock"] = ahora }
            self.pedir("producto_guardar", c, vuelta)
        })
        if let p = p {
            boton("Quitar este producto", Color_.gris, {
                self.confirmar("¿Quitar \(p["nombre"].s)?") {
                    self.pedir("producto_borrar", ["pin": pin, "id": p["id"].s], vuelta)
                }
            })
        }
    }

    // MARK: - Cobrar

    func cobrar() {
        let volver = { self.carta() }
        let importeTotal = total
        let lineas: [[String: Any]] = ordenPedido.map { ["id": $0, "cantidad": pedido[$0] ?? 0] }
        nueva("Cobrar", volver)
        texto(euros(importeTotal), 56, Color_.texto, centrado: true)
        for p in productos {
            if let n = pedido[p["id"].s] { filaImporte("\(n) x \(p["nombre"].s)", importe(p, n)) }
        }
        pantalla.elementos.append(.icono(.tarjeta, tam: 64, color: Color_.suave))
        texto("Acerca la pulsera al móvil", 24, Color_.texto, centrado: true)
        if conVales { boton("Pagar con vale de equipo", Color_.gris, { self.pagarConVale(lineas, volver) }) }
        esperarPulsera(sola: true) { uid in
            let ref = Api.ref()
            // Si la red acaba de fallar no se hace esperar a la cola de clientes
            if Date() < self.sinRedHasta && self.cola.puede(uid, importeTotal).isEmpty {
                self.cobrarSinRed(ref, uid, importeTotal, lineas, volver)
                return
            }
            self.cobrarAhora(["ref": ref, "pulsera": uid, "lineas": lineas, "total": importeTotal], volver)
        }
    }

    func cobrarAhora(_ c: [String: Any], _ volver: @escaping () -> Void) {
        let uid = c["pulsera"] as? String ?? ""
        let importeTotal = c["total"] as? Int ?? 0
        let ref = c["ref"] as? String ?? ""
        let lineas = c["lineas"] as? [[String: Any]] ?? []
        nueva("Cobrando...", nil)
        pedir("cobrar", c, { d in
            self.sinRedHasta = .distantPast
            self.cola.gastado(uid, importeTotal)
            self.vaciarPedido()
            self.resultado(true, "Cobrado " + self.euros(importeTotal), "Le quedan " + self.euros(d["saldo_real"].i + d["saldo_tokens"].i), volver)
        }, sinRed: {
            self.sinRedHasta = Date().addingTimeInterval(20)
            let motivo = self.cola.puede(uid, importeTotal)
            var opciones = [
                OpcionDialogo(titulo: "Reintentar", tocar: { self.cobrarAhora(c, volver) }),
                OpcionDialogo(titulo: "Dejarlo", tocar: {
                    self.aviso("Comprueba la lista de ventas antes de repetir")
                    volver()
                })]
            if motivo.isEmpty {
                opciones.insert(OpcionDialogo(titulo: "Cobrar sin conexión", tocar: { self.cobrarSinRed(ref, uid, importeTotal, lineas, volver) }), at: 0)
            }
            self.dialogo = Dialogo(titulo: "Sin conexión",
                mensaje: motivo.isEmpty ? "Puedes cobrarlo sin conexión: se envía solo y no se cobrará dos veces." : motivo + ". Si reintentas no se cobrará dos veces.",
                opciones: opciones)
        })
    }

    func cobrarSinRed(_ ref: String, _ uid: String, _ importeTotal: Int, _ lineas: [[String: Any]], _ volver: @escaping () -> Void) {
        cola.encolar(ref, uid, importeTotal, lineas)
        vaciarPedido()
        resultado(true, "Cobrado " + euros(importeTotal), "Sin conexión. Se enviará solo.", volver)
    }

    func pagarConVale(_ lineas: [[String: Any]], _ volver: @escaping () -> Void) {
        nueva("Vale de equipo", volver)
        texto("Acerca la pulsera del vale", 28, Color_.texto, centrado: true)
        esperarPulsera(sola: true) { uid in
            // Con «operacion», reintentar tras un corte no gasta dos veces las consumiciones
            self.operacion("vale_usar", ["ref": Api.ref(), "pulsera": uid, "lineas": lineas], { d in
                self.vaciarPedido()
                self.resultado(true, "Servido con vale", "\(d["nombre"].s)\nLe quedan \(d["quedan"].i)", volver)
            }, volver)
        }
    }

    func cambiarCaja() {
        let abrir = !cajaAbierta.hay
        if !abrir && cola.pendientes > 0 {
            aviso("Hay ventas sin enviar. Espera a tener conexión para cerrar la caja.")
            enviarVentas()
            return
        }
        preguntar(abrir ? "Efectivo al abrir la caja" : "Efectivo al cerrar la caja", .decimal) { t in
            self.operacion(abrir ? "caja_abrir" : "caja_cerrar", ["efectivo": t.isEmpty ? "0" : t], { _ in
                self.aviso(abrir ? "Caja abierta" : "Caja cerrada")
                self.puesto()
            }, { self.inicio() })
        }
    }

    // MARK: - Ventas, correcciones y anulaciones

    func ventas() {
        nueva("Últimas ventas", { self.carta() }, identidad: "ventas")
        let aqui = numero
        pedir("ventas", nil, { d in
            if aqui != self.numero { return }
            let v = d["ventas"].a
            if v.isEmpty { self.texto("Todavía no hay ventas.", 18, Color_.claro) }
            for x in v {
                let linea = x["hora"].s + "  " + self.euros(x["importe"].i)
                let vale = x["vale"].b
                self.texto((vale ? x["hora"].s + "  Vale" : linea)
                    + (x["anulada"].b ? "  (anulada)" : x["corregida"].b ? "  (corregida)" : "") + "\n" + x["detalle"].s, 16)
                if x["anulada"].b { continue }
                if vale {
                    self.boton("Anular este vale de las " + x["hora"].s, Color_.gris, {
                        self.confirmar("¿Anular? Las consumiciones vuelven a la pulsera.") {
                            self.pedir("anular", ["txn": x["id"].s], { _ in
                                self.aviso("Vale anulado")
                                self.ventas()
                            })
                        }
                    })
                    continue
                }
                let corregida = x["corregida"].b
                self.boton((corregida ? "Ver cambios " : "Corregir o anular ") + linea, Color_.gris, {
                    if corregida { self.verCambios(x, linea) } else { self.abrirCorreccion(x, linea) }
                })
            }
        })
    }

    /// Cómo era la venta, qué se ha cambiado y cómo está.
    func verCambios(_ x: J, _ linea: String) {
        nueva("Venta " + linea, { self.ventas() })
        let o = x["original"]
        if o.hay {
            texto("Original: " + euros(o["importe"].i), 18)
            texto(o["detalle"].s, 16, Color_.claro)
        }
        for k in x["correcciones"].a {
            texto("Cambio a las \(k["hora"].s) · \(k["quien"].s)", 18, 0xFFFFC14D)
            texto(k["cambios"].s + "\n" + euros(k["antes"].i) + " pasa a " + euros(k["despues"].i), 16, Color_.claro)
        }
        texto("Ahora: " + euros(x["importe"].i), 18)
        texto(x["detalle"].s, 16, Color_.claro)
        boton("Corregir o anular", Color_.gris, { self.abrirCorreccion(x, linea) })
    }

    func abrirCorreccion(_ x: J, _ linea: String) {
        corregirVenta(x, linea, x["lineas"].a.map { $0["cantidad"].i }, [])
    }

    /// quedan = cómo deben quedar las líneas de la venta; nuevos = productos que se añaden.
    func corregirVenta(_ x: J, _ linea: String, _ quedan: [Int], _ nuevos: [(String, Int)]) {
        let lista = { self.ventas() }
        nueva("Venta " + linea, lista, identidad: "corregir")
        texto("Deja la venta como se ha servido de verdad.", 16, Color_.claro)
        let lineas = x["lineas"].a
        for i in quedan.indices {
            let l = lineas[i]
            let habia = l["cantidad"].i
            filaCantidad(l["nombre"].s, "\(quedan[i])" + (quedan[i] == habia ? "" : " (antes \(habia))"),
                menos: { var q = quedan; if q[i] > 0 { q[i] -= 1 }; self.corregirVenta(x, linea, q, nuevos) },
                mas: { var q = quedan; if q[i] < 50 { q[i] += 1 }; self.corregirVenta(x, linea, q, nuevos) })
        }
        for i in nuevos.indices {
            let (id, n) = nuevos[i]
            filaCantidad(nombreProducto(id), "\(n) (añadido)",
                menos: { var m = nuevos; if n > 1 { m[i].1 = n - 1 } else { m.remove(at: i) }; self.corregirVenta(x, linea, quedan, m) },
                mas: { var m = nuevos; if n < 50 { m[i].1 = n + 1 }; self.corregirVenta(x, linea, quedan, m) })
        }
        boton("Añadir otro producto", Color_.gris, { self.elegirProducto(x, linea, quedan, nuevos) })
        boton("Guardar la corrección", Color_.verde, { self.guardarCorreccion(x, quedan, nuevos, lista) })
        boton("Anular toda la venta", Color_.rojo, {
            self.confirmar("¿Anular la venta de las \(linea) y devolver el saldo?") {
                self.operacion("anular", ["txn": x["id"].s], { _ in
                    self.aviso("Venta anulada")
                    self.ventas()
                }, lista)
            }
        })
    }

    func filaCantidad(_ nombreP: String, _ cuantos: String, menos: @escaping () -> Void, mas: @escaping () -> Void) {
        texto(nombreP, 18)
        fila([.boton(Boton(titulo: "Quitar", color: Color_.gris, tocar: menos)), .texto(cuantos),
              .boton(Boton(titulo: "Poner", color: Color_.gris, tocar: mas))], 60)
    }

    func nombreProducto(_ id: String) -> String {
        productos.first { $0["id"].s == id }?["nombre"].s ?? "Producto"
    }

    /// Si el producto elegido ya estaba en la venta, sube su línea; si no, se añade.
    func elegirProducto(_ x: J, _ linea: String, _ quedan: [Int], _ nuevos: [(String, Int)]) {
        nueva("Añadir producto", { self.corregirVenta(x, linea, quedan, nuevos) })
        let lineas = x["lineas"].a
        for p in productos {
            boton(p["nombre"].s + " · " + euros(p["precio"].i), Color_.gris, {
                var q = quedan, m = nuevos
                if let n = q.indices.first(where: { lineas[$0]["nombre"].s.replacingOccurrences(of: " (oferta)", with: "") == p["nombre"].s }) {
                    if q[n] < 50 { q[n] += 1 }
                } else if let n = m.firstIndex(where: { $0.0 == p["id"].s }) {
                    m[n].1 = min(50, m[n].1 + 1)
                } else {
                    m.append((p["id"].s, 1))
                }
                self.corregirVenta(x, linea, q, m)
            })
        }
    }

    /// Primero pregunta al servidor cuánto cambia; si hay que cobrar más, pide la pulsera.
    func guardarCorreccion(_ x: J, _ quedan: [Int], _ nuevos: [(String, Int)], _ lista: @escaping () -> Void) {
        let lineas = x["lineas"].a
        let cambia = !nuevos.isEmpty || quedan.indices.contains { quedan[$0] != lineas[$0]["cantidad"].i }
        if !cambia { aviso("No has cambiado nada"); return }
        if quedan.reduce(0, +) + nuevos.count == 0 { aviso("Si no queda nada, usa Anular toda la venta"); return }
        let txn = x["id"].s
        let visto = x["importe"].i
        let mas: [[String: Any]] = nuevos.map { ["id": $0.0, "cantidad": $0.1] }
        pedir("corregir", ["txn": txn, "quedan": quedan, "nuevos": mas, "visto": visto, "simular": true], { d in
            let importeNuevo = d["importe"].i
            let subida = d["subida"].i
            var base: [String: Any] = ["ref": Api.ref(), "txn": txn, "quedan": quedan, "nuevos": mas, "visto": visto, "esperado": importeNuevo]
            if subida > 0 {
                self.nueva("Cobrar \(self.euros(subida)) más", lista)
                self.texto("La venta pasa a \(self.euros(importeNuevo)). Acerca la misma pulsera con la que se pagó.", 20)
                self.esperarPulsera(sola: true) { uid in
                    base["ref"] = Api.ref()
                    base["pulsera"] = uid
                    self.aplicarCorreccion(base, lista)
                }
            } else {
                let devuelto = d["devuelto"].i
                self.confirmar("La venta pasa de \(self.euros(visto)) a \(self.euros(importeNuevo)). "
                    + (devuelto > 0 ? "¿Devolver \(self.euros(devuelto)) a la pulsera?" : "¿Guardar el cambio?")) {
                    self.aplicarCorreccion(base, lista)
                }
            }
        })
    }

    func aplicarCorreccion(_ cuerpo: [String: Any], _ lista: @escaping () -> Void) {
        operacion("corregir", cuerpo, { r in
            self.resultado(true, r["msg"].s, "Ahora la venta es de " + self.euros(r["importe"].i), lista)
        }, lista)
    }
}
