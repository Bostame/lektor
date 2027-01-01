import Foundation

public struct WordDiffOp: Equatable, Sendable {
    public let op: String // "equal", "delete", "insert"
    public let text: String

    public init(op: String, text: String) {
        self.op = op
        self.text = text
    }
}

/// Pure, zero-dependency word-level diff engine for Direct Mode (no Gateway required).
public enum WordDiff {
    private static let maxDiffCells = 250_000
    private static let tokenRegex = try? NSRegularExpression(pattern: #"\s+|\w+|[^\w\s]"#)

    public static func compute(original: String, rewritten: String) -> [WordDiffOp] {
        if original == rewritten {
            return original.isEmpty ? [] : [WordDiffOp(op: "equal", text: original)]
        }

        let a = tokenize(original)
        let b = tokenize(rewritten)

        // Trim identical prefix & suffix tokens first to keep diff slices small.
        var prefix = 0
        let minLen = min(a.count, b.count)
        while prefix < minLen && a[prefix] == b[prefix] {
            prefix += 1
        }
        var suffix = 0
        while suffix < (minLen - prefix) && a[a.count - 1 - suffix] == b[b.count - 1 - suffix] {
            suffix += 1
        }

        var ops: [WordDiffOp] = []
        if prefix > 0 {
            appendMerged(&ops, op: "equal", text: a[0..<prefix].joined())
        }

        let midA = Array(a[prefix..<(a.count - suffix)])
        let midB = Array(b[prefix..<(b.count - suffix)])

        if midA.count * midB.count > maxDiffCells {
            if !midA.isEmpty {
                appendMerged(&ops, op: "delete", text: midA.joined())
            }
            if !midB.isEmpty {
                appendMerged(&ops, op: "insert", text: midB.joined())
            }
        } else {
            let diff = midB.difference(from: midA)

            var removed = Set<Int>()
            var inserted: [Int: String] = [:]
            for change in diff {
                switch change {
                case .remove(let offset, _, _):
                    removed.insert(offset)
                case .insert(let offset, let element, _):
                    inserted[offset] = element
                }
            }

            var i = 0
            var j = 0
            while i < midA.count || j < midB.count {
                if i < midA.count && removed.contains(i) {
                    appendMerged(&ops, op: "delete", text: midA[i])
                    i += 1
                } else if j < midB.count && inserted[j] != nil {
                    appendMerged(&ops, op: "insert", text: midB[j])
                    j += 1
                } else if i < midA.count && j < midB.count {
                    appendMerged(&ops, op: "equal", text: midA[i])
                    i += 1
                    j += 1
                } else if i < midA.count {
                    appendMerged(&ops, op: "delete", text: midA[i])
                    i += 1
                } else if j < midB.count {
                    appendMerged(&ops, op: "insert", text: midB[j])
                    j += 1
                }
            }
        }

        if suffix > 0 {
            appendMerged(&ops, op: "equal", text: a[(a.count - suffix)..<a.count].joined())
        }
        return ops
    }

    private static func tokenize(_ text: String) -> [String] {
        guard let regex = tokenRegex else {
            return [text]
        }
        let ns = text as NSString
        return regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
            .map { ns.substring(with: $0.range) }
    }

    private static func appendMerged(_ ops: inout [WordDiffOp], op: String, text: String) {
        guard !text.isEmpty else { return }
        if let last = ops.last, last.op == op {
            ops[ops.count - 1] = WordDiffOp(op: op, text: last.text + text)
        } else {
            ops.append(WordDiffOp(op: op, text: text))
        }
    }
}
