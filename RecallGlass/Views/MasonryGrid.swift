import SwiftUI

struct MasonryGrid<Item: Identifiable, Content: View>: View {
    let items: [Item]
    let spacing: CGFloat
    let heightEstimate: (Item) -> CGFloat
    let content: (Item) -> Content

    init(
        items: [Item],
        spacing: CGFloat = 10,
        heightEstimate: @escaping (Item) -> CGFloat,
        @ViewBuilder content: @escaping (Item) -> Content
    ) {
        self.items = items
        self.spacing = spacing
        self.heightEstimate = heightEstimate
        self.content = content
    }

    private var columns: ([Item], [Item]) {
        var left: [Item] = []
        var right: [Item] = []
        var leftHeight: CGFloat = 0
        var rightHeight: CGFloat = 0

        for item in items {
            let est = heightEstimate(item)
            if leftHeight <= rightHeight {
                left.append(item)
                leftHeight += est + spacing
            } else {
                right.append(item)
                rightHeight += est + spacing
            }
        }
        return (left, right)
    }

    var body: some View {
        let pair = columns
        HStack(alignment: .top, spacing: spacing) {
            LazyVStack(spacing: spacing) {
                ForEach(pair.0) { item in
                    content(item)
                }
            }
            LazyVStack(spacing: spacing) {
                ForEach(pair.1) { item in
                    content(item)
                }
            }
        }
    }
}
