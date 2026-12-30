import SwiftUI
import UIKit

/// Los colores de la app; el modo sol es fondo blanco y letra negra para leerse a pleno día.
struct Tema {
    let sol: Bool
    var fondo: Color { c(sol ? 0xFFFFFFFF : 0xFF0A0A0E) }
    var superficie: Color { c(sol ? 0xFFEDEDF2 : 0xFF15151C) }
    var borde: Color { c(sol ? 0xFF6E6E7A : 0xFF34343F) }
    var texto: Color { c(sol ? 0xFF000000 : 0xFFFFFFFF) }
    var suave: Color { c(sol ? 0xFF3A3A44 : 0xFFA8A8B4) }

    func c(_ v: UInt32) -> Color {
        Color(.sRGB, red: Double((v >> 16) & 0xFF) / 255, green: Double((v >> 8) & 0xFF) / 255,
              blue: Double(v & 0xFF) / 255, opacity: Double(v >> 24) / 255)
    }

    /// Traduce los colores pensados para fondo oscuro.
    func letra(_ v: UInt32) -> Color {
        if v == Color_.texto { return texto }
        if v == Color_.suave || v == Color_.claro { return suave }
        if !sol { return c(v) }
        if v == 0xFFFFC14D { return c(0xFF7A4B00) }
        if v == 0xFF5BD68A || v == 0xFF5FD98A { return c(0xFF0B6B2E) }
        if v == 0xFFFF6B6B { return c(0xFFB00012) }
        return c(v)
    }
}

func simbolo(_ i: Icono) -> String {
    switch i {
    case .atras: return "chevron.left"
    case .mas: return "ellipsis"
    case .bien: return "checkmark.circle"
    case .mal: return "xmark.circle"
    case .persona: return "person"
    case .ajustes: return "gearshape"
    case .entrada: return "ticket"
    case .vaso: return "wineglass"
    case .bolsa: return "bag"
    case .tarjeta: return "creditcard"
    case .lista: return "list.bullet"
    case .caja: return "shippingbox"
    case .etiqueta: return "tag"
    case .girar: return "arrow.triangle.2.circlepath"
    case .candado: return "lock"
    case .chat: return "bubble.left"
    case .ayuda: return "questionmark.circle"
    case .sol: return "sun.max"
    case .jarra: return "mug"
    case .botella: return "drop"
    case .copa: return "wineglass"
    case .bocata: return "fork.knife"
    case .camiseta: return "tshirt"
    }
}

struct Principal: View {
    @EnvironmentObject var tienda: Tienda
    var app: App { tienda.app }
    var tema: Tema { Tema(sol: app.sol) }

    var body: some View {
        let p = app.pantalla
        ZStack {
            (p.fondo.map { tema.c($0) } ?? tema.fondo).ignoresSafeArea()
            VStack(spacing: 0) {
                if !p.sinCabecera { cabecera(p) }
                if p.turno && !app.persona.isEmpty { turno }
                ForEach(Array(p.avisos.enumerated()), id: \.offset) { _, t in tira(t) }
                if !p.pestanas.isEmpty { pestanas(p) }
                contenido(p)
                if !p.barra.isEmpty { barra(p) }
            }
            if let d = app.dialogo { DialogoVista(dialogo: d, tema: tema) }
            if !app.mensaje.isEmpty {
                VStack {
                    Spacer()
                    Text(app.mensaje)
                        .font(.system(size: 16))
                        .foregroundColor(.white)
                        .multilineTextAlignment(.center)
                        .padding(14)
                        .background(tema.c(0xF0303038))
                        .cornerRadius(14)
                        .padding(.horizontal, 20)
                        .padding(.bottom, 90)
                }
                .allowsHitTesting(false)
            }
        }
        .preferredColorScheme(app.sol ? .light : .dark)
    }

