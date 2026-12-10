// SPDX-License-Identifier: GPL-2.0-or-later
// Vertex transformation and projection follow Raven's HeXen II r_alias.c (R_AliasTransformFinalVert,
// R_AliasTransformAndProjectFinalVerts, R_AliasProjectFinalVert, R_AliasPrepareUnclippedPoints,
// R_AliasPreparePoints). HeXen II fills each triangle's skin positions from its own texture-coordinate indices
// just before drawing it, and draws one triangle per call.
import HexenAssets
import HexenClient
import HexenFoundation

extension SoftwareRenderer {
    /// The unclipped path: the transform already scales x and y to the screen and z to 31 bits of inverse depth.
    func drawUnclippedAlias(_ model: AliasModel, pose: AliasModel.Pose) {
        let setup = aliasState.setup
        for index in 0..<model.vertexCount {
            let packed = pose.vertices[index]
            let point = SIMD3<Float>(packed.position)
            let camera = Self.apply(setup.transform, to: point)
            let inverse = Float(1.0 / Double(camera.z))
            var vertex = FinalVertex()
            vertex.depth = Int32(saturating: inverse)
            vertex.x = Int32(saturating: camera.x * inverse + projection.xCenter)
            vertex.y = Int32(saturating: camera.y * inverse + projection.yCenter)
            vertex.light = vertexLight(packed.normalIndex, setup: setup)
            aliasState.finalVertices[index] = vertex
        }
        for triangle in model.triangles {
            var corners: [3 of FinalVertex] = .init(repeating: FinalVertex())
            for corner in 0..<3 {
                corners[corner] = aliasState.finalVertices[triangle.vertexIndices[corner]]
                let coordinate = model.textureCoordinates[triangle.textureCoordinateIndices[corner]]
                Self.setSkinPosition(of: &corners[corner], to: coordinate)
                corners[corner].flags = coordinate.isOnSeam ? .onSeam : []
            }
            if setup.subdivides {
                aliasState.rasterizer.drawCorners(corners, setup: setup, into: &framebuffer)
            }
            drawAliasTriangle(corners[0], corners[1], corners[2], facesFront: triangle.facesFront)
        }
    }

    /// The clipped path: project what lies past the near plane, then draw, skip or clip each triangle. The seam
    /// marker is added to a vertex's flags per triangle and never cleared, so it stays for later triangles.
    func drawClippedAlias(_ model: AliasModel, pose: AliasModel.Pose) {
        let setup = aliasState.setup
        for index in 0..<model.vertexCount {
            let packed = pose.vertices[index]
            let camera = Self.apply(setup.transform, to: SIMD3<Float>(packed.position))
            aliasState.viewVertices[index] = camera
            var vertex = aliasState.finalVertices[index]
            vertex.flags = []
            vertex.light = vertexLight(packed.normalIndex, setup: setup)
            if camera.z < Self.aliasNearPlane {
                vertex.flags.insert(.near)
            } else {
                project(&vertex, camera: camera, setup: setup)
                vertex.flags.formUnion(screenClipFlags(vertex))
            }
            aliasState.finalVertices[index] = vertex
        }
        for triangle in model.triangles {
            let indices = triangle.vertexIndices
            let firstFlags = aliasState.finalVertices[indices.x].flags
            let shared = firstFlags.intersection(aliasState.finalVertices[indices.y].flags)
                .intersection(aliasState.finalVertices[indices.z].flags)
            if !shared.intersection(.anySide).isEmpty { continue }
            for corner in 0..<3 {
                let coordinate = model.textureCoordinates[triangle.textureCoordinateIndices[corner]]
                Self.setSkinPosition(of: &aliasState.finalVertices[indices[corner]], to: coordinate)
                if coordinate.isOnSeam { aliasState.finalVertices[indices[corner]].flags.insert(.onSeam) }
            }
            let first = aliasState.finalVertices[indices.x]
            let second = aliasState.finalVertices[indices.y]
            let third = aliasState.finalVertices[indices.z]
            let combined = first.flags.union(second.flags).union(third.flags)
            if combined.intersection(.anySide).isEmpty {
                drawAliasTriangle(first, second, third, facesFront: triangle.facesFront)
            } else {
                clipAliasTriangle(triangle)
            }
        }
    }

    /// D_PolysetDraw for one triangle: subdivision or the span rasterizer, as the setup chose.
    func drawAliasTriangle(_ first: FinalVertex, _ second: FinalVertex, _ third: FinalVertex, facesFront: Bool) {
        if aliasState.setup.subdivides {
            aliasState.rasterizer.drawSubdivided(
                first, second, third, facesFront: facesFront, setup: aliasState.setup, into: &framebuffer)
        } else {
            aliasState.rasterizer.drawSpans(
                first, second, third, facesFront: facesFront, setup: aliasState.setup, into: &framebuffer)
        }
    }

    /// R_AliasProjectFinalVert: perspective divide for the clipped path.
    func project(_ vertex: inout FinalVertex, camera: SIMD3<Float>, setup: AliasDrawSetup) {
        let inverse = Float(1.0 / Double(camera.z))
        vertex.depth = Int32(saturating: inverse * setup.inverseDepthScale)
        vertex.x = Int32(saturating: camera.x * projection.xScale * inverse + projection.xCenter)
        vertex.y = Int32(saturating: camera.y * projection.yScale * inverse + projection.yCenter)
    }

    /// The sides of the alias view rectangle a projected vertex lies beyond.
    func screenClipFlags(_ vertex: FinalVertex) -> AliasClipFlags {
        let rect = projection.rect
        var flags: AliasClipFlags = []
        if vertex.x < Int32(rect.x) { flags.insert(.left) }
        if vertex.y < Int32(rect.y) { flags.insert(.top) }
        if vertex.x > Int32(rect.right) { flags.insert(.right) }
        if vertex.y > Int32(rect.bottom) { flags.insert(.bottom) }
        return flags
    }

    // Skin coordinates in 16.16: Mod_LoadAliasModel shifts them at load.
    private static func setSkinPosition(of vertex: inout FinalVertex, to coordinate: AliasModel.TextureCoordinate) {
        vertex.s = Int32(truncatingIfNeeded: coordinate.s) << 16
        vertex.t = Int32(truncatingIfNeeded: coordinate.t) << 16
    }

    // Lambert shading against the fixed light direction; only the dark side is shaded.
    @inline(__always)
    private func vertexLight(_ normalIndex: UInt8, setup: AliasDrawSetup) -> Int32 {
        AliasVertexShading.light(
            normal: VertexNormals.table[Int(normalIndex)], ambient: setup.ambient, shade: setup.shade,
            lightVector: setup.lightVector)
    }
}
