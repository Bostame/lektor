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
    public static func compute(original: String, rewritten: String) -> [WordDiffOp] {
        if original == rewritten {
            return original.isEmpty ? [] : [WordDiffOp(op: "equal", text: original)]
        }

        let a = tokenize(original)
        let b = tokenize(rewritten)
        let diff = b.difference(from: a)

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

        var ops: [WordDiffOp] = []
        var i = 0
        var j = 0
        while i < a.count || j < b.count {
            if i < a.count && removed.contains(i) {
                appendMerged(&ops, op: "delete", text: a[i])
                i += 1
            } else if j < b.count && inserted[j] != nil {
                appendMerged(&ops, op: "insert", text: b[j])
                j += 1
            } else if i < a.count && j < b.count {
                appendMerged(&ops, op: "equal", text: a[i])
                i += 1
                j += 1
            } else if i < a.count {
                appendMerged(&ops, op: "delete", text: a[i])
                i += 1
            } else if j < b.count {
                appendMerged(&ops, op: "insert", text: b[j])
                j += 1
            }
        }
        return ops
    }

    private static func tokenize(_ text: String) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: #"\s+|\w+|[^\w\s]"#) else {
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
