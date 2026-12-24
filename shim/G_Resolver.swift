import AppIntents

// ResolverSpecificationBuilder already exists on 16. Only Specification
// and its pack-based partial block were added in 18. Keep the existing
// outer type and match the nested generic signature (SDK 5764-5780).
extension ResolverSpecificationBuilder {
    public static func g16_buildExpression<R: Resolver>(_ expression: R) -> R where Property == R.Output {
        expression
    }
}

@available(iOS 17, *)
extension ResolverSpecificationBuilder {
    public struct G16Specification<Output: _IntentValue, each R: Resolver>: ResolverSpecification {
        fileprivate let resolvers: [any Resolver]
        public func makeIterator() -> Array<any Resolver>.Iterator { resolvers.makeIterator() }
        public static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.resolvers.map { AnyHashable($0) } == rhs.resolvers.map { AnyHashable($0) }
        }
        public func hash(into hasher: inout Hasher) {
            for resolver in resolvers { hasher.combine(AnyHashable(resolver)) }
        }
    }

    public static func g16_buildPartialBlock<R: Resolver>(first: R) -> G16Specification<Property, R> {
        .init(resolvers: [first])
    }
}