    private func cabecera(_ p: Pantalla) -> some View {
        HStack(spacing: 8) {
            if p.volver != nil {
                Button(action: { app.tocar { app.atras() } }) {
                    Image(systemName: simbolo(.atras)).font(.system(size: 22, weight: .semibold))
                        .foregroundColor(tema.texto).frame(width: 48, height: 48)
                }
                .accessibilityLabel("Volver")
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(p.titulo).font(.system(size: 20, weight: .bold)).foregroundColor(tema.texto)
                if !(p.turno && !app.persona.isEmpty) && !p.sub.isEmpty { Text(p.sub).font(.system(size: 13)).foregroundColor(tema.suave) }
                if !(p.turno && !app.persona.isEmpty) && !app.lineaHoras.isEmpty { Text(app.lineaHoras).font(.system(size: 13)).foregroundColor(tema.suave) }
            }
            Spacer()
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 8)
        .frame(minHeight: 64)
        .background(tema.superficie.ignoresSafeArea(edges: .top))
    }

    /// Quién eres y cómo va tu turno, con el descanso al lado.
    private var turno: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(app.persona + (app.cubriendo && !app.enApoyo ? " (cubre a \(app.titular))" : ""))
                    .font(.system(size: 17, weight: .bold)).foregroundColor(tema.texto)
                if !app.lineaHoras.isEmpty { Text(app.lineaHoras).font(.system(size: 13)).foregroundColor(tema.suave) }
            }
            Spacer()
            if !app.enApoyo {
                BotonVista(boton: Boton(titulo: "Descanso", color: Color_.gris, tamano: 15, tocar: { app.miJornada() }),
                           tema: tema, alto: 48, ancho: nil, estirar: false)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(tema.superficie)
        .cornerRadius(14)
        .padding(.horizontal, 8)
        .padding(.top, 6)
    }

    private func tira(_ t: Tira) -> some View {
        Text(t.texto)
            .font(.system(size: 15))
            .foregroundColor(.white)
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background(tema.c(t.color))
            .contentShape(Rectangle())
            .onTapGesture { if let f = t.tocar { app.tocar(f) } }
    }

    private func pestanas(_ p: Pantalla) -> some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(Array(p.pestanas.enumerated()), id: \.offset) { _, b in
                    BotonVista(boton: b, tema: tema, alto: 48, ancho: nil, estirar: false)
                }
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)
        }
    }

    private func contenido(_ p: Pantalla) -> some View {
        GeometryReader { geo in
            ScrollViewReader { salto in
                ScrollView {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(Array(p.elementos.enumerated()), id: \.offset) { _, e in
                            elemento(e, columnas: geo.size.width >= 600 ? 3 : 2)
                        }
                        Color.clear.frame(height: 1).id("fin")
                    }
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .frame(maxWidth: .infinity, minHeight: p.centrada ? geo.size.height : nil, alignment: p.centrada ? .center : .topLeading)
                }
                .scrollDismissesKeyboard(.interactively)
                .onChange(of: p.elementos.count) { _ in
                    if p.abajo { salto.scrollTo("fin", anchor: .bottom) }
                }
            }
            .id(p.identidad)
        }
    }

    @ViewBuilder
    private func elemento(_ e: Elemento, columnas: Int) -> some View {
        switch e {
        case .texto(let t, let tam, let color, let centrado):
            Text(t)
                .font(.system(size: CGFloat(tam)))
                .foregroundColor(tema.letra(color))
                .multilineTextAlignment(centrado ? .center : .leading)
                .frame(maxWidth: .infinity, alignment: centrado ? .center : .leading)
        case .boton(let b):
            BotonVista(boton: b, tema: tema, alto: 64, ancho: nil, estirar: true)
        case .fila(let f):
            FilaVista(fila: f, tema: tema)
        case .campo(let c):
            if c.tipo == .teclado { TecladoVista(campo: c, tema: tema) } else { CampoVista(campo: c, tema: tema) }
        case .escaner:
            Escaner { t in app.qrLeido(t) }
                .frame(height: 320)
                .cornerRadius(14)
        case .dato(let que, let cuanto):
            HStack {
                Text(que).font(.system(size: 17)).foregroundColor(tema.texto)
                Spacer()
                Text(cuanto).font(.system(size: 17)).foregroundColor(tema.suave).multilineTextAlignment(.trailing)
            }
        case .importe(let que, let centimos):
            HStack {
                Text(que).font(.system(size: 20)).foregroundColor(tema.texto)
                Spacer()
                Text(App.euros(centimos)).font(.system(size: 20)).foregroundColor(tema.suave)
            }
        case .movimiento(let que, let detalle, let cuanto, let color, let tachado):
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(que).font(.system(size: 16)).foregroundColor(tema.texto)
                    Text(detalle).font(.system(size: 14)).foregroundColor(tema.suave)
                }
                Spacer()
                Text(cuanto).font(.system(size: 17)).strikethrough(tachado).foregroundColor(tema.letra(color))
            }
            .padding(12)
            .background(tema.superficie)
            .cornerRadius(14)
        case .globo(let cabecera, let texto, let admin):
            VStack(alignment: .leading, spacing: 3) {
                Text(cabecera).font(.system(size: 13)).foregroundColor(tema.suave)
                Text(texto).font(.system(size: 18)).foregroundColor(tema.texto)
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(tema.superficie)
            .overlay(RoundedRectangle(cornerRadius: 12).stroke(admin ? tema.c(Color_.rojo) : tema.borde, lineWidth: 1))
        case .fichas(let fichas):
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columnas), spacing: 8) {
                ForEach(fichas, id: \.id) { f in FichaVista(ficha: f, tema: tema) }
            }
        case .mosaico(let tarjetas):
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: columnas), spacing: 8) {
                ForEach(Array(tarjetas.enumerated()), id: \.offset) { _, b in TarjetaVista(boton: b, tema: tema) }
            }
        case .icono(let i, let tam, let color):
            Image(systemName: simbolo(i))
                .font(.system(size: CGFloat(tam) * 0.8))
                .foregroundColor(tema.letra(color))
                .frame(maxWidth: .infinity, minHeight: CGFloat(tam))
        }
    }

    private func barra(_ p: Pantalla) -> some View {
        VStack(spacing: 8) {
            ForEach(Array(p.barra.enumerated()), id: \.offset) { _, f in FilaVista(fila: f, tema: tema) }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(tema.superficie.ignoresSafeArea(edges: .bottom))
    }
}

