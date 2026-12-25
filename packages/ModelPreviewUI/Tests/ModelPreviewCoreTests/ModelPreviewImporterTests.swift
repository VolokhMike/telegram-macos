import XCTest
import ImageIO
import simd
@testable import ModelPreviewCore
@testable import ModelPreviewImport

final class ModelPreviewImporterTests: XCTestCase {
    private var directory: URL!

    override func setUpWithError() throws {
        directory = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("ModelPreviewImporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true, attributes: nil)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: directory)
    }

    private var fixturesDirectory: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .appendingPathComponent("Fixtures", isDirectory: true)
    }

    private func makeMatrix(t: SIMD3<Float>, r: SIMD4<Float>, s: SIMD3<Float>) -> simd_float4x4 {
        let q = simd_quatf(vector: r)
        let rot = simd_float4x4(q)
        let scale = simd_float4x4(diagonal: SIMD4<Float>(s.x, s.y, s.z, 1))
        var m = rot * scale
        m.columns.3 = SIMD4<Float>(t.x, t.y, t.z, 1)
        return m
    }

    func testFaceVaryingUsdTexcoordsSurviveImport() throws {
        let usda = """
        #usda 1.0
        (
            upAxis = "Y"
        )
        def Mesh "Quad" {
            uniform token subdivisionScheme = "none"
            point3f[] points = [(0, 0, 0), (1, 0, 0), (1, 1, 0), (0, 1, 0)]
            int[] faceVertexCounts = [3, 3]
            int[] faceVertexIndices = [0, 1, 2, 0, 2, 3]
            texCoord2f[] primvars:st = [(0, 0), (1, 0), (1, 1), (0.5, 0), (1, 1), (0, 1)] (interpolation = "faceVarying")
        }
        """
        let url = directory.appendingPathComponent("face-varying.usda")
        try usda.write(to: url, atomically: true, encoding: .utf8)
        let payload = try ModelPreviewImporter.importPayload(url: url, limits: .standard)
        XCTAssertEqual(payload.meshes.reduce(0) { $0 + $1.triangleCount }, 2)
        for mesh in payload.meshes {
            XCTAssertEqual(mesh.texcoords.count, mesh.vertexCount * 2)
        }
        let texcoords = Set(payload.meshes.flatMap { mesh in stride(from: 0, to: mesh.texcoords.count, by: 2).map { "\(mesh.texcoords[$0]),\(mesh.texcoords[$0 + 1])" } })
        XCTAssertTrue(texcoords.contains("0.5,0.0") || texcoords.contains("0.5,1.0"), "\(texcoords)")
    }

