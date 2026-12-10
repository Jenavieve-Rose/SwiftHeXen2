// SPDX-License-Identifier: GPL-2.0-or-later
// Raven's cl_effect.c, CL_ParseEffect case CE_CHUNK: the debris pieces. Every `rand()` is one
// `randomNumber()`, drawn in the C's order, and the C's `float`/`double` mixing is kept.

extension GameClient {
    /// Up to 16 pieces thrown from `origin` around `sourceVelocity`, then three shared spins. A piece that
    /// finds no room draws no random numbers, as in the C.
    mutating func startChunks(
        material: ChunkMaterial, origin: SIMD3<Float>, sourceVelocity: SIMD3<Float>, count: Int
    ) -> ClientEffect.Chunks {
        // `30 + 100 * (numChunks / 40.0)` uses the count before it is capped at 16.
        let averageScale = Float(30 + 100 * (Double(count) / 40.0))
        var chunks = ClientEffect.Chunks(material: material, pieces: [])
        for _ in 0..<min(count, 16) {
            var piece = ClientEffect.Chunks.Piece()
            if let entity = newEffectEntity() {
                piece.entity = entity
                piece.velocity = startChunkPiece(
                    entity, material: material, origin: origin, sourceVelocity: sourceVelocity,
                    averageScale: averageScale)
            }
            chunks.pieces.append(piece)
        }
        for _ in 0..<3 {
            let x = Float(randomNumber() % 850 - 425)
            let y = Float(randomNumber() % 850 - 425)
            let z = Float(randomNumber() % 850 - 425)
            chunks.angularVelocities.append(SIMD3(x, y, z))
        }
        return chunks
    }

    /// Sets up one piece's entity and returns its velocity.
    private mutating func startChunkPiece(
        _ entity: Int, material: ChunkMaterial, origin: SIMD3<Float>, sourceVelocity: SIMD3<Float>,
        averageScale: Float
    ) -> SIMD3<Float> {
        var pose = clientEffects.entities[entity]
        pose.origin = origin
        // VectorScale takes a `float` factor: `.80 + ((rand()%4)/10.0)` is rounded to one first.
        let factor = Float(0.80 + Double(randomNumber() % 4) / 10.0)
        var velocity = sourceVelocity * factor
        velocity.x += Float(randomNumber() % 140 - 70)
        velocity.y += Float(randomNumber() % 140 - 70)
        velocity.z += Float(randomNumber() % 140 - 70)
        pose.angles.x = Float(randomNumber() % 360)
        pose.angles.y = Float(randomNumber() % 360)
        pose.angles.z = Float(randomNumber() % 360)
        // A `float` sum stored in the `int` scale.
        pose.scale = ClientEffects.truncated(averageScale + Float(randomNumber() % 40))
        // `final = (rand()%100)*.01`: a `double` product stored as `float`.
        let fraction = Float(Double(randomNumber() % 100) * 0.01)
        pose.model = modelIndex(loading: material.modelPath(fraction: fraction))
        pose.skin = material.skin
        pose.drawFlags = material.drawFlags
        if material == .ice {
            pose.frame = randomNumber() % 2
            // `abslight = 0.5` stored in an `int`.
            pose.absoluteLight = 0
        }
        clientEffects.entities[entity] = pose
        return velocity
    }
}