struct BotonVista: View {
    @EnvironmentObject var tienda: Tienda
    let boton: Boton
    let tema: Tema
    let alto: CGFloat
    let ancho: CGFloat?
    let estirar: Bool

    private var relleno: Color {
        if boton.color == Color_.gris { return tema.superficie }
        if boton.color == Color_.fondo { return .clear }
        return tema.c(boton.color)
    }
    private var letra: Color {
        if let c = boton.colorTexto { return tema.letra(c) }
        if boton.color == Color_.gris { return tema.texto }
        if boton.color == Color_.fondo { return tema.suave }
        return .white
    }

    var body: some View {
        Button(action: { tienda.app.tocar(boton.tocar) }) {
            contenido
                .foregroundColor(letra)
                .frame(maxWidth: estirar && ancho == nil ? .infinity : ancho, minHeight: alto)
                .padding(.horizontal, ancho == nil && !estirar ? 14 : 4)
                .background(relleno)
                .cornerRadius(14)
                .overlay(RoundedRectangle(cornerRadius: 14).stroke(boton.color == Color_.gris ? tema.borde : .clear, lineWidth: 1))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .opacity(boton.activo ? 1 : 0.45)
    }

    @ViewBuilder
    private var contenido: some View {
        let fuerte = boton.color == Color_.rojo || boton.color == Color_.verde
        let titulo = Text(boton.titulo).font(.system(size: CGFloat(boton.tamano), weight: fuerte ? .bold : .regular))
            .multilineTextAlignment(.center)
            .minimumScaleFactor(0.6)
        if let i = boton.icono {
            if alto <= 60 {   // barra de abajo: icono encima
                VStack(spacing: 4) {
                    Image(systemName: simbolo(i)).font(.system(size: 20))
                    titulo.lineLimit(1)
                }
            } else {
                HStack(spacing: 16) {
                    Image(systemName: simbolo(i)).font(.system(size: 22)).frame(width: 28)
                    titulo
                    Spacer()
                }
                .padding(.leading, 14)
            }
        } else {
            titulo
        }
    }
}

struct TarjetaVista: View {
    @EnvironmentObject var tienda: Tienda
    let boton: Boton
    let tema: Tema

