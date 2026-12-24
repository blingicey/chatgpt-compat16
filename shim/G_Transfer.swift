import CoreTransferable

extension TransferRepresentation {
    // iOS 16 only supports a constant name. Don't call a provider without
    // an Item. Preserve the original transfer representation and its Item.
    public func suggestedFileName(_ fileName: @escaping @Sendable (Item) -> String?)
        -> some TransferRepresentation<Item> { self }
}
