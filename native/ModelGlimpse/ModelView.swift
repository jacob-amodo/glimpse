// ModelView: a mesh in SceneKit on a clear background, CAD-style: Z up, lit
// from the camera, turned by dragging and zoomed by scrolling or pinching,
// with the part's name above and its stats below.

import AppKit
import SceneKit

/// SceneKit's view, taking left-drags (to rotate) from the window; a
/// right-drag still moves the window.
final class ModelSceneView: SCNView, GlimpseMouseTarget {
    nonisolated func takesMouse(at point: NSPoint) -> Bool { true }
}

final class ModelView: NSView {
    private let scene = SCNScene()
    private let sceneView = ModelSceneView(frame: .zero, options: nil)
    private let turntable = SCNNode()  // spins about the vertical
    private let part = SCNNode()       // the mesh, Z up, centred
    private let camera = SCNNode()
    private var radius: Float = 1
    private let name = NSTextField(labelWithString: "")
    private let stats = NSTextField(labelWithString: "")
    private let padding: CGFloat = 18

    init(title: String) {
        super.init(frame: .zero)
        sceneView.scene = scene
        sceneView.backgroundColor = .clear
        sceneView.allowsCameraControl = true
        sceneView.defaultCameraController.interactionMode = .orbitTurntable
        sceneView.defaultCameraController.inertiaEnabled = true
        sceneView.antialiasingMode = .multisampling4X
        sceneView.autoenablesDefaultLighting = false
        addSubview(sceneView)

        scene.rootNode.addChildNode(turntable)
        turntable.addChildNode(part)
        part.eulerAngles.x = -.pi / 2  // CAD Z up to SceneKit Y up
        addLights()

        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 30
        scene.rootNode.addChildNode(camera)
        sceneView.pointOfView = camera

        for label in [name, stats] {
            label.textColor = NSColor(white: 1, alpha: label === name ? 0.95 : 0.6)
            label.backgroundColor = .clear
            label.isBezeled = false
            addSubview(label)
        }
        name.font = GlimpseFonts.title(size: 18)
        name.stringValue = GlimpseFonts.titleText(title)
        name.lineBreakMode = .byTruncatingTail
        stats.font = .monospacedDigitSystemFont(ofSize: 11, weight: .regular)
        stats.maximumNumberOfLines = 2
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("not used") }

    override func layout() {
        super.layout()
        sceneView.frame = bounds
        let width = bounds.width - 2 * padding
        name.frame = NSRect(x: padding, y: bounds.height - padding - 24, width: width, height: 24)
        let statsHeight = stats.intrinsicContentSize.height
        stats.frame = NSRect(x: padding, y: padding - 2, width: width, height: statsHeight)
    }

    // MARK: - Content

    /// Shows `mesh`; `solid` replaces its measured volume, area and adds the
    /// number of solids (exact values from a STEP file).
    func show(_ mesh: Mesh, solid: (solids: Int, volume: Double, area: Double)? = nil) {
        part.geometry = Self.geometry(mesh)
        let centre = mesh.centre
        part.position = SCNVector3(-CGFloat(centre.x), -CGFloat(centre.z), CGFloat(centre.y))
        radius = max(simd_length(mesh.size) / 2, 1e-3)
        camera.camera?.zNear = Double(radius) * 0.01
        camera.camera?.zFar = Double(radius) * 100
        look("iso", animated: false)

        let size = mesh.size
        let volume = solid?.volume ?? mesh.volume, area = solid?.area ?? mesh.area
        var second = [Self.format(volume / 1000, "cm³"), Self.format(area / 100, "cm²")]
        if let solids = solid?.solids { second.append(solids == 1 ? "1 solid" : "\(solids) solids") }
        second.append("\(mesh.triangles.formatted()) triangles")
        stats.stringValue = "\(Self.number(size.x)) × \(Self.number(size.y)) × \(Self.number(size.z)) mm\n"
            + second.joined(separator: " · ")
        needsLayout = true
    }

