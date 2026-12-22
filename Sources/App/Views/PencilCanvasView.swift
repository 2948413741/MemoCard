import SwiftUI
import PencilKit
import MemoCardCore

/// Interactive Apple Pencil / finger sticky-note canvas backed by PencilKit.
struct PencilCanvasView: View {
    @Binding var drawingData: Data?
    let paperStyle: PaperStyle
    let stickyColor: StickyColor
    var isEditable: Bool = true
    var showToolPicker: Bool = true
    var canvasHeight: CGFloat = 340
    var onDrawingCommitted: ((Data?, UIImage?) -> Void)?

    @State private var canvasReference = CanvasControllerBox()
    @State private var allowsFingerDrawing = true

    var body: some View {
        VStack(spacing: 8) {
            if isEditable {
                HStack(spacing: 10) {
                    Label("Apple Pencil 手写便签", systemImage: "pencil.tip.crop.circle")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)

                    Spacer()

                    Toggle(isOn: $allowsFingerDrawing) {
                        Text("允许手指绘制")
                            .font(.caption)
                    }
                    .toggleStyle(.button)
                    .controlSize(.small)

                    Button {
                        canvasReference.undo()
                    } label: {
                        Image(systemName: "arrow.uturn.backward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("撤销")

                    Button {
                        canvasReference.redo()
                    } label: {
                        Image(systemName: "arrow.uturn.forward")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("重做")

                    Button(role: .destructive) {
                        canvasReference.clear()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                    .help("清空画布")
                }
            }

            ZStack {
                PaperBackgroundView(style: paperStyle, stickyColor: stickyColor)

                PKCanvasRepresentable(
                    drawingData: $drawingData,
                    isEditable: isEditable,
                    showToolPicker: showToolPicker,
                    allowsFingerDrawing: allowsFingerDrawing,
                    controllerBox: canvasReference,
                    onDrawingCommitted: onDrawingCommitted
                )
            }
            .frame(minHeight: canvasHeight)
            .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(stickyColor.accentColor.opacity(0.35), lineWidth: 1)
            )
        }
    }
}

final class CanvasControllerBox {
    weak var canvasView: PKCanvasView?
    var commitCallback: (() -> Void)?

    func undo() {
        canvasView?.undoManager?.undo()
        commitCallback?()
    }

    func redo() {
        canvasView?.undoManager?.redo()
        commitCallback?()
    }

    func clear() {
        canvasView?.drawing = PKDrawing()
        commitCallback?()
    }
}

private struct PKCanvasRepresentable: UIViewRepresentable {
    @Binding var drawingData: Data?
    let isEditable: Bool
    let showToolPicker: Bool
    let allowsFingerDrawing: Bool
    let controllerBox: CanvasControllerBox
    let onDrawingCommitted: ((Data?, UIImage?) -> Void)?

    func makeCoordinator() -> Coordinator {
        Coordinator(drawingData: $drawingData, onDrawingCommitted: onDrawingCommitted)
    }

    func makeUIView(context: Context) -> PKCanvasView {
        let canvas = PKCanvasView()
        canvas.backgroundColor = .clear
        canvas.isOpaque = false
        canvas.delegate = context.coordinator
        canvas.isUserInteractionEnabled = isEditable
        canvas.drawingPolicy = allowsFingerDrawing ? .anyInput : .pencilOnly
        canvas.tool = PKInkingTool(.pen, color: .label, width: 3.5)

        if let data = drawingData, let loaded = try? PKDrawing(data: data) {
            canvas.drawing = loaded
            context.coordinator.lastSyncedData = data
        }

        controllerBox.canvasView = canvas
        controllerBox.commitCallback = { [weak coordinator = context.coordinator, weak canvas] in
            guard let coordinator, let canvas else { return }
            coordinator.commit(canvasView: canvas)
        }

        if isEditable && showToolPicker {
            context.coordinator.attachToolPicker(to: canvas)
        }

        return canvas
    }

    func updateUIView(_ uiView: PKCanvasView, context: Context) {
        uiView.isUserInteractionEnabled = isEditable
        uiView.drawingPolicy = allowsFingerDrawing ? .anyInput : .pencilOnly

        if drawingData != context.coordinator.lastSyncedData {
            if let data = drawingData, let loaded = try? PKDrawing(data: data) {
                uiView.drawing = loaded
                context.coordinator.lastSyncedData = data
            } else if drawingData == nil {
                uiView.drawing = PKDrawing()
                context.coordinator.lastSyncedData = nil
            }
        }

        if isEditable && showToolPicker {
            context.coordinator.attachToolPicker(to: uiView)
        } else {
            context.coordinator.detachToolPicker(from: uiView)
        }
    }

    final class Coordinator: NSObject, PKCanvasViewDelegate {
        @Binding var drawingData: Data?
        let onDrawingCommitted: ((Data?, UIImage?) -> Void)?
        var lastSyncedData: Data?
        private let toolPicker = PKToolPicker()
        private var isPickerAttached = false

        init(drawingData: Binding<Data?>, onDrawingCommitted: ((Data?, UIImage?) -> Void)?) {
            _drawingData = drawingData
            self.onDrawingCommitted = onDrawingCommitted
        }

        func attachToolPicker(to canvas: PKCanvasView) {
            guard !isPickerAttached else { return }
            isPickerAttached = true
            toolPicker.setVisible(true, forFirstResponder: canvas)
            toolPicker.addObserver(canvas)
            DispatchQueue.main.async {
                if canvas.window != nil {
                    canvas.becomeFirstResponder()
                }
            }
        }

        func detachToolPicker(from canvas: PKCanvasView) {
            guard isPickerAttached else { return }
            isPickerAttached = false
            toolPicker.setVisible(false, forFirstResponder: canvas)
            toolPicker.removeObserver(canvas)
            if canvas.isFirstResponder {
                canvas.resignFirstResponder()
            }
        }

        func canvasViewDrawingDidChange(_ canvasView: PKCanvasView) {
            commit(canvasView: canvasView)
        }

        func commit(canvasView: PKCanvasView) {
            let drawing = canvasView.drawing
            if drawing.strokes.isEmpty {
                lastSyncedData = nil
                DispatchQueue.main.async { [weak self] in
                    self?.drawingData = nil
                    self?.onDrawingCommitted?(nil, nil)
                }
                return
            }

            let data = drawing.dataRepresentation()
            lastSyncedData = data

            // Render crisp light-background snapshot so thumbnails & Vision OCR are always legible.
            let bounds = drawing.bounds.insetBy(dx: -24, dy: -24)
            let renderRect = bounds.isEmpty ? CGRect(x: 0, y: 0, width: 400, height: 300) : bounds
            var snapshotImage: UIImage?
            let lightTraits = UITraitCollection(userInterfaceStyle: .light)
            lightTraits.performAsCurrent {
                let raw = drawing.image(from: renderRect, scale: 2.0)
                let format = UIGraphicsImageRendererFormat.default()
                format.scale = 1.0
                let renderer = UIGraphicsImageRenderer(size: raw.size, format: format)
                snapshotImage = renderer.image { ctx in
                    UIColor.white.setFill()
                    ctx.fill(CGRect(origin: .zero, size: raw.size))
                    raw.draw(at: .zero)
                }
            }

            DispatchQueue.main.async { [weak self] in
                self?.drawingData = data
                self?.onDrawingCommitted?(data, snapshotImage)
            }
        }
    }
}
