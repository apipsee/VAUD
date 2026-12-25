import SwiftUI
import AVFoundation

final class CameraPreviewUIView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }

    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }

    override func layoutSubviews() {
        super.layoutSubviews()
        applyPortraitOrientation()
    }

    func applyPortraitOrientation() {
        guard let connection = previewLayer.connection else { return }
        if #available(iOS 17.0, *) {
            if connection.isVideoRotationAngleSupported(90) {
                connection.videoRotationAngle = 90
            }
        } else if connection.isVideoOrientationSupported {
            connection.videoOrientation = .portrait
        }
    }
}

/// Live camera preview with tap-to-focus and pinch-to-zoom gestures.
struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession
    let zoom: CGFloat
    var onFocus: (CGPoint) -> Void = { _ in }
    var onFocusDevicePoint: (CGPoint) -> Void = { _ in }
    var onPinchZoom: (CGFloat) -> Void = { _ in }

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> CameraPreviewUIView {
        let view = CameraPreviewUIView()
        view.backgroundColor = .black
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        view.applyPortraitOrientation()

        let tap = UITapGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handleTap(_:)))
        let pinch = UIPinchGestureRecognizer(target: context.coordinator, action: #selector(Coordinator.handlePinch(_:)))
        view.addGestureRecognizer(tap)
        view.addGestureRecognizer(pinch)
        context.coordinator.view = view
        return view
    }

    func updateUIView(_ uiView: CameraPreviewUIView, context: Context) {
        context.coordinator.parent = self
        if uiView.previewLayer.session !== session {
            uiView.previewLayer.session = session
        }
        uiView.applyPortraitOrientation()
    }

    final class Coordinator: NSObject {
        var parent: CameraPreviewView
        weak var view: CameraPreviewUIView?
        private var startZoom: CGFloat = 1.0

        init(_ parent: CameraPreviewView) {
            self.parent = parent
        }

        @objc func handleTap(_ gesture: UITapGestureRecognizer) {
            guard let view else { return }
            let point = gesture.location(in: view)
            parent.onFocus(point)
            if let devicePoint = view.previewLayer.captureDevicePointConverted(fromLayerPoint: point) {
                parent.onFocusDevicePoint(devicePoint)
            }
        }

        @objc func handlePinch(_ gesture: UIPinchGestureRecognizer) {
            switch gesture.state {
            case .began:
                startZoom = parent.zoom
            case .changed:
                parent.onPinchZoom(startZoom * gesture.scale)
            default:
                break
            }
        }
    }
}
