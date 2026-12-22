import Foundation

/// Converts Markdown (including LaTeX formulas and fenced code blocks) into a clean
/// single- or multi-line plain-text excerpt suitable for sticky-note tiles and WidgetKit.
public enum MarkdownExcerpt {
    public static func plainText(from markdown: String, maxLength: Int = 180) -> String {
        var text = markdown
            .replacingOccurrences(of: "\r\n", with: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        guard !text.isEmpty else { return "" }

        // Replace fenced code blocks with a concise tag.
        text = replacingRegex(
            in: text,
            pattern: #"```[^\n]*\n([\s\S]*?)```"#,
            template: "[代码片段]"
        )

        // Replace Markdown images ![alt](url) with [图片].
        text = replacingRegex(
            in: text,
            pattern: #"!\[[^\]]*\]\([^\)]*\)"#,
            template: "[图片]"
        )

        // Unwrap Markdown links [label](url) -> label.
        text = replacingRegex(
            in: text,
            pattern: #"\[([^\]]+)\]\([^\)]*\)"#,
            template: "$1"
        )

        // Simplify display LaTeX $$...$$ and inline $...$ while keeping readable content.
        text = replacingRegex(in: text, pattern: #"\$\$([\s\S]*?)\$\$"#, template: "$1")
        text = replacingRegex(in: text, pattern: #"\$([^\n$]+)\$"#, template: "$1")

        // Strip headings, blockquotes, list markers, emphasis, inline backticks.
        text = replacingRegex(in: text, pattern: #"(?m)^\s{0,3}#{1,6}\s+"#, template: "")
        text = replacingRegex(in: text, pattern: #"(?m)^\s*>\s?"#, template: "")
        text = replacingRegex(in: text, pattern: #"(?m)^\s*[-*+]\s+"#, template: "• ")
        text = text
            .replacingOccurrences(of: "**", with: "")
            .replacingOccurrences(of: "__", with: "")
            .replacingOccurrences(of: "~~", with: "")
            .replacingOccurrences(of: "`", with: "")

        // Collapse excessive blank lines and whitespace.
        text = replacingRegex(in: text, pattern: #"\n{3,}"#, template: "\n\n")
        text = text.trimmingCharacters(in: .whitespacesAndNewlines)

        if text.count > maxLength {
            let endIdx = text.index(text.startIndex, offsetBy: maxLength)
            return String(text[..<endIdx]).trimmingCharacters(in: .whitespacesAndNewlines) + "…"
        }
        return text
    }

    private static func replacingRegex(in input: String, pattern: String, template: String) -> String {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
            return input
        }
        let range = NSRange(input.startIndex..., in: input)
        return regex.stringByReplacingMatches(in: input, options: [], range: range, withTemplate: template)
    }
}
