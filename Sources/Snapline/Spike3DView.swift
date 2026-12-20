import AppKit
import SceneKit
import SnaplineCore
import SwiftUI

/// Original SceneKit 3D Done Spike rendering archived workday receipts
/// impaled on a machined stainless-steel shaft with orbit/zoom and slip controls.
struct Spike3DViewport: NSViewRepresentable {
    let items: [SnapItem]
    let tags: [TagCategory]
    var onMove: (UUID, Double, Double, Double) -> Void
    var onScale: (UUID, Double) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    func makeNSView(context: Context) -> InteractiveSpikeView {
        let view = InteractiveSpikeView()
        view.coordinator = context.coordinator
        view.scene = buildScene()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = false
        view.autoenablesDefaultLighting = false
        context.coordinator.syncSlips(items: items, tags: tags, in: view.scene!)
        return view
    }

    func updateNSView(_ view: InteractiveSpikeView, context: Context) {
        context.coordinator.parent = self
        if let scene = view.scene {
            context.coordinator.syncSlips(items: items, tags: tags, in: scene)
        }
    }

    private func buildScene() -> SCNScene {
        let scene = SCNScene()

        // Camera
        let cameraNode = SCNNode()
        let camera = SCNCamera()
        camera.fieldOfView = 36
        cameraNode.camera = camera
        cameraNode.position = SCNVector3(0, 2.2, 6.2)
        cameraNode.look(at: SCNVector3(0, 1.5, 0))
        scene.rootNode.addChildNode(cameraNode)

        // Root pivot for orbit rotation.
        let pivot = SCNNode()
        pivot.name = "spikePivot"
        scene.rootNode.addChildNode(pivot)

        // Base plinth
        let baseGeo = SCNCylinder(radius: 1.05, height: 0.22)
        baseGeo.firstMaterial?.diffuse.contents = NSColor(srgbRed: 0.08, green: 0.11, blue: 0.16, alpha: 1)
        baseGeo.firstMaterial?.metalness.contents = 0.65
        baseGeo.firstMaterial?.roughness.contents = 0.30
        let baseNode = SCNNode(geometry: baseGeo)
        baseNode.position = SCNVector3(0, 0.11, 0)
        pivot.addChildNode(baseNode)

        // Brushed steel collar
        let collarGeo = SCNCylinder(radius: 0.28, height: 0.10)
        collarGeo.firstMaterial?.diffuse.contents = NSColor(white: 0.78, alpha: 1)
        collarGeo.firstMaterial?.metalness.contents = 0.92
        collarGeo.firstMaterial?.roughness.contents = 0.22
        let collar = SCNNode(geometry: collarGeo)
        collar.position = SCNVector3(0, 0.26, 0)
        pivot.addChildNode(collar)

        // Tapered steel shaft + point
        let shaftGeo = SCNCylinder(radius: 0.055, height: 3.1)
        shaftGeo.firstMaterial?.diffuse.contents = NSColor(white: 0.85, alpha: 1)
        shaftGeo.firstMaterial?.metalness.contents = 0.95
        shaftGeo.firstMaterial?.roughness.contents = 0.18
        let shaft = SCNNode(geometry: shaftGeo)
        shaft.position = SCNVector3(0, 1.82, 0)
        pivot.addChildNode(shaft)

        let tipGeo = SCNCone(topRadius: 0.002, bottomRadius: 0.055, height: 0.24)
        tipGeo.firstMaterial = shaftGeo.firstMaterial
        let tip = SCNNode(geometry: tipGeo)
        tip.position = SCNVector3(0, 3.49, 0)
        pivot.addChildNode(tip)

        // Lighting rig
        let keyLight = SCNNode()
        keyLight.light = SCNLight()
        keyLight.light?.type = .omni
        keyLight.light?.intensity = 1100
        keyLight.position = SCNVector3(4, 6, 5)
        scene.rootNode.addChildNode(keyLight)

        let rimLight = SCNNode()
        rimLight.light = SCNLight()
        rimLight.light?.type = .omni
        rimLight.light?.intensity = 600
        rimLight.light?.color = NSColor(srgbRed: 0.35, green: 0.75, blue: 0.98, alpha: 1)
        rimLight.position = SCNVector3(-4, 3, -3)
        scene.rootNode.addChildNode(rimLight)

        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 280
        scene.rootNode.addChildNode(ambient)

        return scene
    }

    final class Coordinator {
        var parent: Spike3DViewport
        private var slipNodes: [UUID: SCNNode] = [:]

        init(parent: Spike3DViewport) { self.parent = parent }

