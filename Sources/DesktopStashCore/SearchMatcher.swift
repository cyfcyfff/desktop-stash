import Foundation

/// 支持大小写不敏感子串、中文全拼与拼音首字母的轻量检索匹配器
public final class SearchMatcher {
    private struct PinyinEntry {
        let fullNoSpace: String
        let initials: String
    }

    private var cache: [String: PinyinEntry] = [:]
    private let lock = NSLock()

    public init() {}

    public func matches(name: String, query: String) -> Bool {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return true
        }

        let lowerName = name.lowercased()
        let lowerQuery = trimmed.lowercased()
        if lowerName.contains(lowerQuery) {
            return true
        }

        // 将查询词也做空格压缩，便于 "lu wen" 或 "lw" 同时匹配
        let compactQuery = lowerQuery.replacingOccurrences(of: " ", with: "")
        guard !compactQuery.isEmpty else {
            return true
        }

        let entry = pinyinEntry(for: name)
        if entry.fullNoSpace.contains(compactQuery) || entry.initials.contains(compactQuery) {
            return true
        }
        return false
    }

    private func pinyinEntry(for text: String) -> PinyinEntry {
        lock.lock()
        if let cached = cache[text] {
            lock.unlock()
            return cached
        }
        lock.unlock()

        let entry = Self.buildPinyinEntry(for: text)

        lock.lock()
        if cache.count > 2000 {
            cache.removeAll(keepingCapacity: true)
        }
        cache[text] = entry
        lock.unlock()

        return entry
    }

    private static func buildPinyinEntry(for text: String) -> PinyinEntry {
        // 先逐字符检查，将每个汉字或英文词拆出首字母并生成无音调全拼
        let mutable = NSMutableString(string: text) as CFMutableString
        CFStringTransform(mutable, nil, kCFStringTransformToLatin, false)
        CFStringTransform(mutable, nil, kCFStringTransformStripCombiningMarks, false)

        let latin = (mutable as String).lowercased()
        let tokens = latin.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }

        let fullNoSpace = tokens.joined()
        var initials = ""
        for token in tokens {
            if let first = token.first {
                initials.append(first)
            }
        }

        return PinyinEntry(fullNoSpace: fullNoSpace, initials: initials)
    }
}
