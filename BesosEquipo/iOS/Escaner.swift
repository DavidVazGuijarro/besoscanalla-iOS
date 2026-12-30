import AVFoundation
import SwiftUI
import UIKit

/// La cámara leyendo códigos QR, dentro de la pantalla.
struct Escaner: UIViewRepresentable {
    let leido: (String) -> Void

    func makeCoordinator() -> Coordinador { Coordinador(leido) }

    func makeUIView(context: Context) -> VistaCamara {
        let v = VistaCamara()
        v.backgroundColor = .black
        context.coordinator.arrancar(v)
        return v
    }

    func updateUIView(_ uiView: VistaCamara, context: Context) { context.coordinator.leido = leido }

    static func dismantleUIView(_ uiView: VistaCamara, coordinator: Coordinador) { coordinator.parar() }

    final class VistaCamara: UIView {
        override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
        var vista: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    }

    final class Coordinador: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var leido: (String) -> Void
        private let sesion = AVCaptureSession()
        private let cola = DispatchQueue(label: "bc.camara")

        init(_ leido: @escaping (String) -> Void) { self.leido = leido }

        func arrancar(_ v: VistaCamara) {
            v.vista.session = sesion
            v.vista.videoGravity = .resizeAspectFill
            AVCaptureDevice.requestAccess(for: .video) { si in
                if !si { return }
                self.cola.async {
                    guard let camara = AVCaptureDevice.default(for: .video),
                          let entrada = try? AVCaptureDeviceInput(device: camara), self.sesion.canAddInput(entrada) else { return }
                    self.sesion.addInput(entrada)
                    let salida = AVCaptureMetadataOutput()
                    guard self.sesion.canAddOutput(salida) else { return }
                    self.sesion.addOutput(salida)
                    salida.setMetadataObjectsDelegate(self, queue: DispatchQueue.main)
                    salida.metadataObjectTypes = [.qr]
                    self.sesion.startRunning()
                }
            }
        }

        func parar() { cola.async { self.sesion.stopRunning() } }

        func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
            if let c = metadataObjects.first as? AVMetadataMachineReadableCodeObject, let t = c.stringValue { leido(t) }
        }
    }
}
