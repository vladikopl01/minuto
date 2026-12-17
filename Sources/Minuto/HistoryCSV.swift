import CoreTransferable
import Foundation
import UniformTypeIdentifiers

struct HistoryCSV: Transferable {
    static let filename = "Minuto History.csv"
    let records: [SessionRecord]
    let timeZone: TimeZone

    static var transferRepresentation: some TransferRepresentation {
        DataRepresentation(exportedContentType: .commaSeparatedText) { $0.data }
    }

    func itemProvider() -> NSItemProvider {
        let provider = NSItemProvider()
        provider.suggestedName = Self.filename
        provider.registerDataRepresentation(for: .commaSeparatedText, visibility: .all) { completion in
            completion(data, nil)
            return nil
        }
        return provider
    }

    private var data: Data {
        let timestamp = Date.ISO8601FormatStyle(
            timeZoneSeparator: .colon, includingFractionalSeconds: true, timeZone: timeZone)
        var csv = "ended_at,mode,status,scheduled_seconds,elapsed_seconds\r\n"
        for record in records {
            csv += Self.row([
                timestamp.format(record.endedAt), record.kind.title, record.completed ? "Completed" : "Stopped early",
                String(record.scheduledSeconds), String(record.elapsedSeconds),
            ])
        }
        return Data(csv.utf8)
    }

    private static let delimiters = CharacterSet(charactersIn: ",\"\r\n")

    static func row(_ fields: [String]) -> String {
        fields.map { field in
            guard field.rangeOfCharacter(from: delimiters) != nil else { return field }
            return "\"" + field.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",") + "\r\n"
    }
}
