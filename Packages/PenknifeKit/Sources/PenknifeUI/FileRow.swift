import SwiftUI

/// One file in a list, the same everywhere: a leading icon or thumbnail,
/// the name truncated in the middle, and a detail line under the name,
/// aligned with it, such as "1 page · 34 kB".
///
/// Anything the row needs besides, such as a problem or a button, goes
/// in `accessory`, under the detail line.
public struct FileRow<Icon: View, Accessory: View>: View {
    private let name: String
    private let detail: Text?
    private let icon: Icon
    private let accessory: Accessory

    /// - Parameters:
    ///   - name: The file's name.
    ///   - detail: The secondary line, e.g. pages and size.
    ///   - icon: A symbol or a small thumbnail.
    ///   - accessory: Extra lines under the detail, e.g. a problem.
    public init(
        name: String,
        detail: Text?,
        @ViewBuilder icon: () -> Icon,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.name = name
        self.detail = detail
        self.icon = icon()
        self.accessory = accessory()
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 12) {
            icon
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let detail {
                    detail
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                accessory
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

extension FileRow where Icon == FileRowSymbol {
    /// A row with an SF Symbol as its icon.
    public init(
        name: String,
        detail: Text?,
        systemImage: String,
        @ViewBuilder accessory: () -> Accessory = { EmptyView() }
    ) {
        self.init(name: name, detail: detail, icon: { FileRowSymbol(systemImage: systemImage) }, accessory: accessory)
    }
}

/// A file row's symbol, tinted like an icon in a list.
public struct FileRowSymbol: View {
    let systemImage: String

    public var body: some View {
        Image(systemName: systemImage)
            .font(.title2)
            .foregroundStyle(.tint)
    }
}
