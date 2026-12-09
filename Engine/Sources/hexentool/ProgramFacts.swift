// SPDX-License-Identifier: GPL-2.0-or-later
import HexenVM

/// The summary `hexentool program` prints.
struct ProgramFacts: CustomStringConvertible {
    let program: HexenProgram

    init(_ program: HexenProgram) {
        self.program = program
    }

    var description: String {
        """
        version \(HexenProgram.version)
        crc \(program.crc)
        statements \(program.statements.count)
        functions \(program.functions.count)
        globals \(program.initialGlobals.count)
        global definitions \(program.globalDefinitions.count)
        field definitions \(program.fieldDefinitions.count)
        words per entity \(program.wordsPerEntity)

        """
    }
}
