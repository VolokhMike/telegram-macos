import XCTest
#if canImport(simd)
import simd
#else
import LoomSIMD
#endif
@testable import ModelPreviewCore

func littleEndianBytes(_ value: UInt32) -> [UInt8] {
    return (0 ..< 4).map { UInt8(truncatingIfNeeded: value >> ($0 * 8)) }
}

final class ModelPreviewSkeletonTests: XCTestCase {
    private func sampleSkinnedPayload() -> ModelPreviewPayload {
        let j0 = ModelPreviewPayload.Joint(
            name: "base",
            parentIndex: -1,
            bindTranslation: SIMD3(0, 0, 0),
            bindRotation: SIMD4(0, 0, 0, 1),
            bindScale: SIMD3(1, 1, 1),
            inverseBindMatrix: matrix_identity_float4x4
        )
        var inv1 = matrix_identity_float4x4
        inv1.columns.3 = SIMD4(0, -1, 0, 1)
        let j1 = ModelPreviewPayload.Joint(
            name: "tip",
            parentIndex: 0,
            bindTranslation: SIMD3(0, 1, 0),
            bindRotation: SIMD4(0, 0, 0, 1),
            bindScale: SIMD3(1, 1, 1),
            inverseBindMatrix: inv1
        )
        let mesh = ModelPreviewPayload.Mesh(
            positions: [0, 0, 0, 1, 0, 0, 0, 2, 0],
            normals: [0, 0, 1, 0, 0, 1, 0, 0, 1],
            texcoords: [0, 0, 1, 0, 0, 1],
            indices: [0, 1, 2],
            material: 0,
            jointIndices: [0, 0, 0, 0, 0, 1, 0, 0, 1, 0, 0, 0],
            jointWeights: [1, 0, 0, 0, 0.5, 0.5, 0, 0, 1, 0, 0, 0]
        )
        let material = ModelPreviewPayload.Material(
            color: SIMD4(0.8, 0.4, 0.2, 1),
            metalness: 0.1,
            roughness: 0.5,
            texture: -1,
            lighting: .physicallyBased,
            isDoubleSided: false
        )
        let q90 = simd_quatf(angle: .pi / 2, axis: SIMD3(0, 0, 1)).vector
        let track = ModelPreviewPayload.AnimationTrack(
            jointIndex: 1,
            times: [0, 0.5, 1.0],
            translations: [0, 1, 0, 0, 1.1, 0, 0, 1, 0],
            rotations: [0, 0, 0, 1, q90.x, q90.y, q90.z, q90.w, 0, 0, 0, 1],
            scales: [1, 1, 1, 1, 1, 1, 1, 1, 1]
        )
        let clip = ModelPreviewPayload.AnimationClip(
            name: "bend",
            duration: 1.0,
            tracks: [track],
            events: [
                ModelPreviewPayload.AnimationEvent(time: 0.5, name: "peak"),
                ModelPreviewPayload.AnimationEvent(time: 1.0, name: "end"),
            ]
        )
        return ModelPreviewPayload(
            meshes: [mesh],
            materials: [material],
            textures: [],
            skeleton: ModelPreviewPayload.Skeleton(joints: [j0, j1]),
            animations: [clip]
        )
    }

    func testV2RoundTripAndTruncationAndTrailingBytes() throws {
        let payload = sampleSkinnedPayload()
        XCTAssertTrue(payload.requiresVersion2)
        let data = payload.encoded()
        let decoded = try ModelPreviewPayload.decode(data, limits: .standard)
        XCTAssertEqual(decoded, payload)

        for cut in [0, 4, 8, 20, 31, 32, data.count / 2, data.count - 1] {
            XCTAssertThrowsError(try ModelPreviewPayload.decode(data.prefix(cut), limits: .standard), "cut \(cut)")
        }
        var extra = data
        extra.append(0x42)
        XCTAssertThrowsError(try ModelPreviewPayload.decode(extra, limits: .standard))
    }

