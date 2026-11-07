import Foundation

/// Finds tools for the text typed into the Tools list's search field.
///
/// Every word of the query must appear in the tool's title, its summary
/// or its category's title, ignoring case and diacritics
/// (`localizedStandardContains`), so "remove photo location" finds Photo
/// Privacy and "Pässword" finds Password Generator. Words may match in
/// different places.
public enum ToolSearch {
    /// The query's words; empty when it is blank.
    public static func words(in query: String) -> [String] {
        query.split(whereSeparator: { $0.isWhitespace || $0.isNewline }).map(String.init)
    }

    /// Whether every word of `query` appears in the title, summary or
    /// category title. A blank query matches every tool.
    public static func matches(_ tool: ToolDescriptor, query: String, categoryTitle: String) -> Bool {
        let fields = [String(localized: tool.title), String(localized: tool.summary), categoryTitle]
        return words(in: query).allSatisfy { word in
            fields.contains { $0.localizedStandardContains(word) }
        }
    }

    /// The tools matching `query`, in their order in `tools`.
    ///
    /// - Parameter categoryTitle: The title shown for a category, so a
    ///   search for "Network" finds the tools listed under it.
    public static func results(
        in tools: [ToolDescriptor],
        matching query: String,
        categoryTitle: (ToolCategory) -> String
    ) -> [ToolDescriptor] {
        tools.filter { matches($0, query: query, categoryTitle: categoryTitle($0.category)) }
    }
}
