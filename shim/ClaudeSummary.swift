import AppIntents

// iOS 16.1 ties the root of the key path to the summary's Intent. The
// iOS 16.0 overload takes a separate AppIntent type parameter. Keep Root
// independent here so the compiler has exactly one applicable overload
// and passes the extra metadata and witness, including on newer runtimes.
extension ParameterSummaryWhenCondition {
    private static func ccMakeSummary<Root: AppIntent, Parameter: AnyIntentValue>(
        _ path: KeyPath<Root, Parameter>, _ op: StringComparisonOperator, _ text: String,
        _ when: () -> WhenCondition, _ otherwise: () -> Otherwise
    ) -> Self where Parameter.Value.ValueType: AppEntity {
        Self(path, identifier: op, text, when, otherwise: otherwise)
    }

    // tools/aliases.py removes g16_ when matching Claude's 16.1 import.
    public init<Parameter: AnyIntentValue>(
        _ path: KeyPath<Intent, Parameter>, g16_identifier op: StringComparisonOperator,
        _ text: String, _ when: () -> WhenCondition, otherwise: () -> Otherwise
    ) where Parameter.Value.ValueType: AppEntity {
        self = Self.ccMakeSummary(path, op, text, when, otherwise)
    }
}
