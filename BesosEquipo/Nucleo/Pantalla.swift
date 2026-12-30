import Foundation

// Lo que hay en pantalla, descrito sin nada de iOS: así todo el comportamiento se prueba en el ordenador.

enum Color_ {
    static let rojo: UInt32 = 0xFFE3121B
    static let verde: UInt32 = 0xFF127A3A
    static let ambar: UInt32 = 0xFF9A6200
    static let azul: UInt32 = 0xFF1D4E89
    static let morado: UInt32 = 0xFF6B3FA0
    static let blancoFijo: UInt32 = 0xFFFEFFFF   // sobre rojo o verde: no cambia con el modo sol
    // Estos cuatro cambian con el tema: la vista los traduce
    static let texto: UInt32 = 0xFFFFFFFF
    static let suave: UInt32 = 0x00000001
    static let gris: UInt32 = 0x00000002      // botón secundario
    static let fondo: UInt32 = 0x00000003     // botón de poco uso
    static let claro: UInt32 = 0xFFCCCCCC
}

enum Icono: Int {
    case atras, mas, bien, mal, persona, ajustes, entrada, vaso, bolsa, tarjeta, lista, caja, etiqueta, girar, candado,
         chat, ayuda, sol, jarra, botella, copa, bocata, camiseta
}

enum TipoCampo { case texto, frase, nombre, usuario, clave, numero, decimal, pin, codigo, teclado }

final class Campo {
    let pista: String
    let tipo: TipoCampo
    var texto = ""
    init(_ pista: String, _ tipo: TipoCampo) { self.pista = pista; self.tipo = tipo }
}

struct Boton {
    var titulo: String
    var color: UInt32
    var icono: Icono? = nil
    var tamano = 18
    var colorTexto: UInt32? = nil
    var activo = true
    var cuantos = 0        // número de cosas pendientes, en la esquina de una tarjeta
    var tocar: () -> Void
}

enum Pieza {
    case boton(Boton, ancho: Int? = nil)
    case texto(String)
    case campo(Campo)
    case hueco
}

struct Fila {
    var piezas: [Pieza]
    var alto: Int
}

struct Ficha {
    var id: String
    var titulo: String
    var color: UInt32
    var icono: Icono
    var cuantos: Int?
    var tocar: () -> Void
    var quitar: () -> Void
    var mantener: () -> Void
}

enum Elemento {
    case texto(String, tam: Int, color: UInt32, centrado: Bool)
    case boton(Boton)
    case fila(Fila)
    case campo(Campo)
    case escaner
    case importe(String, Int)
    case dato(String, String)
    case movimiento(que: String, detalle: String, cuanto: String, color: UInt32, tachado: Bool)
    case globo(cabecera: String, texto: String, admin: Bool)
    case fichas([Ficha])
    case mosaico([Boton])
    case icono(Icono, tam: Int, color: UInt32)
}

struct Tira {
    var texto: String
    var color: UInt32
    var tocar: (() -> Void)?
}

struct Pantalla {
    var identidad = ""
    var titulo = ""
    var sub = ""
    var sinCabecera = false
    var turno = false      // pantalla principal: lleva la tarjeta del turno
    var fondo: UInt32? = nil
    var centrada = false
    var volver: (() -> Void)? = nil
    var avisos: [Tira] = []
    var pestanas: [Boton] = []
    var elementos: [Elemento] = []
    var barra: [Fila] = []
    var abajo = false   // bajar hasta el final (chat)
}

struct OpcionDialogo {
    var titulo: String
    var tocar: (() -> Void)?
}

struct Dialogo {
    var titulo: String
    var mensaje = ""
    var campo: Campo? = nil
    var opciones: [OpcionDialogo]
}

/// Lo que solo el aparato sabe hacer.
protocol Dispositivo: AnyObject {
    var nombre: String { get }
    var sistema: String { get }
    var version: String { get }
    var hayNFC: Bool { get }
    func leerPulsera(_ al: @escaping (String) -> Void)
    func dejarDeLeer()
    func vibrar(_ ms: Int)
    func sonar(_ bien: Bool)
    /// Sonido y vibración sin parar hasta que se apague.
    func alarma(_ si: Bool)
    func bateria() -> (nivel: Int, cargando: Bool)
    func ubicar(_ si: Bool)
    var posicion: (lat: Double, lon: Double, precision: Int)? { get }
    func abrirMapa(_ lat: Double, _ lon: Double)
    func abrirWeb(_ url: String)
    func despues(_ segundos: Double, _ f: @escaping () -> Void)
    /// Ejecuta el trabajo fuera del hilo de la pantalla y vuelve a él.
    func fuera(_ cual: Int, _ trabajo: @escaping () -> Void)
    func dentro(_ f: @escaping () -> Void)
}
