import AVFoundation
import SwiftUI

struct CodeScannerView: UIViewControllerRepresentable {
    final class Coordinator: NSObject, AVCaptureMetadataOutputObjectsDelegate {
        var parent: CodeScannerView
        private var lastValue = ""
        private var lastDelivery = Date.distantPast

        init(parent: CodeScannerView) { self.parent = parent }

        func metadataOutput(_ output: AVCaptureMetadataOutput,
                            didOutput metadataObjects: [AVMetadataObject],
                            from connection: AVCaptureConnection) {
            // Prefer book barcodes when a frame contains several different codes.
            let objects = metadataObjects.compactMap { $0 as? AVMetadataMachineReadableCodeObject }
            let object = objects.first { $0.stringValue.flatMap(BookISBN.normalize) != nil } ?? objects.first
            guard let value = object?.stringValue,
                  value != lastValue || Date().timeIntervalSince(lastDelivery) > 2 else { return }
            lastValue = value
            lastDelivery = Date()
            parent.onScanned(value)
        }
    }

    let onScanned: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }
    func makeUIViewController(context: Context) -> ScannerViewController {
        ScannerViewController(delegate: context.coordinator)
    }
    func updateUIViewController(_ controller: ScannerViewController, context: Context) {
        context.coordinator.parent = self
    }
    static func dismantleUIViewController(_ controller: ScannerViewController, coordinator: Coordinator) {
        controller.stop()
    }
}

final class ScannerViewController: UIViewController {
    private let session = AVCaptureSession()
    private let sessionQueue = DispatchQueue(label: "CollectionHub.Scanner")
    private let metadataDelegate: AVCaptureMetadataOutputObjectsDelegate
    private var preview: AVCaptureVideoPreviewLayer?
    private var isVisible = false
    private let statusLabel = UILabel()

    init(delegate: AVCaptureMetadataOutputObjectsDelegate) {
        metadataDelegate = delegate
        super.init(nibName: nil, bundle: nil)
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        statusLabel.textColor = .white
        statusLabel.font = .preferredFont(forTextStyle: .subheadline)
        statusLabel.numberOfLines = 0
        statusLabel.textAlignment = .center
        statusLabel.text = "正在准备相机…"
        statusLabel.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(statusLabel)
        NSLayoutConstraint.activate([
            statusLabel.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 24),
            statusLabel.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -24),
            statusLabel.centerYAnchor.constraint(equalTo: view.centerYAnchor)
        ])
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        isVisible = true
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .authorized: configureAndStart()
        case .notDetermined:
            AVCaptureDevice.requestAccess(for: .video) { [weak self] granted in
                DispatchQueue.main.async {
                    guard let self, self.isVisible else { return }
                    if granted { self.configureAndStart() }
                    else { self.showStatus("相机权限未开启。可前往系统设置允许访问，或使用手动输入。") }
                }
            }
        default: showStatus("相机权限未开启。可前往系统设置允许访问，或使用手动输入。")
        }
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        preview?.frame = view.bounds
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        isVisible = false
        stop()
    }

    func stop() {
        sessionQueue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    private func showStatus(_ text: String) {
        statusLabel.text = text
        statusLabel.isHidden = false
    }

    private func configureAndStart() {
        sessionQueue.async { [weak self] in
            guard let self else { return }
            if self.session.inputs.isEmpty {
                guard let device = AVCaptureDevice.default(for: .video),
                      let input = try? AVCaptureDeviceInput(device: device), self.session.canAddInput(input) else {
                    DispatchQueue.main.async { self.showStatus("当前设备无法使用相机，请手动输入 ISBN。") }
                    return
                }
                self.session.beginConfiguration()
                self.session.addInput(input)
                let output = AVCaptureMetadataOutput()
                guard self.session.canAddOutput(output) else {
                    self.session.commitConfiguration()
                    DispatchQueue.main.async { self.showStatus("相机暂时不可用，请手动输入 ISBN。") }
                    return
                }
                self.session.addOutput(output)
                output.setMetadataObjectsDelegate(self.metadataDelegate, queue: .main)
                output.metadataObjectTypes = [.ean8, .ean13, .qr, .code128].filter { output.availableMetadataObjectTypes.contains($0) }
                self.session.commitConfiguration()
            }
            DispatchQueue.main.async {
                guard self.isVisible else { return }
                if self.preview == nil {
                    let preview = AVCaptureVideoPreviewLayer(session: self.session)
                    preview.videoGravity = .resizeAspectFill
                    preview.frame = self.view.bounds
                    self.view.layer.insertSublayer(preview, at: 0)
                    self.preview = preview
                }
                self.statusLabel.isHidden = true
                self.sessionQueue.async { if !self.session.isRunning { self.session.startRunning() } }
            }
        }
    }
}
