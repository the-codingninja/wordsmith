// Sources/Wordsmith/Utilities/TextDiff.swift
import Foundation

// MARK: - Diff Utility

struct DiffSegment: Identifiable {
    let id = UUID()
    let text: String
    let type: DiffType

    enum DiffType {
        case unchanged
        case removed
        case added
    }
}

enum TextDiff {
    static func compute(original: String, corrected: String) -> [DiffSegment] {
        let origWords = original.split(separator: " ", omittingEmptySubsequences: false).map(String.init)
        let corrWords = corrected.split(separator: " ", omittingEmptySubsequences: false).map(String.init)

        // Simple LCS-based diff
        let lcs = longestCommonSubsequence(origWords, corrWords)
        var segments: [DiffSegment] = []
        var oi = 0, ci = 0, li = 0

        while oi < origWords.count || ci < corrWords.count {
            if li < lcs.count && oi < origWords.count && ci < corrWords.count && origWords[oi] == lcs[li] && corrWords[ci] == lcs[li] {
                segments.append(DiffSegment(text: origWords[oi], type: .unchanged))
                oi += 1; ci += 1; li += 1
            } else {
                if oi < origWords.count && (li >= lcs.count || origWords[oi] != lcs[li]) {
                    segments.append(DiffSegment(text: origWords[oi], type: .removed))
                    oi += 1
                }
                if ci < corrWords.count && (li >= lcs.count || corrWords[ci] != lcs[li]) {
                    segments.append(DiffSegment(text: corrWords[ci], type: .added))
                    ci += 1
                }
            }
        }
        return segments
    }

    private static func longestCommonSubsequence(_ a: [String], _ b: [String]) -> [String] {
        let m = a.count, n = b.count
        var dp = Array(repeating: Array(repeating: 0, count: n + 1), count: m + 1)
        for i in 1...max(m, 1) {
            for j in 1...max(n, 1) {
                guard i <= m && j <= n else { continue }
                if a[i - 1] == b[j - 1] {
                    dp[i][j] = dp[i - 1][j - 1] + 1
                } else {
                    dp[i][j] = max(dp[i - 1][j], dp[i][j - 1])
                }
            }
        }
        var result: [String] = []
        var i = m, j = n
        while i > 0 && j > 0 {
            if a[i - 1] == b[j - 1] {
                result.append(a[i - 1])
                i -= 1; j -= 1
            } else if dp[i - 1][j] > dp[i][j - 1] {
                i -= 1
            } else {
                j -= 1
            }
        }
        return result.reversed()
    }
}
