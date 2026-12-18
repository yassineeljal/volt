/// RFC 4180 records: quoted fields may hold separators, line breaks and doubled quotes.
enum CSV {
    /// Nil if a quoted field is never closed. Blank lines are dropped.
    static func records(_ text: String) -> [[String]]? {
        var reader = Reader()
        // Scalars, not characters: "\r\n" is a single `Character`.
        for scalar in text.unicodeScalars {
            if reader.isQuoted {
                reader.readQuoted(scalar)
            } else {
                reader.read(scalar)
            }
        }
        return reader.finish()
    }

    private struct Reader {
        private var records: [[String]] = []
        private var record: [String] = []
        private var field = String.UnicodeScalarView()
        private var quoteJustClosed = false
        private(set) var isQuoted = false

        mutating func readQuoted(_ scalar: Unicode.Scalar) {
            if scalar == "\"" {
                isQuoted = false
                quoteJustClosed = true
            } else {
                field.append(scalar)
            }
        }

        mutating func read(_ scalar: Unicode.Scalar) {
            switch scalar {
            case "\"" where quoteJustClosed:
                // A doubled quote inside a quoted field.
                field.append(scalar)
                isQuoted = true
            case "\"" where field.isEmpty: isQuoted = true
            case ",": endField()
            case "\n": endRecord()
            case "\r": break
            default: field.append(scalar)
            }
            quoteJustClosed = false
        }

        mutating func finish() -> [[String]]? {
            guard !isQuoted else { return nil }
            if !field.isEmpty || !record.isEmpty { endRecord() }
            return records
        }

        private mutating func endField() {
            record.append(String(field))
            field = String.UnicodeScalarView()
        }

        private mutating func endRecord() {
            endField()
            if record != [""] { records.append(record) }
            record = []
        }
    }
}