    func testV2RejectsCyclesBadIndicesUnnormalizedWeightsAndBadKeyframes() {
        var cyclic = sampleSkinnedPayload()
        cyclic.skeleton?.joints[0].parentIndex = 1
        XCTAssertThrowsError(try cyclic.validate(limits: .standard))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(cyclic.encoded(), limits: .standard))

        var selfLoop = sampleSkinnedPayload()
        selfLoop.skeleton?.joints[1].parentIndex = 1
        XCTAssertThrowsError(try selfLoop.validate(limits: .standard))

        var badJointIdx = sampleSkinnedPayload()
        badJointIdx.meshes[0].jointIndices[0] = 9
        XCTAssertThrowsError(try badJointIdx.validate(limits: .standard))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(badJointIdx.encoded(), limits: .standard))

        var badWeights = sampleSkinnedPayload()
        badWeights.meshes[0].jointWeights[0] = 0.5
        XCTAssertThrowsError(try badWeights.validate(limits: .standard))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(badWeights.encoded(), limits: .standard))

        var negWeight = sampleSkinnedPayload()
        negWeight.meshes[0].jointWeights[0] = -0.2
        negWeight.meshes[0].jointWeights[1] = 1.2
        XCTAssertThrowsError(try negWeight.validate(limits: .standard))

        var badQuat = sampleSkinnedPayload()
        badQuat.skeleton?.joints[0].bindRotation = SIMD4(0, 0, 0, 0)
        XCTAssertThrowsError(try badQuat.validate(limits: .standard))

        var nonMonotonic = sampleSkinnedPayload()
        nonMonotonic.animations[0].tracks[0].times = [0.0, 0.8, 0.4]
        XCTAssertThrowsError(try nonMonotonic.validate(limits: .standard))

        var pastDuration = sampleSkinnedPayload()
        pastDuration.animations[0].tracks[0].times = [0.0, 0.5, 2.0]
        XCTAssertThrowsError(try pastDuration.validate(limits: .standard))

        var dupTrack = sampleSkinnedPayload()
        dupTrack.animations[0].tracks.append(dupTrack.animations[0].tracks[0])
        XCTAssertThrowsError(try dupTrack.validate(limits: .standard))

        var nulName = sampleSkinnedPayload()
        nulName.skeleton?.joints[0].name = "bad\0name"
        XCTAssertThrowsError(try nulName.validate(limits: .standard))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(nulName.encoded(), limits: .standard))

        var eventPastEnd = sampleSkinnedPayload()
        eventPastEnd.animations[0].events.append(ModelPreviewPayload.AnimationEvent(time: 5.0, name: "late"))
        XCTAssertThrowsError(try eventPastEnd.validate(limits: .standard))

        var limits = ModelPreviewLimits.standard
        limits.maxJoints = 1
        XCTAssertThrowsError(try sampleSkinnedPayload().validate(limits: limits)) { error in
            XCTAssertEqual(error as? ModelPreviewPayloadError, .limitExceeded)
        }
        var clipLimits = ModelPreviewLimits.standard
        clipLimits.maxAnimationClips = 0
        XCTAssertThrowsError(try sampleSkinnedPayload().validate(limits: clipLimits)) { error in
            XCTAssertEqual(error as? ModelPreviewPayloadError, .limitExceeded)
        }
        var byteLimits = ModelPreviewLimits.standard
        byteLimits.maxPayloadBytes = 64
        XCTAssertThrowsError(try ModelPreviewPayload.decode(sampleSkinnedPayload().encoded(), limits: byteLimits)) { error in
            XCTAssertEqual(error as? ModelPreviewPayloadError, .limitExceeded)
        }
    }

    func testV2HeaderReservedAndUnknownVersionRejected() {
        var data = sampleSkinnedPayload().encoded()
        data.replaceSubrange(4 ..< 8, with: littleEndianBytes(4))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(data, limits: .standard))

        var reserved = sampleSkinnedPayload().encoded()
        reserved.replaceSubrange(28 ..< 32, with: littleEndianBytes(1))
        XCTAssertThrowsError(try ModelPreviewPayload.decode(reserved, limits: .standard))
    }
}