        func syncSlips(items: [SnapItem], tags: [TagCategory], in scene: SCNScene) {
            guard let pivot = scene.rootNode.childNode(withName: "spikePivot", recursively: false) else { return }
            let shown = Array(items.prefix(12))
            let validIDs = Set(shown.map(\.id))

            for (id, node) in slipNodes where !validIDs.contains(id) {
                node.removeFromParentNode()
                slipNodes.removeValue(forKey: id)
            }

            let tagLookup = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, $0) })

            for (index, item) in shown.enumerated() {
                let node: SCNNode
                if let existing = slipNodes[item.id] {
                    node = existing
                } else {
                    let plane = SCNPlane(width: 1.9, height: 0.92)
                    plane.cornerRadius = 0.04
                    let mat = SCNMaterial()
                    mat.isDoubleSided = true
                    mat.roughness.contents = 0.75
                    plane.materials = [mat]
                    node = SCNNode(geometry: plane)
                    node.name = "slip:\(item.id.uuidString)"
                    pivot.addChildNode(node)
                    slipNodes[item.id] = node
                }

                let y = item.spike.y == 1.25 ? (0.78 + Double(index) * 0.21) : item.spike.y
                node.position = SCNVector3(item.spike.x, min(y, 3.05), item.spike.z)
                node.eulerAngles = SCNVector3(-Double.pi / 2.25, Double(index % 5 - 2) * 0.14, 0)
                let s = Float(item.spike.scale)
                node.scale = SCNVector3(s, s, s)

                if let mat = node.geometry?.firstMaterial {
                    mat.diffuse.contents = renderReceiptTexture(for: item, tag: item.tagID.flatMap { tagLookup[$0] })
                }
            }
        }

        private func renderReceiptTexture(for item: SnapItem, tag: TagCategory?) -> NSImage {
            let size = NSSize(width: 680, height: 320)
            let image = NSImage(size: size)
            image.lockFocus()

            let bgColor: NSColor = {
                guard let hex = tag?.colorHex else {
                    return NSColor(srgbRed: 0.96, green: 0.95, blue: 0.91, alpha: 1)
                }
                return NSColor(
                    srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                    green: CGFloat((hex >> 8) & 0xFF) / 255,
                    blue: CGFloat(hex & 0xFF) / 255,
                    alpha: 1
                )
            }()
            bgColor.setFill()
            NSBezierPath(rect: NSRect(origin: .zero, size: size)).fill()

            let isDarkBg: Bool = {
                guard let hex = tag?.colorHex else { return false }
                let lum = 0.299 * Double((hex >> 16) & 0xFF) / 255
                    + 0.587 * Double((hex >> 8) & 0xFF) / 255
                    + 0.114 * Double(hex & 0xFF) / 255
                return lum < 0.56
            }()
            let ink = isDarkBg ? NSColor.white : NSColor(white: 0.12, alpha: 1)
            let muted = ink.withAlphaComponent(0.62)

            // Crisp border
            ink.withAlphaComponent(0.25).setStroke()
            let border = NSBezierPath(rect: NSRect(x: 16, y: 16, width: size.width - 32, height: size.height - 32))
            border.lineWidth = 2
            border.stroke()

            let brandAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 18, weight: .bold),
                .foregroundColor: muted
            ]
            ("SNAPLINE · DONE" as NSString).draw(at: NSPoint(x: 38, y: 262), withAttributes: brandAttrs)

            let titleAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 32, weight: .bold),
                .foregroundColor: ink
            ]
            let titleRect = NSRect(x: 38, y: 140, width: size.width - 76, height: 108)
            (item.title.uppercased() as NSString).draw(in: titleRect, withAttributes: titleAttrs)

            let formatter = DateFormatter()
            formatter.dateStyle = .short
            formatter.timeStyle = .short
            let created = formatter.string(from: item.createdAt)
            let done = item.archivedAt.map { formatter.string(from: $0) } ?? "—"
            let metaAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 17, weight: .medium),
                .foregroundColor: muted
            ]
            ("CREATED \(created)   ·   DONE \(done)" as NSString).draw(at: NSPoint(x: 38, y: 42), withAttributes: metaAttrs)

            image.unlockFocus()
            return image
        }
    }
}

final class InteractiveSpikeView: SCNView {
    weak var coordinator: Spike3DViewport.Coordinator?
    private var lastPoint: NSPoint = .zero
    private var draggedSlipID: UUID?

    override func mouseDown(with event: NSEvent) {
        lastPoint = convert(event.locationInWindow, from: nil)
        let hits = hitTest(lastPoint, options: [.firstFoundOnly: false])
        if let slip = hits.first(where: { $0.node.name?.hasPrefix("slip:") == true })?.node,
           let raw = slip.name?.dropFirst(5) {
            draggedSlipID = UUID(uuidString: String(raw))
        } else {
            draggedSlipID = nil
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let current = convert(event.locationInWindow, from: nil)
        let dx = Double(current.x - lastPoint.x)
        let dy = Double(current.y - lastPoint.y)
        lastPoint = current

        guard let scene else { return }
        if let id = draggedSlipID,
           let pivot = scene.rootNode.childNode(withName: "spikePivot", recursively: false),
           let node = pivot.childNode(withName: "slip:\(id.uuidString)", recursively: false) {
            let nextX = min(max(Double(node.position.x) + dx * 0.012, -0.95), 0.95)
            let nextY = min(max(Double(node.position.y) + dy * 0.012, 0.72), 3.05)
            let nextZ = Double(node.position.z)
            node.position = SCNVector3(nextX, nextY, nextZ)
            coordinator?.parent.onMove(id, nextX, nextY, nextZ)
        } else if let pivot = scene.rootNode.childNode(withName: "spikePivot", recursively: false) {
            pivot.eulerAngles.y += CGFloat(dx * 0.012)
            let nextPitch = Double(pivot.eulerAngles.x) - dy * 0.008
            pivot.eulerAngles.x = CGFloat(min(max(nextPitch, -0.18), 0.24))
        }
    }

    override func scrollWheel(with event: NSEvent) {
        guard let camera = pointOfView?.camera ?? scene?.rootNode.childNodes.compactMap(\.camera).first else { return }
        let next = Double(camera.fieldOfView) - Double(event.scrollingDeltaY) * 0.25
        camera.fieldOfView = CGFloat(min(max(next, 24), 50))
    }

    override func magnify(with event: NSEvent) {
        guard let id = draggedSlipID,
              let item = coordinator?.parent.items.first(where: { $0.id == id }) else { return }
        let next = min(max(item.spike.scale * (1.0 + Double(event.magnification)), 0.6), 1.5)
        coordinator?.parent.onScale(id, next)
    }
}