    var body: some View {
        let gris = boton.color == Color_.gris
        ZStack(alignment: .topTrailing) {
            tarjeta(gris)
            if boton.cuantos > 0 {
                Text("\(boton.cuantos)").font(.system(size: 16, weight: .bold)).foregroundColor(.black)
                    .frame(width: 32, height: 32).background(Color.white).clipShape(Circle()).padding(6)
                    .allowsHitTesting(false)
            }
        }
    }

    private func tarjeta(_ gris: Bool) -> some View {
        Button(action: { tienda.app.tocar(boton.tocar) }) {
            VStack(spacing: 8) {
                Image(systemName: simbolo(boton.icono ?? .mas)).font(.system(size: 28))
                Text(boton.titulo).font(.system(size: 16)).multilineTextAlignment(.center).minimumScaleFactor(0.7)
            }
            .foregroundColor(gris ? tema.texto : .white)
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108)
            .background(gris ? tema.superficie : tema.c(boton.color))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(gris ? tema.borde : .clear, lineWidth: 1))
        }
        .buttonStyle(.plain)
    }
}

struct FilaVista: View {
    let fila: Fila
    let tema: Tema

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Array(fila.piezas.enumerated()), id: \.offset) { _, p in
                switch p {
                case .boton(let b, let ancho):
                    BotonVista(boton: b, tema: tema, alto: CGFloat(fila.alto), ancho: ancho.map { CGFloat($0) }, estirar: true)
                case .texto(let t):
                    Text(t).font(.system(size: 20)).foregroundColor(tema.texto).frame(maxWidth: .infinity)
                case .campo(let c):
                    CampoVista(campo: c, tema: tema)
                case .hueco:
                    Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                }
            }
        }
    }
}

struct CampoVista: View {
    @EnvironmentObject var tienda: Tienda
    let campo: Campo
    let tema: Tema

    private var texto: Binding<String> {
        Binding(get: { campo.texto }, set: { v in
            campo.texto = v
            tienda.objectWillChange.send()
        })
    }
    private var teclas: UIKeyboardType {
        switch campo.tipo {
        case .numero, .pin, .teclado: return .numberPad
        case .decimal: return .decimalPad
        case .usuario: return .emailAddress
        default: return .default
        }
    }
    private var mayusculas: TextInputAutocapitalization {
        switch campo.tipo {
        case .codigo: return .characters
        case .nombre: return .words
        case .frase: return .sentences
        default: return .never
        }
    }

    var body: some View {
        Group {
            if campo.tipo == .clave || campo.tipo == .pin {
                SecureField(campo.pista, text: texto)
            } else {
                TextField(campo.pista, text: texto)
            }
        }
        .font(.system(size: 18))
        .foregroundColor(tema.texto)
        .keyboardType(teclas)
        .textInputAutocapitalization(mayusculas)
        .autocorrectionDisabled(campo.tipo != .frase)
        .padding(14)
        .background(tema.superficie)
        .overlay(RoundedRectangle(cornerRadius: 12).stroke(tema.borde, lineWidth: 1))
    }
}

/// Teclado numérico propio, grande; el número se ve tapado.
struct TecladoVista: View {
    @EnvironmentObject var tienda: Tienda
    let campo: Campo
    let tema: Tema

    var body: some View {
        VStack(spacing: 8) {
            Text(campo.texto.isEmpty ? campo.pista : String(repeating: "•", count: campo.texto.count))
                .font(.system(size: 26))
                .foregroundColor(campo.texto.isEmpty ? tema.suave : tema.texto)
                .frame(maxWidth: .infinity, minHeight: 56)
                .background(tema.superficie)
                .cornerRadius(12)
            ForEach([["1", "2", "3"], ["4", "5", "6"], ["7", "8", "9"], ["Borrar", "0", ""]], id: \.self) { linea in
                HStack(spacing: 8) {
                    ForEach(linea, id: \.self) { k in
                        if k.isEmpty {
                            Color.clear.frame(maxWidth: .infinity, maxHeight: 1)
                        } else {
                            BotonVista(boton: Boton(titulo: k, color: Color_.gris, tamano: k.count == 1 ? 26 : 16, tocar: { pulsar(k) }),
                                       tema: tema, alto: 62, ancho: nil, estirar: true)
                        }
                    }
                }
            }
        }
    }