    func testTexturedUsdTravelsAsRawPixels() throws {
        let size = 16
        let context = CGContext(data: nil, width: size, height: size, bitsPerComponent: 8, bytesPerRow: size * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: size, height: size))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: size / 2, width: size, height: size / 2))
        let destination = CGImageDestinationCreateWithURL(directory.appendingPathComponent("top-red.png") as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let usda = """
        #usda 1.0
        def Mesh "Quad" {
            point3f[] points = [(0, 0, 0), (1, 0, 0), (1, 2, 0), (0, 2, 0)]
            int[] faceVertexCounts = [4]
            int[] faceVertexIndices = [0, 1, 2, 3]
            texCoord2f[] primvars:st = [(0, 0), (1, 0), (1, 1), (0, 1)] (interpolation = "vertex")
            rel material:binding = </Painted>
        }
        def Material "Painted" {
            token outputs:surface.connect = </Painted/Surface.outputs:surface>
            def Shader "Surface" {
                uniform token info:id = "UsdPreviewSurface"
                color3f inputs:diffuseColor.connect = </Painted/Picture.outputs:rgb>
                token outputs:surface
            }
            def Shader "Picture" {
                uniform token info:id = "UsdUVTexture"
                asset inputs:file = @top-red.png@
                float3 outputs:rgb
            }
        }
        """
        let url = directory.appendingPathComponent("textured.usda")
        try usda.write(to: url, atomically: true, encoding: .utf8)
        let payload = try ModelPreviewPayload.decode(ModelPreviewImporter.importPayload(url: url, limits: .standard).encoded(), limits: .standard)
        XCTAssertEqual(payload.textures.count, 1)
        let texture = payload.textures[0]
        XCTAssertEqual(texture.width, size)
        XCTAssertEqual(texture.height, size)
        let top = Array(texture.pixels.prefix(4))
        let bottom = Array(texture.pixels.suffix(4))
        XCTAssertTrue(top[0] > 200 && top[2] < 60 && top[3] == 255, "\(top)")
        XCTAssertTrue(bottom[2] > 200 && bottom[0] < 60 && bottom[3] == 255, "\(bottom)")
        XCTAssertEqual(payload.materials.first?.lighting, .physicallyBased)
        XCTAssertEqual(payload.materials.first?.texture, 0)
        XCTAssertEqual(try ModelPreviewModel(payload: payload).statistics.dimensions.y, 2, accuracy: 0.001)
    }

    func testTooComplexModelIsRefused() throws {
        var limits = ModelPreviewLimits.standard
        limits.maxTriangles = 1
        let url = directory.appendingPathComponent("quad.obj")
        try "v 0 0 0\nv 1 0 0\nv 1 1 0\nv 0 1 0\nf 1 2 3 4\n".write(to: url, atomically: true, encoding: .utf8)
        XCTAssertThrowsError(try ModelPreviewImporter.importPayload(url: url, limits: limits)) { error in
            guard case ModelPreviewImportError.tooComplex = error else {
                return XCTFail("\(error)")
            }
        }
    }

    func testExtractHeroUsdzFixtureSkeletonClipsAndTexture() throws {
        let url = fixturesDirectory.appendingPathComponent("hero.usdz")
        let payload = try ModelPreviewImporter.importPayload(url: url, limits: .standard)
        try payload.validate(limits: .standard)

        let skeleton = try XCTUnwrap(payload.skeleton)
        XCTAssertEqual(skeleton.joints.count, 13)
        XCTAssertEqual(skeleton.joints[0].name, "root")
        XCTAssertEqual(skeleton.joints[0].parentIndex, -1)
        let jointNames = Set(skeleton.joints.map(\.name))
        for expected in ["root", "hips", "torso", "head", "leftArm", "rightHand", "leftLeg", "rightShin"] {
            XCTAssertTrue(jointNames.contains(expected), "missing joint \(expected)")
        }

        var worldBind = [simd_float4x4](repeating: matrix_identity_float4x4, count: skeleton.joints.count)
        for i in 0 ..< skeleton.joints.count {
            let j = skeleton.joints[i]
            let local = makeMatrix(t: j.bindTranslation, r: j.bindRotation, s: j.bindScale)
            worldBind[i] = j.parentIndex >= 0 ? worldBind[Int(j.parentIndex)] * local : local
            let product = worldBind[i] * j.inverseBindMatrix
            for c in 0 ..< 4 {
                for r in 0 ..< 4 {
                    let expected: Float = c == r ? 1 : 0
                    XCTAssertEqual(product[c][r], expected, accuracy: 1e-3, "joint \(j.name) bind*invBind [\(c),\(r)]")
                }
            }
        }

        XCTAssertFalse(payload.meshes.isEmpty)
        for mesh in payload.meshes {
            XCTAssertTrue(mesh.isSkinned)
            XCTAssertEqual(mesh.jointIndices.count, mesh.vertexCount * 4)
            XCTAssertEqual(mesh.jointWeights.count, mesh.vertexCount * 4)
            for v in 0 ..< mesh.vertexCount {
                let sum = mesh.jointWeights[v * 4] + mesh.jointWeights[v * 4 + 1] + mesh.jointWeights[v * 4 + 2] + mesh.jointWeights[v * 4 + 3]
                XCTAssertEqual(sum, 1.0, accuracy: 1e-3)
            }
        }

        let clipNames = Set(payload.animations.map(\.name))
        XCTAssertEqual(clipNames, Set(["idle", "walk", "run", "jump"]))
        let walk = try XCTUnwrap(payload.animations.first(where: { $0.name == "walk" }))
        XCTAssertEqual(walk.duration, 1.0, accuracy: 0.05)
        XCTAssertGreaterThanOrEqual(walk.tracks.count, 8)
        let run = try XCTUnwrap(payload.animations.first(where: { $0.name == "run" }))
        XCTAssertEqual(run.duration, 0.5, accuracy: 0.05)
        let jump = try XCTUnwrap(payload.animations.first(where: { $0.name == "jump" }))
        XCTAssertEqual(jump.duration, 0.75, accuracy: 0.05)

        XCTAssertEqual(payload.textures.count, 1)
        XCTAssertEqual(payload.textures[0].width, 64)
        XCTAssertEqual(payload.textures[0].height, 64)
        XCTAssertEqual(payload.materials.count, 1)
        XCTAssertEqual(payload.materials[0].texture, 0)
        XCTAssertEqual(payload.materials[0].lighting, .physicallyBased)

        let wire = payload.encoded()
        let decoded = try ModelPreviewPayload.decode(wire, limits: .standard)
        XCTAssertEqual(decoded, payload)
        let decodedPlugin = try ModelPreviewPayload.decode(wire, limits: .plugin)
        XCTAssertEqual(decodedPlugin, payload)
    }

    func testExtractTwoBoneUsdzFixtureExactMath() throws {
        let url = fixturesDirectory.appendingPathComponent("two_bone.usdz")
        let payload = try ModelPreviewImporter.importPayload(url: url, limits: .standard)
        try payload.validate(limits: .standard)

        let skeleton = try XCTUnwrap(payload.skeleton)
        XCTAssertEqual(skeleton.joints.count, 2)
        XCTAssertEqual(skeleton.joints[0].name, "base")
        XCTAssertEqual(skeleton.joints[0].parentIndex, -1)
        XCTAssertEqual(skeleton.joints[1].name, "tip")
        XCTAssertEqual(skeleton.joints[1].parentIndex, 0)
        XCTAssertEqual(skeleton.joints[1].bindTranslation.y, 1.0, accuracy: 1e-3)
        XCTAssertEqual(skeleton.joints[1].inverseBindMatrix.columns.3.y, -1.0, accuracy: 1e-3)

        let clip = try XCTUnwrap(payload.animations.first(where: { $0.name == "bend" }))
        XCTAssertEqual(clip.duration, 1.0, accuracy: 0.05)
        let tipTrack = try XCTUnwrap(clip.tracks.first(where: { $0.jointIndex == 1 }))
        XCTAssertGreaterThanOrEqual(tipTrack.times.count, 2)
        let lastIdx = (tipTrack.times.count - 1) * 4
        let qEnd = SIMD4<Float>(tipTrack.rotations[lastIdx], tipTrack.rotations[lastIdx + 1], tipTrack.rotations[lastIdx + 2], tipTrack.rotations[lastIdx + 3])
        let expected = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)).vector
        XCTAssertEqual(abs(simd_dot(qEnd, expected)), 1.0, accuracy: 1e-3)
    }
}
