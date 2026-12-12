import CoreTransferable
import UniformTypeIdentifiers

/// Written when the user picks a destination in the share sheet, not when they tap export.
struct CharacterExportFile: Transferable, Sendable {
    let title: String
    let write: @Sendable () throws -> URL

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(exportedContentType: .plainText) { file in
            SentTransferredFile(try file.write(), allowAccessingOriginalFile: false)
        }
    }
}