    private func pulsar(_ k: String) {
        if k == "Borrar" {
            if !campo.texto.isEmpty { campo.texto.removeLast() }
        } else if campo.texto.count < 8 {
            campo.texto += k
        }
    }
}

struct FichaVista: View {
    @EnvironmentObject var tienda: Tienda
    let ficha: Ficha
    let tema: Tema

    var body: some View {
        ZStack {
            VStack(spacing: 6) {
                Image(systemName: simbolo(ficha.icono)).font(.system(size: 28))
                // Nombre, precio bien grande y, debajo y en pequeño, oferta y existencias
                ForEach(Array(ficha.titulo.components(separatedBy: "\n").enumerated()), id: \.offset) { i, linea in
                    Text(linea).font(.system(size: i == 1 ? 25 : i == 0 ? 17 : 13, weight: i < 2 ? .bold : .regular))
                        .multilineTextAlignment(.center).lineLimit(i == 0 ? 2 : 1).minimumScaleFactor(0.6)
                }
            }
            .foregroundColor(.white)
            .padding(6)
            .frame(maxWidth: .infinity, minHeight: 168, maxHeight: 168)
            .background(tema.c(ficha.color))
            .cornerRadius(14)
            .overlay(RoundedRectangle(cornerRadius: 14).stroke(ficha.cuantos == nil ? .clear : tema.texto, lineWidth: 4))
            .contentShape(Rectangle())
            .onTapGesture { tienda.app.tocar(ficha.tocar) }
            .onLongPressGesture { tienda.app.tocar(ficha.mantener) }

            if let n = ficha.cuantos {
                VStack {
                    HStack {
                        Spacer()
                        Text("\(n)").font(.system(size: 20, weight: .bold)).foregroundColor(.black)
                            .frame(width: 36, height: 36).background(Color.white).clipShape(Circle())
                    }
                    Spacer()
                    HStack {
                        Spacer()
                        Button(action: { tienda.app.tocar(ficha.quitar) }) {
                            Image(systemName: "minus").font(.system(size: 22, weight: .bold)).foregroundColor(.white)
                                .frame(width: 48, height: 40).background(tema.c(0x99000000)).cornerRadius(14)
                        }
                        .accessibilityLabel("Quitar uno")
                    }
                }
                .padding(6)
            }
        }
        .frame(height: 168)
    }
}

struct DialogoVista: View {
    @EnvironmentObject var tienda: Tienda
    let dialogo: Dialogo
    let tema: Tema

    var body: some View {
        ZStack {
            Color.black.opacity(0.6).ignoresSafeArea()
            VStack(alignment: .leading, spacing: 14) {
                Text(dialogo.titulo).font(.system(size: 20, weight: .bold)).foregroundColor(tema.texto)
                if !dialogo.mensaje.isEmpty { Text(dialogo.mensaje).font(.system(size: 17)).foregroundColor(tema.texto) }
                if let c = dialogo.campo { CampoVista(campo: c, tema: tema) }
                // Con muchas opciones, la lista se desliza
                if dialogo.opciones.count > 4 { ScrollView { botones }.frame(maxHeight: 380) } else { botones }
            }
            .padding(20)
            .background(tema.superficie)
            .cornerRadius(18)
            .padding(.horizontal, 24)
        }
    }

    private var botones: some View {
        VStack(spacing: 14) {
                ForEach(Array(dialogo.opciones.enumerated()), id: \.offset) { i, o in
                    Button(action: { tienda.app.elegirDialogo(o) }) {
                        Text(o.titulo)
                            .font(.system(size: 18, weight: i == 0 ? .bold : .regular))
                            .foregroundColor(i == 0 ? .white : tema.texto)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .background(i == 0 ? tema.c(Color_.verde) : tema.fondo)
                            .cornerRadius(12)
                    }
                    .buttonStyle(.plain)
                }
        }
    }
}
