import Foundation

let filter = CommandLine.arguments.dropFirst().first.flatMap { $0.isEmpty ? nil : $0 }
let code = await allesTesten(verbindungsTests + fotoTests + modellTests, filter: filter)
exit(code)
