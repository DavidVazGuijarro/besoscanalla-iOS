import Foundation

// Horas, cierre de caja e instrucciones.
extension App {
    /// Pantalla que manda el servidor: bloques de datos, una lista para entrar en el detalle y su PDF.
    func ficha(_ accion: String, _ cuerpo: [String: Any]?, _ volver: @escaping () -> Void) {
        let esta: () -> Void = { self.ficha(accion, cuerpo, volver) }
        pedir(accion, cuerpo, { d in
            self.nueva(d["titulo"].s, volver)
            let pdf = d["pdf"].s
            if !pdf.isEmpty { self.opcion(.lista, "Abrir en PDF", Color_.gris, { self.dispositivo.abrirWeb(self.api.base + pdf) }) }
            let correo = d["correo"].s
            if !correo.isEmpty { self.opcion(.lista, "Enviar por correo", Color_.gris, {
                self.confirmar("¿Enviar este resumen a \(correo)?") {
                    if self.ocupado { return }
                    self.pedir("reparto_enviar", ["puesto": d["puesto"].s], { r in self.aviso(r["msg"].s) })
                }
            }) }
            if d["lista"].hay {
                let lista = d["lista"].v as? [Any] ?? []
                if lista.isEmpty { self.texto("Todavía no hay datos.", 18, Color_.claro) }
                for v in lista {
                    let x = J(v)
                    self.boton(x["nombre"].s + "\n" + x["detalle"].s, Color_.gris, {
                        let pin = cuerpo?["pin"] as? String ?? ""
                        if accion == "reparto" {
                            self.ficha("reparto_de", ["puesto": x["id"].s], esta)
                        } else if accion == "horas_equipo" {
                            self.ficha("horas_de", ["pin": pin, "persona": x["id"].s], esta)
                        } else {
                            self.ficha("cierre_de", ["pin": pin, "puesto": x["id"].s, "dia": d["dia"].s], esta)
                        }
                    })
                }
            }
            for b in d["bloques"].v as? [Any] ?? [] {
                self.texto(J(b)["titulo"].s, 18, Color_.claro)
                for f in J(b)["filas"].v as? [Any] ?? [] {
                    let par = f as? [Any] ?? []
                    self.pantalla.elementos.append(.dato(par.count > 0 ? J(par[0]).s : "", par.count > 1 ? J(par[1]).s : ""))
                }
            }
            let antes = d["antes"].s
            if !antes.isEmpty {
                self.boton("Día anterior", Color_.fondo, { self.ficha("cierres", ["pin": cuerpo?["pin"] as? String ?? "", "dia": antes], volver) })
            }
        })
    }

    func guardarCopiaGuias(_ d: J) {
        if let v = d.v, let datos = try? JSONSerialization.data(withJSONObject: v), let t = String(data: datos, encoding: .utf8) {
            guardar("guias", t)
        }
    }

    /// Se guardan en el móvil para poder leerlas cuando no hay red.
    func guardarGuias() {
        if api.token.isEmpty { return }
        dispositivo.fuera(1) {
            guard let d = try? self.api.llamar("guias", nil) else { return }
            self.dispositivo.dentro { self.guardarCopiaGuias(d) }
        }
    }

    func instrucciones(_ volver: @escaping () -> Void) {
        nueva("Instrucciones y plan B", volver)
        let esta: () -> Void = { self.instrucciones(volver) }
        var lista: [Any] = []
        if let t = pref.leer("guias"), let datos = t.data(using: .utf8), let o = try? JSONSerialization.jsonObject(with: datos) {
            lista = J(o)["guias"].v as? [Any] ?? []
        }
        if lista.isEmpty {
            texto("Todavía no se han descargado. Mientras tanto: avisa al responsable de tu zona. Sin red en una barra no se cobra salvo que el cobro sin conexión esté activado, y no se apunta nada a deber. Emergencias: 112.", 18)
        }
        for v in lista {
            let g = J(v)
            let id = g["id"].s
            if !esAdmin && !["plan_b", "contactos", "general", seccion].contains(id) { continue }
            opcion(id == "plan_b" ? .ayuda : .lista, g["titulo"].s, id == "plan_b" ? Color_.rojo : Color_.gris, {
                self.nueva(g["titulo"].s, esta)
                self.texto(g["texto"].s, 18)
            })
        }
        boton("Actualizar", Color_.fondo, {
            if self.ocupado { return }
            self.pedir("guias", nil, { d in
                self.guardarCopiaGuias(d)
                self.aviso("Instrucciones actualizadas")
                self.instrucciones(volver)
            })
        })
    }

    func botonGuias(_ volver: @escaping () -> Void) {
        boton("Instrucciones y plan B", Color_.gris, { self.instrucciones(volver) })
    }
}