    /// Looks at the part from `view` (see Glimpse.Kinds.Model), fitting it.
    func look(_ view: String, animated: Bool = true) {
        // Directions in SceneKit space: CAD (x, y, z) is (x, z, -y).
        let (direction, up): (SIMD3<Float>, SIMD3<Float>) = switch view {
        case "front": ([0, 0, 1], [0, 1, 0])
        case "back": ([0, 0, -1], [0, 1, 0])
        case "right": ([1, 0, 0], [0, 1, 0])
        case "left": ([-1, 0, 0], [0, 1, 0])
        case "top": ([0, 1, 0], [0, 0, -1])
        case "bottom": ([0, -1, 0], [0, 0, 1])
        default: (simd_normalize([1, 0.8, 1]), [0, 1, 0])
        }
        let fov = Float((camera.camera?.fieldOfView ?? 30) * .pi / 180)
        let distance = radius / sin(fov / 2) * 1.15
        sceneView.pointOfView = camera
        SCNTransaction.begin()
        SCNTransaction.animationDuration = animated ? 0.6 : 0
        camera.simdPosition = direction * distance
        camera.simdLook(at: .zero, up: up, localFront: SCNNode.simdLocalFront)
        SCNTransaction.commit()
        sceneView.defaultCameraController.target = SCNVector3Zero
    }

    func spin(_ on: Bool) {
        turntable.removeAction(forKey: "spin")
        if on {
            turntable.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 24)), forKey: "spin")
        }
    }

    // MARK: - Building

    private func addLights() {
        let ambient = SCNLight()
        ambient.type = .ambient
        ambient.intensity = 180
        ambient.color = NSColor(white: 0.9, alpha: 1)
        let ambientNode = SCNNode()
        ambientNode.light = ambient
        scene.rootNode.addChildNode(ambientNode)

        // A key light that follows the camera, so every side is lit when
        // turned to, and a fill from below.
        let key = SCNLight()
        key.type = .directional
        key.intensity = 1150
        let keyNode = SCNNode()
        keyNode.light = key
        keyNode.eulerAngles = SCNVector3(-0.35, 0.35, 0)
        camera.addChildNode(keyNode)

        let fill = SCNLight()
        fill.type = .directional
        fill.intensity = 320
        let fillNode = SCNNode()
        fillNode.light = fill
        fillNode.eulerAngles = SCNVector3(CGFloat.pi / 2.5, 0, 0)
        scene.rootNode.addChildNode(fillNode)
    }

    private static func geometry(_ mesh: Mesh) -> SCNGeometry {
        let count = mesh.positions.count
        let positions = mesh.positions.withUnsafeBufferPointer { buffer in
            Data(buffer: UnsafeBufferPointer(start: UnsafeRawPointer(buffer.baseAddress!)
                .assumingMemoryBound(to: Float.self), count: count * 4))
        }
        let normals = mesh.normals.withUnsafeBufferPointer { buffer in
            Data(buffer: UnsafeBufferPointer(start: UnsafeRawPointer(buffer.baseAddress!)
                .assumingMemoryBound(to: Float.self), count: count * 4))
        }
        let stride = MemoryLayout<SIMD3<Float>>.stride
        let source = { (data: Data, semantic: SCNGeometrySource.Semantic) in
            SCNGeometrySource(data: data, semantic: semantic, vectorCount: count, usesFloatComponents: true,
                              componentsPerVector: 3, bytesPerComponent: 4, dataOffset: 0, dataStride: stride)
        }
        let indices = (0..<UInt32(count)).map { $0 }
        let element = SCNGeometryElement(indices: indices, primitiveType: .triangles)
        let geometry = SCNGeometry(sources: [source(positions, .vertex), source(normals, .normal)],
                                   elements: [element])
        let material = SCNMaterial()
        material.lightingModel = .blinn
        material.diffuse.contents = NSColor(red: 0.80, green: 0.82, blue: 0.86, alpha: 1)
        material.specular.contents = NSColor(white: 0.35, alpha: 1)
        material.shininess = 0.35
        material.isDoubleSided = true
        geometry.materials = [material]
        return geometry
    }

    private static func number(_ value: Float) -> String {
        value >= 100 ? String(format: "%.0f", value) : value >= 10 ? String(format: "%.1f", value)
            : String(format: "%.2f", value)
    }

    private static func format(_ value: Double, _ unit: String) -> String { "\(number(Float(value))) \(unit)" }
}
